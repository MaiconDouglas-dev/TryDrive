import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';
import '../../routes/application/home_providers.dart';
import '../../routes/data/routes_repository.dart';
import '../data/commit_attempt_store.dart';
import '../data/imports_repository.dart';
import '../domain/address_input.dart';
import '../domain/commit_attempt.dart';
import '../domain/correction_match.dart';
import '../domain/delivery_point.dart';
import '../domain/stop_review.dart';

/// Etapa da entrada de endereços.
enum EntryPhase {
  /// Montando o rascunho (só no aparelho).
  editing,

  /// Enviando o texto (`POST /imports`).
  submitting,

  /// Lote criado; o servidor ainda localiza linhas (`PENDING`/`PROCESSING`).
  verifying,

  /// Verificação concluída: pronto para confirmar ou com pendências.
  reviewed,

  /// Criando a rota (se preciso) e ligando o lote a ela.
  committing,

  /// Lote ligado à rota. Do rascunho só resta o resultado mínimo ([AddressEntryState.outcome]).
  done,
}

/// Destino escolhido explicitamente para o lote (CTO REVIEW 011-R1, item 2). Sem escolha, o estado guarda `null`:
/// nunca um mesmo valor nulo significando "criar" e "reaproveitar".
sealed class EntryTarget {
  const EntryTarget();
}

/// Uma rota que já existe (escolhida na lista, ou criada por esta conferência).
final class ExistingRouteTarget extends EntryTarget {
  const ExistingRouteTarget(this.routeId);

  final String routeId;

  @override
  bool operator ==(Object other) => other is ExistingRouteTarget && other.routeId == routeId;

  @override
  int get hashCode => routeId.hashCode;
}

/// Intenção de criar uma rota nova no dia [day]. [key] identifica a intenção no servidor (`Idempotency-Key`): repetir
/// a mesma intenção devolve a mesma rota, mesmo que a primeira resposta tenha se perdido.
final class NewRouteTarget extends EntryTarget {
  const NewRouteTarget({required this.key, required this.day});

  final String key;
  final DateTime day;

  @override
  bool operator ==(Object other) => other is NewRouteTarget && other.key == key && other.day == day;

  @override
  int get hashCode => Object.hash(key, day);
}

/// Correção de linha pedida e ainda não confirmada pelo servidor ('' = tirar a linha).
class PendingCorrection {
  const PendingCorrection({
    required this.lineNo,
    required this.text,
    this.status = PendingStatus.notSaved,
    this.serverAddress = '',
  });

  final int lineNo;
  final String text;
  final PendingStatus status;

  /// O que o servidor tem na linha, para a pessoa comparar.
  final String serverAddress;

  PendingCorrection withStatus(PendingStatus status, {required String serverAddress}) =>
      PendingCorrection(lineNo: lineNo, text: text, status: status, serverAddress: serverAddress);
}

/// Situação da linha no servidor em relação à correção pendente.
enum PendingStatus {
  /// A linha está como antes: a correção não chegou.
  notSaved,

  /// A linha tem outro conteúdo (outro aparelho): conflito.
  changedOnServer,

  /// A linha foi tirada da lista.
  removedOnServer,
}

/// O que aconteceu com uma decisão de local ou parada que não terminou do jeito simples.
enum DecisionNotice {
  /// A resposta se perdeu ou o lote mudou, mas o servidor mostra a decisão em vigor.
  saved,

  /// O servidor mostra que a decisão não foi gravada. Nada é reenviado sozinho.
  notSaved,

  /// O ponto do mapa ficou sem resposta e a lista ainda está como antes. O pedido pode chegar depois: não é prova de que
  /// falhou. A versão do lote impede que ele e um novo pedido valham juntos.
  pointUnconfirmed,

  /// O ponto do mapa está em vigor, mas a resposta com o aviso de distância se perdeu: falta conferir o acesso.
  pointRecovered,

  /// A lista mudou enquanto a pessoa escolhia o ponto: nada foi enviado.
  pointOutdated,

  /// As encomendas do grupo mudaram durante a decisão: ela parou, e o que já foi gravado fica.
  groupChanged,

  /// A confirmação sem resposta foi encerrada pelo servidor: não gravou e não grava mais.
  commitNotApplied,

  /// O servidor recusou a confirmação por sessão vencida (401): nada foi gravado, e só um novo toque envia de novo.
  commitNotSent,

  /// Não deu para guardar a tentativa no aparelho: nada foi enviado (US-1220).
  commitNotStored,

  /// O registro ilegível não pôde ser descartado: a entrada continua bloqueada.
  recordNotErased,

  /// Voltou a lista que estava em conferência quando apareceu uma confirmação anterior sem resultado.
  heldDraft,
}

/// O que estava na tela quando a pessoa abriu o mapa. O ponto só vale para exatamente isto.
class PointRequest {
  const PointRequest._({required this.epoch, required this.batchId, required this.version, required this.line});

  /// Conta, sessão e rascunho em que o pedido nasceu.
  final int epoch;
  final String batchId;
  final int version;
  final LineResponse line;
}

/// O lote em memória corresponde ao do servidor? (CTO REVIEW 012, A1)
enum BatchSync {
  /// Sim (última resposta recebida).
  inSync,

  /// Uma mudança pode ter sido gravada sem resposta: consultando o mesmo lote.
  checking,

  /// A consulta falhou: a cópia local pode estar velha; nada é confirmado até conferir.
  failed,
}

/// Resultado real da confirmação, como o servidor o informou.
class CommitOutcome {
  const CommitOutcome({
    required this.routeId,
    required this.routeName,
    required this.stops,
    required this.parcels,
    required this.mergedIntoExistingStops,
    required this.reconciled,
  });

  final String routeId;
  final String? routeName;

  /// Paradas novas criadas por este lote.
  final int stops;
  final int parcels;
  final int mergedIntoExistingStops;

  /// A resposta se perdeu (timeout) e o resultado foi conferido depois no servidor.
  final bool reconciled;
}

/// Rota em que o lote está, segundo o servidor, quando não foi esta confirmação que o ligou.
class LinkedRoute {
  const LinkedRoute({required this.id, this.name});

  final String id;
  final String? name;
}

class AddressEntryState {
  const AddressEntryState({
    this.text = '',
    this.phase = EntryPhase.editing,
    this.batch,
    this.lineNos,
    this.failure,
    this.stalled = false,
    this.target,
    this.createUncertain = false,
    this.commitUncertain = false,
    this.attempt,
    this.linkedRoute,
    this.retryingLocate = false,
    this.correcting = false,
    this.pendingCorrection,
    this.sync = BatchSync.inSync,
    this.reviewAgain = false,
    this.targetInvalidated = false,
    this.decision,
    this.decisionNotice,
    this.snapFlags = const {},
    this.outcome,
    this.restoring = false,
    this.recordUnreadable = false,
  });

  /// Rascunho: uma linha por endereço. Fica só em memória.
  final String text;
  final EntryPhase phase;

  /// Último estado do lote no servidor (o do rascunho atual).
  final BatchResponse? batch;

  /// Linha do lote (`lineNo`) de cada linha útil do rascunho, na mesma ordem. Permite corrigir no mesmo lote.
  final List<int>? lineNos;

  /// Falha da última ação (a tela mostra a mensagem e a saída possível).
  final ApiFailure? failure;

  /// A localização demorou além do limite: a consulta automática parou e o usuário pode consultar de novo.
  final bool stalled;

  /// Destino escolhido explicitamente (null: ainda sem escolha).
  final EntryTarget? target;

  /// A criação da rota ficou sem resposta: não se sabe se a rota existe. Tocar de novo repete a mesma intenção.
  final bool createUncertain;

  /// O lote pode já estar numa rota (confirmação sem resposta, ou `IMPORT_ALREADY_COMMITTED`) e o servidor ainda não
  /// disse em qual. Só [AddressEntryController.checkCommit] resolve.
  final bool commitUncertain;

  /// Confirmação enviada por este aparelho e ainda sem resultado (ADR-0011). Fica guardada no aparelho até o servidor
  /// decidir ou a pessoa descartar ([CommitAttemptStore]).
  final CommitAttempt? attempt;

  /// O servidor informou que o lote já está nesta rota, sem que esta confirmação o tenha comprovado como sucesso.
  final LinkedRoute? linkedRoute;

  /// `POST /imports/{id}/geocoding/retry` em andamento.
  final bool retryingLocate;

  /// Correção de uma linha no mesmo lote em andamento.
  final bool correcting;

  /// Correção que o servidor ainda não confirmou (resposta perdida ou conflito de versão).
  final PendingCorrection? pendingCorrection;

  final BatchSync sync;

  /// O lote foi atualizado a partir do servidor depois de uma resposta perdida: a pessoa precisa conferir de novo.
  final bool reviewAgain;

  /// O destino escolhido deixou de valer (rota sumiu): a tela não marca nenhum destino sozinha.
  final bool targetInvalidated;

  /// Decisão de local ou parada em andamento, ou cujo resultado o servidor ainda não mostrou.
  final LineDecision? decision;
  final DecisionNotice? decisionNotice;

  /// Escolhas de local que o servidor aceitou com o aviso `SNAP_FLAG` (longe da rua), por linha. O aviso é do ponto
  /// escolhido: vale só enquanto ele for o local da linha ([snapFlagged]).
  final Map<int, LineDecision> snapFlags;
  final CommitOutcome? outcome;

  /// Abrindo: ainda lendo se há confirmação sem resultado guardada no aparelho. Nada muda até saber.
  final bool restoring;

  /// Há uma confirmação anterior guardada que o app não consegue ler. Ela pode ter entrado numa rota, e não há dados
  /// para perguntar ao servidor: tudo bloqueado até a pessoa descartar o registro
  /// ([AddressEntryController.discardRecord]). O rascunho, se houver, fica.
  final bool recordUnreadable;

  /// A dúvida veio de antes de o app abrir: há só os identificadores, sem as linhas.
  bool get restoredDoubt => attempt != null && batch?.lines == null;

  DraftPreview get preview => DraftPreview.of(text);
  bool get hasDraft => text.trim().isNotEmpty || batch != null;
  bool get busy =>
      phase == EntryPhase.submitting || phase == EntryPhase.committing || correcting || sync == BatchSync.checking;

  /// O lote pode já ter sido usado (CTO REVIEW 013-R1): lote, linhas e destino ficam como estão até haver evidência do
  /// servidor ou descarte explícito. Vale para toda entrada: edição, colagem, digitação e leitura.
  bool get commitLocked => commitUncertain || attempt != null || linkedRoute != null;

  /// Lote, linhas, destino e intenção não podem mudar agora (CTO REVIEW 014-A-R1): o lote pode já estar numa rota, ou
  /// uma decisão foi pedida e o servidor ainda não mostrou o resultado. Só a consulta ao mesmo lote
  /// ([AddressEntryController.resyncBatch]) ou o descarte explícito liberam. Vale para toda entrada.
  bool get draftLocked => commitLocked || decision != null || restoring || recordUnreadable;

  /// O ponto atual da linha é o que o servidor avisou estar longe da rua?
  bool snapFlagged(LineResponse line) => snapFlags[line.lineNo]?.appliedTo(line) ?? false;

  /// Linhas do lote que viram encomenda.
  int get activeLines =>
      (batch?.lines ?? const <LineResponse>[]).where((l) => l.resolution != LineResponseResolution.ignored).length;

  /// O que está na tela pode ser confirmado: o servidor diz pronto, há encomenda, a cópia é a do servidor e foi
  /// conferida, e não há correção pendente.
  bool get confirmable =>
      batch?.readyToCommit == true &&
      activeLines > 0 &&
      sync == BatchSync.inSync &&
      !reviewAgain &&
      pendingCorrection == null &&
      !draftLocked &&
      !correcting;

  /// Dá para escolher local, aceitar, confirmar ou separar: uma operação por vez, sobre a cópia do servidor.
  bool get canDecide =>
      phase == EntryPhase.reviewed &&
      batch?.id != null &&
      !busy &&
      !draftLocked &&
      sync == BatchSync.inSync &&
      pendingCorrection == null &&
      !retryingLocate;

  /// Leituras de etiqueta podem entrar no rascunho (CTO REVIEW 013): nenhum pedido em curso, correção pendente ou
  /// resultado incerto que a mudança do texto apagaria.
  bool get acceptsScans =>
      !busy && pendingCorrection == null && sync == BatchSync.inSync && !createUncertain && !draftLocked;

  /// Dá para corrigir linhas no mesmo lote (o rascunho corresponde ao lote linha a linha).
  bool get canCorrectInBatch =>
      !draftLocked &&
      batch?.id != null &&
      lineNos != null &&
      (phase == EntryPhase.reviewed || phase == EntryPhase.verifying);

  AddressEntryState copyWith({
    String? text,
    EntryPhase? phase,
    BatchResponse? batch,
    bool clearBatch = false,
    List<int>? lineNos,
    ApiFailure? failure,
    bool clearFailure = false,
    bool? stalled,
    EntryTarget? target,
    bool clearTarget = false,
    bool? createUncertain,
    bool? commitUncertain,
    CommitAttempt? attempt,
    bool clearAttempt = false,
    LinkedRoute? linkedRoute,
    bool? retryingLocate,
    bool? correcting,
    PendingCorrection? pendingCorrection,
    bool clearPending = false,
    BatchSync? sync,
    bool? reviewAgain,
    bool? targetInvalidated,
    LineDecision? decision,
    bool clearDecision = false,
    DecisionNotice? decisionNotice,
    bool clearNotice = false,
    Map<int, LineDecision>? snapFlags,
    CommitOutcome? outcome,
    bool clearOutcome = false,
    bool? restoring,
    bool? recordUnreadable,
  }) => AddressEntryState(
    text: text ?? this.text,
    phase: phase ?? this.phase,
    batch: clearBatch ? null : batch ?? this.batch,
    lineNos: clearBatch ? null : lineNos ?? this.lineNos,
    failure: clearFailure ? null : failure ?? this.failure,
    stalled: stalled ?? this.stalled,
    target: clearTarget ? null : target ?? this.target,
    createUncertain: createUncertain ?? this.createUncertain,
    commitUncertain: clearBatch ? false : commitUncertain ?? this.commitUncertain,
    attempt: clearBatch || clearAttempt ? null : attempt ?? this.attempt,
    linkedRoute: clearBatch ? null : linkedRoute ?? this.linkedRoute,
    retryingLocate: retryingLocate ?? this.retryingLocate,
    correcting: correcting ?? this.correcting,
    pendingCorrection: clearBatch || clearPending ? null : pendingCorrection ?? this.pendingCorrection,
    sync: clearBatch ? BatchSync.inSync : sync ?? this.sync,
    reviewAgain: clearBatch ? false : reviewAgain ?? this.reviewAgain,
    targetInvalidated: targetInvalidated ?? this.targetInvalidated,
    decision: clearBatch || clearDecision ? null : decision ?? this.decision,
    decisionNotice: clearBatch || clearNotice ? null : decisionNotice ?? this.decisionNotice,
    snapFlags: clearBatch ? const {} : snapFlags ?? this.snapFlags,
    outcome: clearOutcome ? null : outcome ?? this.outcome,
    restoring: restoring ?? this.restoring,
    recordUnreadable: recordUnreadable ?? this.recordUnreadable,
  );
}

/// Intervalos da consulta ao lote: 1, 2, 3, 4 e depois 5 segundos.
const pollDelays = [Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 3), Duration(seconds: 4)];
const pollMaxDelay = Duration(seconds: 5);

/// Depois disso sem terminar, a consulta automática para (nada de carregamento infinito).
const pollGiveUpAfter = Duration(minutes: 3);

/// Rascunho e lote em andamento. Vive enquanto a sessão vive (navegar não perde nada) e recomeça do zero ao sair da
/// conta ou trocar de conta, porque observa a geração da sessão. A confirmação sem resultado da conta é restaurada.
final addressEntryProvider = NotifierProvider<AddressEntryController, AddressEntryState>(AddressEntryController.new);

class AddressEntryController extends Notifier<AddressEntryState> {
  Timer? _timer;
  CancelToken? _poll;
  AppLifecycleListener? _lifecycle;
  bool _paused = false;
  int _attempt = 0;
  DateTime? _pollStarted;

  /// Muda a cada envio, descarte, troca de rascunho ou de conta: respostas de uma etapa anterior são ignoradas.
  int _epoch = 0;

  /// Muda a cada correção ou consulta de conferência: só a resposta da mais recente vale.
  int _syncSeq = 0;

  /// Conta da sessão atual (dona da tentativa guardada).
  String? _account;

  /// Lista em conferência posta de lado enquanto a confirmação anterior é resolvida. Volta em [discard].
  AddressEntryState? _held;

  ImportsRepository get _imports => ref.read(importsRepositoryProvider);
  RoutesRepository get _routes => ref.read(routesRepositoryProvider);
  CommitAttemptStore get _attempts => ref.read(commitAttemptStoreProvider);

  @override
  AddressEntryState build() {
    ref.watch(sessionGenerationProvider);
    _lifecycle?.dispose();
    _lifecycle = AppLifecycleListener(onHide: _pause, onShow: _resume);
    ref.onDispose(() {
      _stopPolling();
      _lifecycle?.dispose();
      _lifecycle = null;
      _epoch++;
    });
    final epoch = ++_epoch;
    _account = null;
    _held = null;
    Future.microtask(() => _restore(epoch));
    return const AddressEntryState(restoring: true);
  }

  // ---- confirmação que sobrevive ao fechamento do app (US-1220) ----

  /// Traz de volta a confirmação sem resultado da conta, sem rede: a lista fica bloqueada até a pessoa conferir ou
  /// descartar. Se a leitura falhar, o app segue; [confirm] lê de novo e não envia nada sem conseguir.
  Future<void> _restore(int epoch) async {
    if (epoch != _epoch) {
      return;
    }
    StoredAttempt stored = const NoAttempt();
    try {
      stored = await _storedAttempt(epoch);
    } on Object {
      // sem detalhe em log: o erro pode trazer conteúdo do armazenamento
    }
    if (epoch == _epoch) {
      state = switch (stored) {
        NoAttempt() => state.copyWith(restoring: false),
        UnreadableAttempt() => state.copyWith(restoring: false, recordUnreadable: true),
        PendingAttempt(:final attempt) => _doubt(attempt),
      };
    }
  }

  /// Lê a conta da sessão e a tentativa guardada dela. Lança se o armazenamento não responder.
  Future<StoredAttempt> _storedAttempt(int epoch) async {
    final tokens = ref.read(tokenStoreProvider);
    final attempts = _attempts;
    final account = (await tokens.read())?.tokens.accountId;
    if (epoch != _epoch) {
      return const NoAttempt();
    }
    _account = account;
    return account == null ? const NoAttempt() : await attempts.load(account);
  }

  static AddressEntryState _doubt(CommitAttempt pending) => AddressEntryState(
    phase: EntryPhase.reviewed,
    batch: BatchResponse(id: pending.batchId, version: pending.version),
    lineNos: const [], // o rascunho se perdeu: a recuperação o refaz com as linhas do servidor
    target: ExistingRouteTarget(pending.routeId),
    commitUncertain: true,
    attempt: pending,
  );

  /// A pessoa conferiu as rotas e descarta o registro ilegível. Só libera depois de ele ser apagado de fato.
  Future<void> discardRecord() async {
    final account = _account;
    if (!state.recordUnreadable || account == null) {
      return;
    }
    final epoch = _epoch;
    var erased = true;
    try {
      await _attempts.remove(account);
    } on Object {
      erased = false;
    }
    if (epoch == _epoch) {
      state = erased
          ? state.copyWith(recordUnreadable: false, clearNotice: true)
          : state.copyWith(decisionNotice: DecisionNotice.recordNotErased);
    }
  }

  /// A tentativa atual tem resultado (ou a pessoa a descartou): apaga o registro dela. Se apagar falhar, o pior caso é
  /// o app pedir uma conferência a mais ao abrir de novo.
  void _forgetAttempt() {
    final attempt = state.attempt;
    final account = _account;
    if (attempt != null && account != null) {
      _attempts.remove(account, key: attempt.key).ignore();
    }
  }

  // ---- rascunho (só no aparelho) ----

  /// Troca o texto inteiro. Se havia um lote verificado de outro texto, ele deixa de valer; se ele pode já ter sido
  /// usado ou há uma decisão sem resultado, nada muda.
  void setText(String text) {
    if (state.busy || state.draftLocked || text == state.text) {
      return;
    }
    _invalidateBatch();
    state = state.copyWith(
      text: text,
      phase: EntryPhase.editing,
      clearBatch: true,
      clearFailure: true,
      clearOutcome: true,
      createUncertain: false,
      retryingLocate: false,
    );
  }

  /// Acrescenta uma linha (endereço digitado campo a campo).
  void appendLine(String line) {
    final current = state.text.trimRight();
    setText(current.isEmpty ? line : '$current\n$line');
  }

  /// Acrescenta as encomendas de uma sequência de leituras, na ordem e de uma vez só. Falso = nada mudou.
  bool appendScanned(List<String> lines) {
    if (!state.acceptsScans || lines.isEmpty) {
      return false;
    }
    appendLine(lines.join('\n'));
    return true;
  }

  /// Troca a linha útil [index] (base 0) por [text]; texto vazio remove a linha.
  void replaceLine(int index, String text) {
    final lines = state.preview.lines.map((l) => l.text).toList();
    if (index < 0 || index >= lines.length) {
      return;
    }
    if (text.trim().isEmpty) {
      lines.removeAt(index);
    } else {
      lines[index] = text.trim();
    }
    setText(lines.join('\n'));
  }

  void removeLine(int index) => replaceLine(index, '');

  /// Escolhe uma rota existente como destino.
  void chooseExisting(String routeId) {
    if (state.busy || state.draftLocked) {
      return;
    }
    state = state.copyWith(
      target: ExistingRouteTarget(routeId),
      createUncertain: false,
      targetInvalidated: false,
      clearFailure: true,
    );
  }

  /// Escolhe criar uma rota nova no dia [day]. Repetir a escolha já feita mantém a mesma intenção (e a mesma chave);
  /// sair dela e voltar começa outra.
  void chooseNew(DateTime day) {
    if (state.busy || state.draftLocked) {
      return;
    }
    final current = state.target;
    if (current is NewRouteTarget && current.day == day) {
      return;
    }
    state = state.copyWith(
      target: NewRouteTarget(key: newIntentKey(), day: day),
      createUncertain: false,
      targetInvalidated: false,
      clearFailure: true,
    );
  }

  /// Esquece o destino (ele deixou de valer: rota sumiu ou o dia mudou).
  void clearTarget() {
    if (state.busy || state.draftLocked || (state.target == null && !state.targetInvalidated)) {
      return;
    }
    state = state.copyWith(clearTarget: true, createUncertain: false, targetInvalidated: false);
  }

  /// Descarta tudo (rascunho, lote e consulta). O lote não usado fica no servidor até a retenção apagá-lo.
  void discard() {
    _forgetAttempt();
    _invalidateBatch();
    // A lista posta de lado pode ser a mesma que acabou de ser resolvida: destino e linhas pedem nova conferência.
    state =
        _held?.copyWith(clearTarget: true, reviewAgain: true, decisionNotice: DecisionNotice.heldDraft) ??
        const AddressEntryState();
    _held = null;
  }

  // ---- verificação no servidor ----

  /// Envia as linhas úteis em `POST /imports` e passa a acompanhar a localização.
  Future<void> submit() async {
    final preview = state.preview;
    if (state.busy || state.draftLocked || !preview.canSubmit) {
      return;
    }
    _invalidateBatch();
    final epoch = _epoch;
    state = state.copyWith(
      phase: EntryPhase.submitting,
      clearBatch: true,
      clearFailure: true,
      clearOutcome: true,
      stalled: false,
      retryingLocate: false,
    );
    try {
      final batch = await _imports.create(preview.text);
      if (epoch != _epoch) {
        return;
      }
      final lines = batch.lines ?? const <LineResponse>[];
      // Linha útil i do rascunho = linha i + 1 do lote; se o servidor contou diferente, corrige-se só pelo texto.
      final aligned = lines.length == preview.lines.length;
      state = state.copyWith(lineNos: aligned ? [for (final l in lines) l.lineNo ?? 0] : null);
      _applyBatch(batch);
    } on ApiFailure catch (failure) {
      if (epoch != _epoch) {
        return;
      }
      state = state.copyWith(phase: EntryPhase.editing, failure: failure);
    }
  }

  /// Consulta o lote agora (botão "Verificar de novo" depois da pausa por demora ou de uma falha de rede).
  Future<void> refresh() async {
    final id = state.batch?.id;
    if (id == null || state.busy) {
      return;
    }
    if (state.commitUncertain) {
      return checkCommit();
    }
    if (state.decision != null) {
      return resyncBatch();
    }
    _stopPolling();
    _attempt = 0;
    _pollStarted = DateTime.now();
    state = state.copyWith(stalled: false, clearFailure: true);
    await _pollOnce();
  }

  /// `POST /imports/{id}/geocoding/retry`: volta as linhas `FAILED` para a fila. Um pedido por vez; a resposta só
  /// vale para o mesmo lote e a mesma etapa.
  Future<void> retryGeocoding() async {
    final id = state.batch?.id;
    if (id == null || state.busy || state.draftLocked || state.retryingLocate) {
      return;
    }
    final epoch = _epoch;
    state = state.copyWith(clearFailure: true, stalled: false, retryingLocate: true);
    try {
      final batch = await _imports.retryGeocoding(id);
      if (epoch == _epoch && batch.id == state.batch?.id) {
        state = state.copyWith(retryingLocate: false);
        _receive(batch);
      }
    } on ApiFailure catch (failure) {
      if (epoch != _epoch) {
        return;
      }
      state = state.copyWith(failure: failure, retryingLocate: false);
      if (_alreadyUsed(failure)) {
        await _settleCommit(epoch, failure);
      }
    }
  }

  /// Corrige a linha [lineNo] do lote no próprio lote (CTO REVIEW 011-R1, item 5): texto vazio tira a linha da rota
  /// (`IGNORED`, guardada no servidor); outro texto é relido pelo servidor (`FIXED`). O rascunho acompanha.
  ///
  /// Resposta perdida ou conflito de versão (CTO REVIEW 012, A1): a correção pretendida fica guardada, a confirmação
  /// é bloqueada e o mesmo lote é consultado; nada é reenviado sozinho.
  Future<void> correctLine(int lineNo, String text) async {
    final batch = state.batch;
    final lineNos = state.lineNos;
    final index = lineNos?.indexOf(lineNo) ?? -1;
    final pending = state.pendingCorrection;
    // Repetir a correção pendente pode trazer de volta uma linha tirada em outro aparelho.
    final retry = pending != null && pending.lineNo == lineNo && pending.text == text;
    if (batch?.id == null ||
        lineNos == null ||
        (index < 0 && !retry) ||
        state.busy ||
        state.draftLocked ||
        state.retryingLocate) {
      return;
    }
    // Uma correção pendente por vez: outra linha só depois de decidir sobre ela.
    if (pending != null && pending.lineNo != lineNo) {
      return;
    }
    final clean = text.trim();
    final draft = state.preview.lines.map((l) => l.text).toList();
    if (!retry && (index >= draft.length || clean == draft[index])) {
      return;
    }
    _stopPolling();
    final epoch = _epoch;
    final seq = ++_syncSeq;
    state = state.copyWith(correcting: true, clearFailure: true, clearNotice: true, stalled: false);
    try {
      final updated = clean.isEmpty
          ? await _imports.ignoreLine(batch!.id!, lineNo, version: batch.version)
          : await _imports.fixLine(batch!.id!, lineNo, clean, version: batch.version);
      if (epoch != _epoch || seq != _syncSeq || updated.id != state.batch?.id) {
        return;
      }
      final nos = [...lineNos];
      if (index < 0) {
        final at = nos.where((n) => n < lineNo).length;
        draft.insert(at, clean);
        nos.insert(at, lineNo);
      } else if (clean.isEmpty) {
        draft.removeAt(index);
        nos.removeAt(index);
      } else {
        draft[index] = clean;
      }
      state = state.copyWith(text: draft.join('\n'), lineNos: nos, correcting: false, clearPending: true);
      _applyBatch(updated);
    } on ApiFailure catch (failure) {
      if (epoch != _epoch || seq != _syncSeq) {
        return;
      }
      if (_alreadyUsed(failure)) {
        state = state.copyWith(correcting: false);
        await _settleCommit(epoch, failure);
        return;
      }
      final uncertain = failure is TimeoutFailure || failure is NetworkFailure || failure is ServerFailure;
      final conflict = failure is ConflictFailure && failure.code == 'VERSION_CONFLICT';
      if (!uncertain && !conflict) {
        // O servidor recusou: nada mudou no lote.
        state = state.copyWith(correcting: false, failure: failure);
        if (state.phase == EntryPhase.verifying) {
          _schedule();
        }
        return;
      }
      state = state.copyWith(
        correcting: false,
        pendingCorrection: PendingCorrection(
          lineNo: lineNo,
          text: clean,
          status: pending?.status ?? PendingStatus.notSaved,
          serverAddress: pending?.serverAddress ?? '',
        ),
        sync: BatchSync.checking,
      );
      await _resync(epoch);
    }
  }

  /// "Salvar correção de novo": reenvia a correção pendente, a pedido, com a versão atual do lote.
  Future<void> retryPendingCorrection() async {
    final pending = state.pendingCorrection;
    if (pending == null || state.sync != BatchSync.inSync) {
      return;
    }
    await correctLine(pending.lineNo, pending.text);
  }

  /// Desiste da correção pendente: fica o que o servidor tem (o rascunho já mostra isso).
  void discardPendingCorrection() {
    if (state.pendingCorrection != null && state.sync == BatchSync.inSync && !state.busy) {
      state = state.copyWith(clearPending: true);
    }
  }

  // ---- decisões de local e parada (CTO REVIEW 014-A) ----

  /// A pessoa viu as ocorrências da linha e a aceita como está.
  Future<void> acceptLine(int lineNo) async {
    final line = lineOf(state.batch, lineNo);
    if (!state.canDecide || line == null || !canAcceptAsIs(line)) {
      return;
    }
    await _decide(AcceptLine(lineNo), (batch) => _imports.acceptLine(batch.id!, lineNo, version: batch.version));
  }

  /// Usa [candidate] como local da linha. O `PUT` só devolve o ponto e os avisos; o estado vem da consulta ao lote.
  Future<void> chooseCandidate(int lineNo, CandidateView candidate) async {
    final line = lineOf(state.batch, lineNo);
    final rank = candidate.rank;
    final offered = line?.geo?.candidates?.any(
      (c) => c.rank == rank && c.lat == candidate.lat && c.lng == candidate.lng,
    );
    if (!state.canDecide || line == null || !needsLocation(line) || rank == null || offered != true) {
      return;
    }
    await _locate(
      ChooseCandidate(lineNo, candidate),
      (batch) => _imports.chooseCandidate(batch.id!, lineNo, rank, version: batch.version),
    );
  }

  /// Guarda o que a pessoa está vendo antes de abrir o mapa. Null: esta linha não pode ser ajustada agora.
  PointRequest? startPoint(int lineNo) {
    final batch = state.batch;
    final line = lineOf(batch, lineNo);
    final version = batch?.version;
    return state.canDecide && line != null && version != null && canAdjustLocation(line)
        ? PointRequest._(epoch: _epoch, batchId: batch!.id!, version: version, line: line)
        : null;
  }

  /// Usa [point] como local da linha de [request]. Se a conta ou o rascunho mudou, o ponto é ignorado; se a lista mudou,
  /// nada é enviado e a pessoa confere de novo.
  Future<void> placePoint(PointRequest request, DeliveryPoint point) async {
    if (request.epoch != _epoch || request.batchId != state.batch?.id || !state.canDecide) {
      return;
    }
    final lineNo = request.line.lineNo!;
    final line = lineOf(state.batch, lineNo);
    if (request.version != state.batch!.version || line == null || !canAdjustLocation(line)) {
      state = state.copyWith(reviewAgain: true, decisionNotice: DecisionNotice.pointOutdated);
      return;
    }
    await _locate(
      PlacePoint(lineNo, point),
      (batch) => _imports.placePoint(request.batchId, lineNo, point, version: request.version),
    );
  }

  /// O último local cuja resposta chegou, com ou sem aviso de distância.
  LineDecision? _answered;

  /// Grava um local e guarda o aviso de distância junto do ponto que o causou.
  Future<void> _locate(LineDecision choice, Future<LocationResponse> Function(BatchResponse batch) send) async {
    final epoch = _epoch;
    final lineNo = choice.lineNo;
    await _decide(choice, (batch) async {
      final located = await send(batch);
      if (epoch == _epoch) {
        _answered = choice;
        final flagged = located.warnings?.contains('SNAP_FLAG') ?? false;
        state = state.copyWith(
          snapFlags: {...state.snapFlags, lineNo: choice}..removeWhere((n, _) => n == lineNo && !flagged),
        );
      }
      return null;
    });
  }

  /// "Confirmar mesma parada" para o grupo que a pessoa viu inteiro ([lineNos]). Cada membro é gravado em sequência, com
  /// a versão da resposta anterior; se o grupo mudar ou uma gravação não for comprovada, para e pede nova conferência.
  Future<void> confirmGroup(List<int> lineNos) async {
    final seen = state.batch;
    if (!state.canDecide || seen == null || lineNos.length < 2) {
      return;
    }
    final epoch = _epoch;
    if (!sameGroup(seen, seen, lineNos)) {
      _groupChanged();
      return;
    }
    if (!groupDecidable(seen, lineNos)) {
      return;
    }
    for (final lineNo in lineNos) {
      final line = lineOf(state.batch, lineNo)!;
      if (line.groupConfirmed == true) {
        continue; // já gravado numa tentativa anterior
      }
      final saved = await _decide(
        ConfirmMember(lineNo),
        (batch) => _imports.decideStop(batch.id!, line, confirmGroup: true, version: batch.version),
      );
      if (!saved || epoch != _epoch) {
        return;
      }
      if (!sameGroup(seen, state.batch, lineNos)) {
        _groupChanged();
        return;
      }
    }
  }

  /// "Separar esta encomenda": ela vira uma parada própria; as outras do grupo ficam como estão.
  Future<void> separateLine(int lineNo) async {
    final line = lineOf(state.batch, lineNo);
    final group = pendingGroups(state.batch).where((g) => g.lineNos?.contains(lineNo) ?? false).firstOrNull;
    if (!state.canDecide || line == null || group == null || !groupDecidable(state.batch, group.lineNos!)) {
      return;
    }
    await _decide(
      SeparateLine(lineNo),
      (batch) => _imports.decideStop(batch.id!, line, standalone: true, version: batch.version),
    );
  }

  void _groupChanged() => state = state.copyWith(reviewAgain: true, decisionNotice: DecisionNotice.groupChanged);

  /// Envia uma decisão e só a dá como feita com o estado do lote na mão. [send] devolve o lote, ou null quando a
  /// resposta não o traz (consulta o mesmo lote). Resposta perdida, conflito ou linha que sumiu: consulta, sem reenviar.
  Future<bool> _decide(LineDecision decision, Future<BatchResponse?> Function(BatchResponse batch) send) async {
    _stopPolling();
    final epoch = _epoch;
    final seq = ++_syncSeq;
    final batch = state.batch!;
    state = state.copyWith(correcting: true, decision: decision, clearFailure: true, clearNotice: true);
    final BatchResponse? answer;
    try {
      answer = await send(batch);
    } on ApiFailure catch (failure) {
      if (epoch != _epoch || seq != _syncSeq) {
        return false;
      }
      state = state.copyWith(correcting: false);
      if (_alreadyUsed(failure)) {
        state = state.copyWith(clearDecision: true);
        await _settleCommit(epoch, failure);
      } else if (_decisionRefused(failure)) {
        state = state.copyWith(clearDecision: true, failure: failure);
      } else {
        state = state.copyWith(sync: BatchSync.checking);
        await _resync(epoch);
      }
      return false;
    }
    if (epoch != _epoch || seq != _syncSeq) {
      return false;
    }
    state = state.copyWith(correcting: false);
    if (answer != null) {
      return _settleDecision(decision, answer, epoch);
    }
    state = state.copyWith(sync: BatchSync.checking);
    try {
      final fresh = await _imports.get(batch.id!);
      return epoch == _epoch && seq == _syncSeq && await _settleDecision(decision, fresh, epoch);
    } on ApiFailure catch (failure) {
      if (epoch == _epoch && seq == _syncSeq) {
        // A decisão fica guardada: a próxima consulta diz se ela está em vigor.
        state = state.copyWith(sync: BatchSync.failed, failure: failure);
      }
      return false;
    }
  }

  /// Em vigor e nada mais mudou: segue. Senão, refaz a partir do servidor e pede nova conferência.
  Future<bool> _settleDecision(LineDecision decision, BatchResponse fresh, int epoch) async {
    if (fresh.id != state.batch?.id) {
      return false;
    }
    if (fresh.committedRouteId != null) {
      await _linked(fresh, epoch);
      return false;
    }
    final lines = fresh.lines ?? const <LineResponse>[];
    final expected =
        decision.appliedTo(lineOf(fresh, decision.lineNo)) &&
        lines.length == (state.batch?.lines?.length ?? 0) &&
        lines.every((line) {
          final old = lineOf(state.batch, line.lineNo ?? -1);
          return line.lineNo == decision.lineNo
              ? sameFields(old?.fields, line.fields)
              : !lineChanged(old, line) && !placementChanged(old, line);
        });
    if (!expected) {
      _reconcile(fresh);
      return false;
    }
    state = state.copyWith(sync: BatchSync.inSync, clearDecision: true);
    _applyBatch(fresh);
    return true;
  }

  /// O servidor recusou a decisão sem gravar nada? O 503 só vale quando é o da checagem da rua, feita antes de gravar.
  static bool _decisionRefused(ApiFailure failure) => switch (failure) {
    ValidationFailure() ||
    UnauthorizedFailure() ||
    ForbiddenFailure() ||
    RuleViolationFailure() ||
    RateLimitedFailure() ||
    InsecureConnectionFailure() ||
    UnavailableFailure(code: 'ROUTING_UNAVAILABLE') => true,
    _ => false,
  };

  /// "Conferir de novo": consulta o mesmo lote depois de uma falha na conferência.
  Future<void> resyncBatch() async {
    if (state.batch?.id == null || state.sync == BatchSync.checking || state.busy) {
      return;
    }
    if (state.commitUncertain) {
      return checkCommit();
    }
    state = state.copyWith(sync: BatchSync.checking, clearFailure: true);
    await _resync(_epoch);
  }

  /// A pessoa conferiu as linhas atualizadas. Não resolve uma correção pendente: essa pede decisão própria.
  void acknowledgeReview() {
    if (state.sync == BatchSync.inSync && state.pendingCorrection == null) {
      state = state.copyWith(reviewAgain: false, clearNotice: true);
    }
  }

  Future<void> _resync(int epoch) async {
    final id = state.batch?.id;
    if (id == null) {
      return;
    }
    final seq = ++_syncSeq;
    try {
      final fresh = await _imports.get(id);
      if (epoch != _epoch || seq != _syncSeq || fresh.id != state.batch?.id) {
        return;
      }
      if (fresh.committedRouteId != null) {
        await _linked(fresh, epoch);
        return;
      }
      _reconcile(fresh);
    } on ApiFailure catch (failure) {
      if (epoch != _epoch || seq != _syncSeq) {
        return;
      }
      state = state.copyWith(sync: BatchSync.failed, failure: failure);
    }
  }

  /// Refaz o rascunho a partir do lote do servidor (CTO REVIEW 012-R1, item 2): linha sem mudança mantém o texto da
  /// pessoa; linha mudada, tirada ou devolvida em outro aparelho segue o servidor. A correção pendente só é dada como
  /// salva se o conteúdo do servidor for o dela; senão continua guardada e a pessoa decide. Exige nova conferência.
  void _reconcile(BatchResponse fresh) {
    final oldLines = {for (final l in state.batch?.lines ?? const <LineResponse>[]) l.lineNo: l};
    final freshLines = {for (final l in fresh.lines ?? const <LineResponse>[]) l.lineNo: l};
    var pending = state.pendingCorrection;
    var saved = false;
    if (pending != null) {
      final now = freshLines[pending.lineNo];
      final removed = now == null || now.resolution == LineResponseResolution.ignored;
      final changed = lineChanged(oldLines[pending.lineNo], now);
      saved = pending.text.isEmpty
          ? removed
          : !removed && (changed || pending.status != PendingStatus.notSaved) && sameAddress(pending.text, now.fields);
      pending = pending.withStatus(
        removed
            ? PendingStatus.removedOnServer
            : changed || pending.status != PendingStatus.notSaved
            ? PendingStatus.changedOnServer
            : PendingStatus.notSaved,
        serverAddress: shortAddress(now?.fields),
      );
    }
    final lineNos = state.lineNos;
    if (lineNos != null) {
      final draft = state.preview.lines.map((l) => l.text).toList();
      final texts = <String>[];
      final nos = <int>[];
      for (final line in fresh.lines ?? const <LineResponse>[]) {
        final no = line.lineNo;
        if (no == null || line.resolution == LineResponseResolution.ignored) {
          continue;
        }
        final i = lineNos.indexOf(no);
        nos.add(no);
        texts.add(
          saved && no == pending!.lineNo
              ? pending.text
              : i >= 0 && i < draft.length && sameFields(oldLines[no]?.fields, line.fields)
              ? draft[i]
              : lineText(line),
        );
      }
      state = state.copyWith(text: texts.join('\n'), lineNos: nos);
    }
    state = state.copyWith(
      sync: BatchSync.inSync,
      reviewAgain: true,
      pendingCorrection: pending,
      clearPending: saved || pending == null,
      clearDecision: true,
      decisionNotice: switch (state.decision) {
        null => null,
        final PlacePoint d when d.appliedTo(freshLines[d.lineNo]) && !identical(d, _answered) =>
          DecisionNotice.pointRecovered,
        final d when d.appliedTo(freshLines[d.lineNo]) => DecisionNotice.saved,
        PlacePoint() when fresh.version == state.batch?.version => DecisionNotice.pointUnconfirmed,
        _ => DecisionNotice.notSaved,
      },
    );
    _applyBatch(fresh);
  }

  /// Recebe uma consulta do lote: se o conteúdo mudou desde a última resposta (outro aparelho) ou a cópia local ainda
  /// não tinha sido conferida, o rascunho é refeito; senão, só a localização andou.
  void _receive(BatchResponse fresh) {
    if (state.attempt != null) {
      return; // com a confirmação em curso ou em dúvida, uma consulta não decide nada: só a recuperação
    }
    if (fresh.committedRouteId != null) {
      unawaited(_linked(fresh, _epoch));
      return;
    }
    final old = {for (final l in state.batch?.lines ?? const <LineResponse>[]) l.lineNo: l};
    final lines = fresh.lines ?? const <LineResponse>[];
    if (state.sync != BatchSync.inSync ||
        old.length != lines.length ||
        lines.any((l) => lineChanged(old[l.lineNo], l) || placementChanged(old[l.lineNo], l))) {
      _syncSeq++;
      _reconcile(fresh);
    } else {
      _applyBatch(fresh);
    }
  }

  void _applyBatch(BatchResponse batch) {
    final pending = isLocating(batch);
    state = state.copyWith(
      batch: batch,
      phase: pending ? EntryPhase.verifying : EntryPhase.reviewed,
      clearFailure: true,
      // Local mudou, linha retirada ou sendo localizada de novo: o aviso do ponto anterior não volta.
      snapFlags: {
        for (final MapEntry(key: no, value: choice) in state.snapFlags.entries)
          if (choice.appliedTo(lineOf(batch, no))) no: choice,
      },
    );
    if (pending) {
      _pollStarted ??= DateTime.now();
      _schedule();
    } else {
      _stopPolling();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_paused) {
      return;
    }
    if (_pollStarted != null && DateTime.now().difference(_pollStarted!) >= pollGiveUpAfter) {
      state = state.copyWith(stalled: true);
      return;
    }
    final delay = _attempt < pollDelays.length ? pollDelays[_attempt] : pollMaxDelay;
    _attempt++;
    _timer = Timer(delay, _pollOnce);
  }

  Future<void> _pollOnce() async {
    final id = state.batch?.id;
    if (id == null || state.correcting) {
      return;
    }
    final epoch = _epoch;
    final token = CancelToken();
    _poll = token;
    try {
      final batch = await _imports.get(id, cancelToken: token);
      if (epoch != _epoch || batch.id != state.batch?.id || state.correcting) {
        return;
      }
      _receive(batch);
    } on ApiFailure catch (failure) {
      if (epoch != _epoch || failure is CancelledFailure) {
        return;
      }
      if (failure.isTransient) {
        // Rede instável: continua tentando no mesmo ritmo, sem perder o lote.
        state = state.copyWith(failure: failure);
        _schedule();
      } else {
        state = state.copyWith(failure: failure);
      }
    } finally {
      if (identical(_poll, token)) {
        _poll = null;
      }
    }
  }

  void _pause() {
    _paused = true;
    _timer?.cancel();
    _poll?.cancel();
  }

  void _resume() {
    _paused = false;
    if (state.phase == EntryPhase.verifying && !state.stalled) {
      _timer?.cancel();
      unawaited(_pollOnce());
    }
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
    _poll?.cancel();
    _poll = null;
    _attempt = 0;
    _pollStarted = null;
  }

  void _invalidateBatch() {
    _stopPolling();
    _epoch++;
  }

  // ---- confirmação ----

  /// Só depois do toque explícito em um lote pronto, com destino escolhido ([AddressEntryState.target]) e válido no
  /// dia [day]. Nova rota: cria com a chave da intenção (repetir não duplica) e, criada, ela vira o destino; uma
  /// nova tentativa usa a mesma rota. Sem prova de qual rota existe, nada é associado: o lote fica e a pessoa decide.
  /// A tentativa leva a versão do lote que estava na tela no toque.
  Future<void> confirm(DateTime day) async {
    final batch = state.batch;
    final target = state.target;
    final version = batch?.version;
    if (state.busy ||
        state.phase != EntryPhase.reviewed ||
        batch?.id == null ||
        version == null ||
        !state.confirmable ||
        target == null) {
      return;
    }
    if (target is NewRouteTarget && target.day != day) {
      state = state.copyWith(clearTarget: true, createUncertain: false, targetInvalidated: true);
      return;
    }
    final epoch = _epoch;
    state = state.copyWith(phase: EntryPhase.committing, clearFailure: true, clearNotice: true);
    try {
      final stored = await _storedAttempt(epoch);
      if (epoch != _epoch) {
        return;
      }
      // Só há registro aqui se a leitura falhou ao abrir: a dúvida anterior vem primeiro, e nada novo é enviado.
      switch (stored) {
        case NoAttempt():
          break;
        case UnreadableAttempt():
          state = state.copyWith(phase: EntryPhase.reviewed, recordUnreadable: true);
          return;
        case PendingAttempt(:final attempt):
          _held = state.copyWith(phase: EntryPhase.reviewed);
          state = _doubt(attempt);
          return;
      }
    } on Object {
      _notStored(epoch);
      return;
    }
    final String routeId;
    switch (target) {
      case ExistingRouteTarget():
        routeId = target.routeId;
      case NewRouteTarget():
        final created = await _createRoute(target, epoch);
        if (created == null) {
          return;
        }
        routeId = created;
    }
    final attempt = CommitAttempt(key: newCommitKey(), batchId: batch!.id!, routeId: routeId, version: version);
    // Guardada antes do envio: se o app morrer daqui em diante, a dúvida reaparece ao abrir. Sem guardar, nada é enviado.
    final account = _account;
    try {
      if (account == null) {
        throw StateError('sessão sem conta');
      }
      await _attempts.save(account, attempt);
    } on Object {
      _notStored(epoch);
      return;
    }
    if (epoch != _epoch) {
      _attempts.remove(account, key: attempt.key).ignore(); // a sessão mudou antes do envio
      return;
    }
    state = state.copyWith(attempt: attempt);
    try {
      final result = await _routes.commit(
        routeId,
        attempt.batchId,
        version: attempt.version,
        idempotencyKey: attempt.key,
      );
      if (epoch != _epoch) {
        return;
      }
      _finish(
        CommitOutcome(
          routeId: routeId,
          routeName: result.route?.name,
          stops: result.stopsCreated ?? 0,
          parcels: result.parcelsCreated ?? 0,
          mergedIntoExistingStops: result.mergedIntoExistingStops ?? 0,
          reconciled: false,
        ),
      );
    } on ApiFailure catch (failure) {
      if (epoch != _epoch) {
        return;
      }
      await _afterCommitFailure(failure, epoch);
    }
  }

  void _notStored(int epoch) {
    if (epoch == _epoch) {
      state = state.copyWith(phase: EntryPhase.reviewed, decisionNotice: DecisionNotice.commitNotStored);
    }
  }

  /// Sucesso comprovado: nada do rascunho fica (texto, lote, destino, tentativa). Só o resultado da mensagem.
  void _finish(CommitOutcome outcome) {
    _forgetAttempt();
    _invalidateBatch();
    state = AddressEntryState(phase: EntryPhase.done, outcome: outcome);
    ref.invalidate(todayRoutesProvider);
    ref.read(selectedRouteProvider.notifier).select(outcome.routeId);
  }

  /// `POST /routes` com a chave da intenção. Devolve o id da rota, ou null depois de registrar a falha.
  Future<String?> _createRoute(NewRouteTarget target, int epoch) async {
    try {
      final created = await _routes.create(target.day, idempotencyKey: target.key);
      if (epoch != _epoch) {
        return null;
      }
      // A rota existe: vira o destino. Repetir a tentativa usa esta rota; escolher "Nova rota" começa outra intenção.
      state = state.copyWith(target: ExistingRouteTarget(created.id!), createUncertain: false);
      ref.invalidate(todayRoutesProvider);
      return created.id!;
    } on ApiFailure catch (failure) {
      if (epoch != _epoch) {
        return null;
      }
      final uncertain = failure is TimeoutFailure || failure is NetworkFailure || failure is ServerFailure;
      final stale =
          failure is NotFoundFailure || (failure is ConflictFailure && failure.code == 'IDEMPOTENCY_KEY_REUSED');
      state = state.copyWith(
        phase: EntryPhase.reviewed,
        failure: failure,
        // Sem resposta: a mesma intenção (mesma chave) fica para a nova tentativa, que devolve a mesma rota.
        createUncertain: uncertain,
        // A intenção não vale mais (rota arquivada ou chave de outro pedido): exige escolher de novo.
        clearTarget: stale,
        targetInvalidated: stale ? true : null,
      );
      if (uncertain || stale) {
        ref.invalidate(todayRoutesProvider);
      }
      return null;
    }
  }

  Future<void> _afterCommitFailure(ApiFailure failure, int epoch) async {
    if (!_refused(failure)) {
      await _settleCommit(epoch, failure);
      return;
    }
    _forgetAttempt();
    var next = state.copyWith(phase: EntryPhase.reviewed, failure: failure, clearAttempt: true);
    if (failure is NotFoundFailure) {
      // A rota sumiu (arquivada em outro aparelho): esquece a escolha; o lote continua intacto.
      next = next.copyWith(clearTarget: true, createUncertain: false, targetInvalidated: true);
      ref.invalidate(todayRoutesProvider);
    }
    if (failure is UnauthorizedFailure) {
      // A sessão já foi renovada (sem ela, o app sai desta tela). O transporte não reenvia confirmação (ADR-0011).
      next = next.copyWith(clearFailure: true, decisionNotice: DecisionNotice.commitNotSent);
    }
    state = next;
    if (failure is ConflictFailure && failure.code == 'VERSION_CONFLICT') {
      // O lote mudou em outro aparelho: mostra o do servidor e pede nova conferência. A versão nunca é trocada sozinha.
      state = state.copyWith(sync: BatchSync.checking, clearFailure: true);
      await _resync(epoch);
      return;
    }
    if (failure is ConflictFailure && failure.code == 'IMPORT_NOT_READY') {
      await refresh();
      if (epoch == _epoch) {
        state = state.copyWith(failure: failure);
      }
    }
  }

  static bool _alreadyUsed(ApiFailure failure) =>
      failure is ConflictFailure && failure.code == 'IMPORT_ALREADY_COMMITTED';

  static bool _keyReused(ApiFailure failure) => failure is ConflictFailure && failure.code == 'IDEMPOTENCY_KEY_REUSED';

  /// O servidor recusou a confirmação sem ligar o lote? Qualquer outra falha deixa dúvida.
  static bool _refused(ApiFailure failure) => switch (failure) {
    ConflictFailure() => !_alreadyUsed(failure) && !_keyReused(failure),
    ValidationFailure() ||
    UnauthorizedFailure() ||
    ForbiddenFailure() ||
    NotFoundFailure() ||
    RuleViolationFailure() ||
    RateLimitedFailure() ||
    InsecureConnectionFailure() => true,
    _ => false,
  };

  /// "Conferir de novo": pede ao servidor que decida a mesma tentativa, sem repetir a confirmação.
  Future<void> checkCommit() async {
    if (!state.commitUncertain || state.busy) {
      return;
    }
    await _settleCommit(_epoch, null);
  }

  /// Resolve a dúvida. Com tentativa deste aparelho, só a recuperação decide ([_recover]). Sem ela (o lote foi usado por
  /// outro aparelho), basta saber em que rota ele está.
  Future<void> _settleCommit(int epoch, ApiFailure? cause) =>
      state.attempt == null ? _findRoute(epoch, cause) : _recover(state.attempt!, epoch, cause);

  /// `POST /imports/{id}/commit-recovery` com os dados da tentativa. Só libera a edição o `NOT_APPLIED` desta tentativa:
  /// falta de rede, 404, 409, 503 ou resposta incompleta não provam nada, e tudo segue bloqueado.
  Future<void> _recover(CommitAttempt attempt, int epoch, ApiFailure? cause) async {
    _stopPolling();
    final seq = ++_syncSeq;
    bool current() => epoch == _epoch && seq == _syncSeq && identical(state.attempt, attempt);
    state = state.copyWith(commitUncertain: true, sync: BatchSync.checking, clearFailure: true);
    try {
      final decided = await _imports.recoverCommit(attempt);
      if (!current()) {
        return;
      }
      final fresh = decided.batch;
      if (provesCommitted(attempt, decided)) {
        await _linked(fresh!, epoch, own: decided.attempt == RecoveryResponseAttempt.own);
        return;
      }
      if (provesNotApplied(attempt, decided)) {
        _forgetAttempt();
        state = state.copyWith(commitUncertain: false, clearAttempt: true);
        _reconcile(fresh!);
        state = state.copyWith(decisionNotice: DecisionNotice.commitNotApplied);
        return;
      }
      // Resposta incompleta ou contraditória não prova nada: a tentativa continua guardada.
      state = state.copyWith(phase: EntryPhase.reviewed, sync: BatchSync.inSync, failure: cause);
    } on ApiFailure catch (failure) {
      if (!current()) {
        return;
      }
      if (_keyReused(failure)) {
        // O lote está numa rota, com outros dados: falta só saber qual.
        await _findRoute(epoch, failure);
        return;
      }
      state = state.copyWith(phase: EntryPhase.reviewed, sync: BatchSync.inSync, failure: cause ?? failure);
    }
  }

  /// O servidor já disse que o lote foi usado: consulta em que rota. Sem essa evidência, tudo segue bloqueado.
  Future<void> _findRoute(int epoch, ApiFailure? cause) async {
    final id = state.batch?.id;
    if (id == null) {
      return;
    }
    _stopPolling();
    final seq = ++_syncSeq;
    state = state.copyWith(commitUncertain: true, sync: BatchSync.checking, clearFailure: true);
    try {
      final fresh = await _imports.get(id);
      if (epoch != _epoch || seq != _syncSeq || fresh.id != state.batch?.id) {
        return;
      }
      if (fresh.committedRouteId != null) {
        await _linked(fresh, epoch);
        return;
      }
      // Respostas contraditórias: vale a mais cautelosa, até a pessoa conferir de novo.
      state = state.copyWith(phase: EntryPhase.reviewed, sync: BatchSync.inSync, failure: cause);
    } on ApiFailure catch (failure) {
      if (epoch == _epoch && seq == _syncSeq) {
        state = state.copyWith(phase: EntryPhase.reviewed, sync: BatchSync.inSync, failure: cause ?? failure);
      }
    }
  }

  /// O servidor disse em que rota o lote está. É sucesso só se ele atribuiu a gravação a esta tentativa ([own]); em
  /// qualquer outro caso mostra o vínculo real, e as linhas não voltam para uma lista nova.
  Future<void> _linked(BatchResponse batch, int epoch, {bool own = false}) async {
    final routeId = batch.committedRouteId!;
    _stopPolling();
    final seq = ++_syncSeq;
    state = state.copyWith(commitUncertain: true, sync: BatchSync.checking);
    final route = await _routes.get(routeId).then<RouteDetails?>((r) => r, onError: (_) => null);
    if (epoch != _epoch || seq != _syncSeq) {
      return;
    }
    if (own) {
      _finish(
        CommitOutcome(
          routeId: routeId,
          routeName: route?.name,
          // stats.stops inclui as linhas sem grupo (paradas individuais); stopGroups não.
          stops: batch.stats?.stops ?? batch.stopGroups?.length ?? 0,
          parcels: (batch.lines ?? const []).where((l) => l.resolution != LineResponseResolution.ignored).length,
          mergedIntoExistingStops: 0,
          reconciled: true,
        ),
      );
      return;
    }
    _forgetAttempt();
    state = state.copyWith(
      batch: batch,
      phase: EntryPhase.reviewed,
      sync: BatchSync.inSync,
      commitUncertain: false,
      linkedRoute: LinkedRoute(id: routeId, name: route?.name),
      clearAttempt: true,
      clearPending: true,
      clearDecision: true,
      clearFailure: true,
    );
    ref.invalidate(todayRoutesProvider);
  }

  /// Depois de mostrar o resultado: limpa também o resultado.
  void finish() => discard();
}

/// Ainda há linha sendo localizada pelo servidor.
bool isLocating(BatchResponse batch) =>
    (batch.lines ?? const []).any((l) => l.geo?.status == GeoStatus.pending || l.geo?.status == GeoStatus.processing);
