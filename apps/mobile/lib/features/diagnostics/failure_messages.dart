import '../../core/network/api_failure.dart';
import '../../l10n/app_localizations.dart';

/// Mensagem ao usuário por tipo de falha. Nunca mostra `detail` do servidor nem dados enviados.
String failureMessage(AppLocalizations l10n, ApiFailure failure) => switch (failure) {
  NetworkFailure() => l10n.errorNetwork,
  TimeoutFailure() => l10n.errorTimeout,
  UnavailableFailure() => l10n.errorUnavailable,
  RateLimitedFailure() => l10n.errorRateLimited,
  UnauthorizedFailure() => l10n.errorSessionExpired,
  InsecureConnectionFailure() => l10n.errorInsecure,
  _ => l10n.errorGeneric,
};
