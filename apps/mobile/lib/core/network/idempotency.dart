import 'dart:math';

final _random = Random.secure();

/// Chave para `Idempotency-Key` (128 bits aleatórios em hex; o backend aceita 8–100 caracteres `[A-Za-z0-9_.:-]`).
///
/// Gere UMA chave por ação do usuário e reutilize-a em todas as tentativas dessa ação (inclusive após reabrir o app,
/// quando a fila offline existir): é isso que torna o reenvio seguro.
String newIdempotencyKey() => List.generate(16, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
