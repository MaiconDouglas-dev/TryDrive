import 'package:dio/dio.dart';

/// Operações que o transporte nunca reenvia sozinho, mesmo com `Idempotency-Key`: nem por falha de rede ou 503
/// (`RetryInterceptor`), nem depois de renovar a sessão (`AuthInterceptor`).
///
/// A chave da confirmação do lote identifica a tentativa, mas quem decide uma confirmação sem resposta é a recuperação
/// (`POST /imports/{id}/commit-recovery`), chamada pelo controlador (ADR-0011).
abstract final class ReplayPolicy {
  static final _importCommit = RegExp(r'/routes/[^/]+/imports/[^/]+/commit/?$');

  static bool isSingleSend(RequestOptions options) =>
      options.method.toUpperCase() == 'POST' && _importCommit.hasMatch(options.uri.path);
}
