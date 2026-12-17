import 'dart:async';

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

/// Resultado do último logout, para a tela de entrada avisar quando a limpeza no aparelho não foi garantida
/// ([LogoutCleanup.unverified]). Some no próximo login.
final logoutNoticeProvider = NotifierProvider<LogoutNotice, LogoutCleanup?>(LogoutNotice.new);

/// Resultado de uma exclusão de conta, mostrado na tela de entrar depois que o app sai da conta.
enum AccountClosure { deleted, deletionPending }

class AccountClosureNotice {
  const AccountClosureNotice(this.closure, {this.appleManualRevocation = false});

  final AccountClosure closure;

  /// O acesso na Apple não pôde ser revogado pelo servidor: a tela explica como fazer no iPhone.
  final bool appleManualRevocation;
}

final accountClosureNoticeProvider = NotifierProvider<AccountClosureNoticeNotifier, AccountClosureNotice?>(
  AccountClosureNoticeNotifier.new,
);

class AccountClosureNoticeNotifier extends Notifier<AccountClosureNotice?> {
  @override
  AccountClosureNotice? build() => null;

  void set(AccountClosureNotice? value) => state = value;
}

class LogoutNotice extends Notifier<LogoutCleanup?> {
  @override
  LogoutCleanup? build() => null;

  void set(LogoutCleanup? value) => state = value;
}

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
      if (session == null && _store.cleanupPending) {
        unawaited(_finishPendingLogout());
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
    ref.read(logoutNoticeProvider.notifier).set(null);
    ref.read(accountClosureNoticeProvider.notifier).set(null);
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
  /// Devolve se a limpeza no aparelho foi garantida (CTO REVIEW 010, 1.1).
  Future<LogoutCleanup> logout() async {
    final session = await _store.read();
    final cleanup = await _store.clear();
    ref.read(logoutNoticeProvider.notifier).set(cleanup);
    state = SessionStatus.unauthenticated;
    if (session != null) {
      await _revoke(session.tokens.refreshToken);
    }
    return cleanup;
  }

  /// A sessão já foi encerrada no servidor (sair de todos os aparelhos, conta excluída): só limpa o aparelho, com a
  /// mesma garantia de [logout] contra a sessão reaparecer.
  Future<LogoutCleanup> endedRemotely() async {
    final cleanup = await _store.clear();
    ref.read(logoutNoticeProvider.notifier).set(cleanup);
    state = SessionStatus.unauthenticated;
    return cleanup;
  }

  /// Logout anterior cuja limpeza ficou pendente: revoga no servidor (se o token ficou guardado) e apaga de novo.
  Future<void> _finishPendingLogout() async {
    final refresh = await _store.pendingRevocation();
    if (refresh != null) {
      await _revoke(refresh);
    }
    await _store.completeCleanup();
  }

  Future<void> _revoke(String refreshToken) async {
    try {
      await ref.read(deliveryApiProvider).auth.authLogout(body: RefreshRequest(refreshToken: refreshToken));
    } on Object {
      // Sem rede ou servidor fora: o refresh expira sozinho no servidor; sem detalhe em log.
    }
  }
}
