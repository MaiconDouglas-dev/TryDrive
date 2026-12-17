import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_providers.dart';
import '../api/generated/exports.dart' show RefreshRequest;
import 'token_store.dart';

/// Estado da sessão que decide a navegação (docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md §3.1).
///
/// A abertura do app só lê o armazenamento seguro do aparelho: **nenhuma chamada de rede** decide se o usuário entra.
/// "Sem conexão" não é um estado de abertura; é tratado por tela, quando uma chamada falhar.
enum SessionStatus {
  /// Lendo o armazenamento seguro (frações de segundo; a tela é igual à splash nativa).
  initializing,

  /// Não há sessão guardada.
  unauthenticated,

  /// Há sessão guardada; o access token pode estar vencido e será renovado na primeira chamada.
  authenticated,

  /// O servidor recusou a renovação (sessão revogada ou vencida): volta à entrada com aviso.
  expired,

  /// Falha ao ler o armazenamento seguro: tela de recuperação com "Tentar de novo".
  failed,
}

final appSessionProvider = NotifierProvider<AppSession, SessionStatus>(AppSession.new);

class AppSession extends Notifier<SessionStatus> {
  @override
  SessionStatus build() {
    Future.microtask(_restore);
    return SessionStatus.initializing;
  }

  TokenStore get _store => ref.read(tokenStoreProvider);

  Future<void> _restore() async {
    try {
      final session = await _store.read();
      if (state == SessionStatus.initializing) {
        state = session == null ? SessionStatus.unauthenticated : SessionStatus.authenticated;
      }
    } on Object {
      state = SessionStatus.failed; // detalhe do erro não é exibido nem registrado com dados
    }
  }

  /// Tela de recuperação: tenta ler o armazenamento de novo.
  Future<void> retry() {
    state = SessionStatus.initializing;
    return _restore();
  }

  /// Login concluído (ciclo 3.1.3): abre uma geração nova de sessão.
  Future<void> signedIn(SessionTokens tokens) async {
    await _store.start(tokens);
    state = SessionStatus.authenticated;
  }

  /// Chamado pelo AuthInterceptor quando o servidor recusa a renovação da sessão atual.
  void expired() {
    if (state == SessionStatus.authenticated) {
      state = SessionStatus.expired;
    }
  }

  /// Logout: apaga a sessão do aparelho **antes** de qualquer rede (sai mesmo sem sinal) e depois tenta revogar o
  /// refresh token no servidor, sem bloquear nem expor falhas. A navegação limpa o histórico ao trocar de estado.
  Future<void> logout() async {
    final session = await _store.read();
    await _store.clear();
    state = SessionStatus.unauthenticated;
    if (session != null) {
      try {
        await ref
            .read(deliveryApiProvider)
            .auth
            .authLogout(body: RefreshRequest(refreshToken: session.tokens.refreshToken));
      } on Object {
        // Sem rede ou servidor fora: o token local já foi apagado e o refresh expira sozinho no servidor.
      }
    }
  }
}
