import 'dart:math';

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

/// Chave nova para uma intenção de criar rota: 32 caracteres hexadecimais aleatórios (`Idempotency-Key`).
String newIntentKey([Random? random]) => 'route-${_hex(random)}';

/// Chave nova para uma tentativa de confirmação.
String newCommitKey([Random? random]) => 'commit-${_hex(random)}';

String _hex(Random? random) {
  final r = random ?? Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
