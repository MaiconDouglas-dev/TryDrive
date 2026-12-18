import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../diagnostics/failure_messages.dart';
import '../domain/address_input.dart';

/// Textos em português para o que o servidor devolve. Nunca mostra `detail`, endereço ou coordenada do servidor.
String issueMessage(AppLocalizations l10n, IssueCode? code) => switch (code) {
  IssueCode.missingStreet => l10n.issueMissingStreet,
  IssueCode.missingNumber => l10n.issueMissingNumber,
  IssueCode.noNumber => l10n.issueNoNumber,
  IssueCode.invalidCep => l10n.issueInvalidCep,
  IssueCode.cepStateMismatch => l10n.issueCepStateMismatch,
  IssueCode.missingLocality => l10n.issueMissingLocality,
  IssueCode.missingCep => l10n.issueMissingCep,
  IssueCode.duplicateParcel => l10n.issueDuplicateParcel,
  IssueCode.possibleDuplicate => l10n.issuePossibleDuplicate,
  IssueCode.lowConfidence => l10n.issueLowConfidence,
  IssueCode.lineTooLong => l10n.issueLineTooLong,
  _ => l10n.issueUnknown,
};

String? geoMessage(AppLocalizations l10n, GeoStatus? status) => switch (status) {
  GeoStatus.located || GeoStatus.manual => l10n.entryGeoLocated,
  GeoStatus.pending || GeoStatus.processing => l10n.entryGeoPending,
  GeoStatus.needsReview => l10n.entryGeoNeedsReview,
  GeoStatus.ambiguous => l10n.entryGeoAmbiguous,
  GeoStatus.notFound => l10n.entryGeoNotFound,
  GeoStatus.outOfCoverage => l10n.entryGeoOutOfCoverage,
  GeoStatus.failed => l10n.entryGeoFailed,
  GeoStatus.ignored => l10n.entryGeoIgnored,
  _ => null,
};

String blockerMessage(AppLocalizations l10n, String code) => switch (code) {
  'LOCATION_PENDING' => l10n.blockerLocationPending,
  'GROUP_NOT_CONFIRMED' => l10n.blockerGroupNotConfirmed,
  'NO_ACTIVE_LINES' => l10n.blockerNoActiveLines,
  _ => l10n.blockerNotReady,
};

String inputErrorMessage(AppLocalizations l10n, AddressInputError error) => switch (error) {
  AddressInputError.streetRequired => l10n.entryErrorStreetRequired,
  AddressInputError.numberRequired => l10n.entryErrorNumberRequired,
  AddressInputError.numberInvalid => l10n.entryErrorNumberInvalid,
  AddressInputError.stateInvalid => l10n.entryErrorStateInvalid,
  AddressInputError.postalCodeInvalid => l10n.entryErrorPostalCodeInvalid,
  AddressInputError.localityRequired => l10n.entryErrorLocalityRequired,
  AddressInputError.parcelInvalid => l10n.entryErrorParcelInvalid,
  AddressInputError.tooLong => l10n.entryErrorTooLong,
};

/// Mensagem de uma falha ao verificar ou confirmar a lista.
String entryFailureMessage(AppLocalizations l10n, ApiFailure failure) => switch (failure) {
  ConflictFailure(code: 'PARCEL_ALREADY_IN_ROUTE', :final lineNos) => l10n.entryErrorParcelInRoute(
    lineNos.length,
    lineNos.join(', '),
  ),
  ConflictFailure(code: 'ROUTE_STOP_LIMIT') => l10n.entryErrorRouteLimit,
  ConflictFailure(code: 'IMPORT_LIMIT_REACHED') => l10n.entryErrorImportLimit,
  ConflictFailure(code: 'IMPORT_ALREADY_COMMITTED') => l10n.entryErrorAlreadyUsed,
  ConflictFailure(code: 'IMPORT_NOT_READY') => l10n.entryErrorNotReady,
  ConflictFailure(code: 'IDEMPOTENCY_KEY_REUSED') => l10n.entryErrorIntentReused,
  ForbiddenFailure(code: 'ENTITLEMENT_EXCEEDED', :final limit?) => l10n.entryErrorPlanLimit(limit),
  ForbiddenFailure(code: 'ENTITLEMENT_EXCEEDED') => l10n.entryErrorPlanLimitGeneric,
  NotFoundFailure() => l10n.entryErrorRouteGone,
  _ => failureMessage(l10n, failure),
};
