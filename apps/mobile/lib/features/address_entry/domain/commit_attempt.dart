import 'dart:math';

import '../../../core/api/generated/delivery_api.dart';

/// Uma tentativa de confirmar o lote (ADR-0011): os dados que o app enviou e que a recuperação repete iguais. A versão é
/// a do lote que a pessoa conferiu; ela nunca é trocada pela atual, porque é ela que impede gravar o que não foi visto.
class CommitAttempt {
  const CommitAttempt({
    required this.key,
    required this.batchId,
    required this.routeId,
    required this.version,
    this.policy = 'REJECT',
  });

  final String key;
  final String batchId;
  final String routeId;
  final int version;

  /// `onDuplicateParcel` enviado. Hoje o app só usa `REJECT`.
  final String policy;
}

/// A resposta prova que a tentativa não vale mais? O lote é o mesmo, continua sem rota e já passou da versão enviada (é
/// isso que barra o pedido atrasado), com as linhas para refazer o rascunho.
bool provesNotApplied(CommitAttempt attempt, RecoveryResponse decided) {
  final batch = decided.batch;
  return decided.outcome == RecoveryResponseOutcome.notApplied &&
      decided.committedRouteId == null &&
      decided.attempt == null &&
      batch?.id == attempt.batchId &&
      batch?.committedRouteId == null &&
      (batch?.version ?? -1) > attempt.version &&
      (batch?.lines?.isNotEmpty ?? false);
}

/// A resposta prova em que rota o lote está? Os dois campos de destino concordam e a autoria é conhecida. `OWN` só vale
/// para a rota pedida; `OTHER` e `UNKNOWN` podem apontar outra, sem dar a gravação a esta tentativa.
bool provesCommitted(CommitAttempt attempt, RecoveryResponse decided) {
  final batch = decided.batch;
  final routeId = decided.committedRouteId;
  return decided.outcome == RecoveryResponseOutcome.committed &&
      routeId != null &&
      batch?.id == attempt.batchId &&
      batch?.committedRouteId == routeId &&
      switch (decided.attempt) {
        RecoveryResponseAttempt.own => routeId == attempt.routeId && (batch?.lines?.isNotEmpty ?? false),
        RecoveryResponseAttempt.other || RecoveryResponseAttempt.unknown => true,
        _ => false,
      };
}

/// Chave nova para uma intenção de criar rota: 32 caracteres hexadecimais aleatórios (`Idempotency-Key`).
String newIntentKey([Random? random]) => 'route-${_hex(random)}';

/// Chave nova para uma tentativa de confirmação.
String newCommitKey([Random? random]) => 'commit-${_hex(random)}';

String _hex(Random? random) {
  final r = random ?? Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
