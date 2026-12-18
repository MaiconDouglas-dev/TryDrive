import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';
import '../../routes/application/home_providers.dart';
import '../../routes/data/routes_repository.dart';
import '../data/imports_repository.dart';
import '../domain/address_input.dart';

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

  /// Lote ligado à rota.
  done,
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

class AddressEntryState {
  const AddressEntryState({
    this.text = '',
    this.phase = EntryPhase.editing,
    this.batch,
    this.failure,
    this.stalled = false,
    this.targetRouteId,
    this.createdRouteId,
    this.outcome,
  });

  /// Rascunho: uma linha por endereço. Fica só em memória.
  final String text;
  final EntryPhase phase;

  /// Último estado do lote no servidor (o do rascunho atual).
  final BatchResponse? batch;

  /// Falha da última ação (a tela mostra a mensagem e a saída possível).
  final ApiFailure? failure;

  /// A localização demorou além do limite: a consulta automática parou e o usuário pode consultar de novo.
  final bool stalled;

  /// Rota escolhida pelo usuário para receber as paradas (nula: criar a rota do dia).
  final String? targetRouteId;

  /// Rota criada nesta confirmação. Guardada para não criar outra se a associação falhar.
  final String? createdRouteId;
  final CommitOutcome? outcome;

  DraftPreview get preview => DraftPreview.of(text);
  bool get hasDraft => text.trim().isNotEmpty || batch != null;
  bool get busy => phase == EntryPhase.submitting || phase == EntryPhase.committing;

  AddressEntryState copyWith({
    String? text,
    EntryPhase? phase,
    BatchResponse? batch,
    bool clearBatch = false,
    ApiFailure? failure,
    bool clearFailure = false,
    bool? stalled,
    String? targetRouteId,
    bool clearTarget = false,
    String? createdRouteId,
    bool clearCreated = false,
    CommitOutcome? outcome,
  }) => AddressEntryState(
    text: text ?? this.text,
    phase: phase ?? this.phase,
    batch: clearBatch ? null : batch ?? this.batch,
    failure: clearFailure ? null : failure ?? this.failure,
    stalled: stalled ?? this.stalled,
    targetRouteId: clearTarget ? null : targetRouteId ?? this.targetRouteId,
    createdRouteId: clearCreated ? null : createdRouteId ?? this.createdRouteId,
    outcome: outcome ?? this.outcome,
  );
}

/// Escolha "nova rota de hoje" no destino (o servidor não tem id para ela ainda).
const newRouteChoice = '__new_route__';

/// Intervalos da consulta ao lote: 1, 2, 3, 4 e depois 5 segundos.
const pollDelays = [Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 3), Duration(seconds: 4)];
const pollMaxDelay = Duration(seconds: 5);

/// Depois disso sem terminar, a consulta automática para (nada de carregamento infinito).
const pollGiveUpAfter = Duration(minutes: 3);

/// Rascunho e lote em andamento. Vive enquanto a sessão vive (navegar não perde nada) e recomeça do zero ao sair da
/// conta ou trocar de conta, porque observa a geração da sessão.
final addressEntryProvider = NotifierProvider<AddressEntryController, AddressEntryState>(AddressEntryController.new);

class AddressEntryController extends Notifier<AddressEntryState> {
  Timer? _timer;
  CancelToken? _poll;
  AppLifecycleListener? _lifecycle;
  bool _paused = false;
  int _attempt = 0;
  DateTime? _pollStarted;

  /// Muda a cada envio, descarte ou troca de rascunho: respostas de uma etapa anterior são ignoradas.
  int _epoch = 0;

  /// Rotas do dia antes de tentar criar uma: se a criação tiver resultado incerto, a rota nova é achada por diferença.
  Set<String>? _routesBeforeCreate;

  ImportsRepository get _imports => ref.read(importsRepositoryProvider);
  RoutesRepository get _routes => ref.read(routesRepositoryProvider);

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
    _epoch++;
    _routesBeforeCreate = null;
    return const AddressEntryState();
  }

  // ---- rascunho (só no aparelho) ----

  /// Troca o texto inteiro. Se havia um lote verificado de outro texto, ele deixa de valer.
  void setText(String text) {
    if (state.busy || text == state.text) {
      return;
    }
    _invalidateBatch();
    state = state.copyWith(text: text, phase: EntryPhase.editing, clearBatch: true, clearFailure: true);
  }

  /// Acrescenta uma linha (endereço digitado campo a campo).
  void appendLine(String line) {
    final current = state.text.trimRight();
    setText(current.isEmpty ? line : '$current\n$line');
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

  void chooseRoute(String? routeId) {
    if (state.busy) {
      return;
    }
    state = routeId == null ? state.copyWith(clearTarget: true) : state.copyWith(targetRouteId: routeId);
  }

  /// Descarta tudo (rascunho, lote e consulta). O lote não usado fica no servidor até a retenção apagá-lo.
  void discard() {
    _invalidateBatch();
    _routesBeforeCreate = null;
    state = const AddressEntryState();
  }

  // ---- verificação no servidor ----

  /// Envia as linhas úteis em `POST /imports` e passa a acompanhar a localização.
  Future<void> submit() async {
    final preview = state.preview;
    if (state.busy || !preview.canSubmit) {
      return;
    }
    _invalidateBatch();
    final epoch = _epoch;
    state = state.copyWith(phase: EntryPhase.submitting, clearBatch: true, clearFailure: true, stalled: false);
    try {
      final batch = await _imports.create(preview.text);
      if (epoch != _epoch) {
        return;
      }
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
    _stopPolling();
    _attempt = 0;
    _pollStarted = DateTime.now();
    state = state.copyWith(stalled: false, clearFailure: true);
    await _pollOnce();
  }

  /// `POST /imports/{id}/geocoding/retry`: volta as linhas `FAILED` para a fila.
  Future<void> retryGeocoding() async {
    final id = state.batch?.id;
    if (id == null || state.busy) {
      return;
    }
    final epoch = _epoch;
    state = state.copyWith(clearFailure: true, stalled: false);
    try {
      final batch = await _imports.retryGeocoding(id);
      if (epoch == _epoch) {
        _applyBatch(batch);
      }
    } on ApiFailure catch (failure) {
      if (epoch == _epoch) {
        state = state.copyWith(failure: failure);
      }
    }
  }

  void _applyBatch(BatchResponse batch) {
    final pending = isLocating(batch);
    state = state.copyWith(
      batch: batch,
      phase: pending ? EntryPhase.verifying : EntryPhase.reviewed,
      clearFailure: true,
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
    if (id == null) {
      return;
    }
    final epoch = _epoch;
    final token = CancelToken();
    _poll = token;
    try {
      final batch = await _imports.get(id, cancelToken: token);
      if (epoch != _epoch || batch.id != state.batch?.id) {
        return;
      }
      _applyBatch(batch);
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

  /// Só depois do toque explícito em um lote pronto: liga o lote à rota [routeId] ou, sem ela, à rota criada numa
  /// tentativa anterior ou a uma rota nova do dia [day].
  Future<void> confirm(DateTime day, {String? routeId}) async {
    final batch = state.batch;
    if (state.busy || state.phase != EntryPhase.reviewed || batch?.id == null || batch!.readyToCommit != true) {
      return;
    }
    final epoch = _epoch;
    state = state.copyWith(phase: EntryPhase.committing, clearFailure: true);
    routeId ??= state.createdRouteId;
    try {
      if (routeId == null) {
        final created = await _createRoute(day);
        if (epoch != _epoch) {
          return;
        }
        routeId = created;
        // A rota existe a partir daqui: vira o destino escolhido (uma nova tentativa não cria outra).
        state = state.copyWith(createdRouteId: created, targetRouteId: created);
        ref.invalidate(todayRoutesProvider);
      }
      final outcome = await _commit(routeId, batch.id!);
      if (epoch != _epoch) {
        return;
      }
      _routesBeforeCreate = null;
      state = state.copyWith(phase: EntryPhase.done, outcome: outcome, clearFailure: true);
      ref.invalidate(todayRoutesProvider);
      ref.read(selectedRouteProvider.notifier).select(outcome.routeId);
    } on ApiFailure catch (failure) {
      if (epoch != _epoch) {
        return;
      }
      await _afterCommitFailure(failure, routeId);
    }
  }

  Future<void> _afterCommitFailure(ApiFailure failure, String? routeId) async {
    var next = state.copyWith(phase: EntryPhase.reviewed, failure: failure);
    if (failure is NotFoundFailure && routeId != null) {
      // A rota sumiu (arquivada em outro aparelho): esquece a escolha; o lote continua intacto.
      next = next.copyWith(clearTarget: routeId == state.targetRouteId, clearCreated: routeId == state.createdRouteId);
      ref.invalidate(todayRoutesProvider);
    }
    state = next;
    if (failure is ConflictFailure && failure.code == 'IMPORT_NOT_READY') {
      await refresh();
      state = state.copyWith(failure: failure);
    }
  }

  /// Cria a rota do dia. `POST /routes` não é idempotente: com resultado incerto (timeout, queda), confere a lista do
  /// dia e usa a rota que surgiu, em vez de criar outra.
  Future<String> _createRoute(DateTime day) async {
    final retrying = _routesBeforeCreate != null;
    final before = _routesBeforeCreate ??= {for (final r in await _routes.listDay(day)) ?r.id};
    if (retrying) {
      // Tentativa anterior sem resposta: a rota pode ter sido criada mesmo assim.
      final surfaced = await _routeCreatedSince(day, before);
      if (surfaced != null) {
        return surfaced;
      }
    }
    try {
      final created = await _routes.create(day);
      return created.id!;
    } on ApiFailure catch (failure) {
      if (failure is TimeoutFailure || failure is NetworkFailure || failure is ServerFailure) {
        final found = await _routeCreatedSince(day, before);
        if (found != null) {
          return found;
        }
      }
      rethrow;
    }
  }

  Future<String?> _routeCreatedSince(DateTime day, Set<String> before) async {
    final List<RouteSummary> now;
    try {
      now = await _routes.listDay(day);
    } on ApiFailure {
      return null;
    }
    final fresh = now.where((r) => r.id != null && !before.contains(r.id)).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return fresh.isEmpty ? null : fresh.first.id;
  }

  /// Liga o lote. Sem idempotência no servidor: com resultado incerto, confere `committedRouteId` antes de repetir.
  Future<CommitOutcome> _commit(String routeId, String batchId) async {
    try {
      final result = await _routes.commit(routeId, batchId);
      return CommitOutcome(
        routeId: routeId,
        routeName: result.route?.name,
        stops: result.stopsCreated ?? 0,
        parcels: result.parcelsCreated ?? 0,
        mergedIntoExistingStops: result.mergedIntoExistingStops ?? 0,
        reconciled: false,
      );
    } on ApiFailure catch (failure) {
      final uncertain = failure is TimeoutFailure || failure is NetworkFailure || failure is ServerFailure;
      final alreadyUsed = failure is ConflictFailure && failure.code == 'IMPORT_ALREADY_COMMITTED';
      if (!uncertain && !alreadyUsed) {
        rethrow;
      }
      final BatchResponse batch;
      try {
        batch = await _imports.get(batchId);
      } on ApiFailure {
        throw failure;
      }
      if (batch.committedRouteId != routeId) {
        throw alreadyUsed ? const ConflictFailure(code: 'IMPORT_ALREADY_COMMITTED') : failure;
      }
      final route = await _routes.get(routeId).then<RouteDetails?>((r) => r, onError: (_) => null);
      final lines = batch.lines ?? const [];
      final used = lines.where((l) => l.resolution != LineResponseResolution.ignored).length;
      return CommitOutcome(
        routeId: routeId,
        routeName: route?.name,
        stops: batch.stopGroups?.length ?? batch.stats?.stops ?? 0,
        parcels: used,
        mergedIntoExistingStops: 0,
        reconciled: true,
      );
    }
  }

  /// Depois de mostrar o resultado: limpa o rascunho (nada de endereço fica no aparelho).
  void finish() => discard();
}

/// Ainda há linha sendo localizada pelo servidor.
bool isLocating(BatchResponse batch) =>
    (batch.lines ?? const []).any((l) => l.geo?.status == GeoStatus.pending || l.geo?.status == GeoStatus.processing);
