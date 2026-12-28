import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../diagnostics/failure_messages.dart';
import '../application/address_entry_controller.dart';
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
  GeoStatus.located => l10n.entryGeoLocated,
  GeoStatus.manual => l10n.entryGeoManual,
  GeoStatus.pending || GeoStatus.processing => l10n.entryGeoPending,
  GeoStatus.needsReview => l10n.entryGeoNeedsReview,
  GeoStatus.ambiguous => l10n.entryGeoAmbiguous,
  GeoStatus.notFound => l10n.entryGeoNotFound,
  GeoStatus.outOfCoverage => l10n.entryGeoOutOfCoverage,
  GeoStatus.failed => l10n.entryGeoFailed,
  GeoStatus.ignored => l10n.entryGeoIgnored,
  _ => null,
};

/// Rua e número da linha; sem eles, o texto original.
String lineTitle(AppLocalizations l10n, LineResponse line) {
  final f = line.fields;
  final street = [f?.street, f?.number].whereType<String>().where((s) => s.isNotEmpty).join(', ');
  return street.isEmpty ? (line.raw ?? l10n.entryLineLabel(line.lineNo ?? 0)) : street;
}

/// Número da linha e o resto do endereço, inclusive o complemento e o pedido.
String linePlace(AppLocalizations l10n, LineResponse line) {
  final f = line.fields;
  final cityUf = [f?.city, f?.state].whereType<String>().where((s) => s.isNotEmpty).join('/');
  return [
    l10n.entryLineLabel(line.lineNo ?? 0),
    for (final v in [f?.complement, f?.district, cityUf, f?.postalCode, f?.parcelId])
      if (v != null && v.isNotEmpty) v,
  ].join(' · ');
}

/// O que fazer com a localização pendente.
String locationHelp(AppLocalizations l10n, LineResponse line) => switch (line.geo?.status) {
  GeoStatus.needsReview => l10n.locationHelpNeedsReview,
  GeoStatus.ambiguous => l10n.locationHelpAmbiguous,
  GeoStatus.outOfCoverage => l10n.locationHelpOutOfCoverage,
  GeoStatus.failed => l10n.locationHelpFailed,
  _ => l10n.locationHelpNotFound,
};

/// Texto de um candidato, só com os dados que o servidor mandou. [known]: há dado para reconhecer o lugar.
/// Dois candidatos com o mesmo texto não têm diferença que a pessoa possa ver.
({String title, String details, bool known}) candidateText(AppLocalizations l10n, CandidateView c) {
  final memory = c.provider == 'USER_MEMORY';
  final street = (c.matchedStreet ?? '').trim();
  final title = memory
      ? l10n.candidateMemory
      : street.isEmpty
      ? l10n.candidateNoStreet
      : [street, if (c.matchedNumber != null) '${c.matchedNumber}'].join(', ');
  final place = [c.locality, c.postalCode].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
  final details = [
    if (memory) l10n.candidateMemoryHelp,
    if (place.isNotEmpty) place,
    if (!memory) precisionMessage(l10n, c.precision),
    if (!memory) l10n.candidateSourceBase,
    ...{for (final reason in c.reasons ?? const <String>[]) ?reasonMessage(l10n, reason)},
  ];
  return (title: title, details: details.join('\n'), known: memory || street.isNotEmpty);
}

String precisionMessage(AppLocalizations l10n, String? precision) => switch (precision) {
  'ROOFTOP' => l10n.precisionRooftop,
  'ROOFTOP_ESTIMATED' => l10n.precisionRooftopEstimated,
  'STREET_SEGMENT' => l10n.precisionStreetSegment,
  'STREET' => l10n.precisionStreet,
  'LOCALITY' => l10n.precisionLocality,
  _ => l10n.precisionUnknown,
};

/// Divergência entre o que foi digitado e o candidato; null para os códigos que não são divergência.
String? reasonMessage(AppLocalizations l10n, String reason) => switch (reason) {
  'FROM_USER_MEMORY' || 'MEMORY_NEEDS_CONFIRMATION' || 'IBGE_ESTIMATED_COORDINATE' => null,
  'STREET_APPROXIMATE' => l10n.reasonStreetApproximate,
  'STREET_TYPE_MISMATCH' => l10n.reasonStreetType,
  'NUMBER_NOT_FOUND' => l10n.reasonNumberNotFound,
  'NUMBER_SUFFIX_IGNORED' => l10n.reasonNumberSuffix,
  'NO_NUMBER' => l10n.issueNoNumber,
  'LOT_BLOCK_ADDRESS' || 'KILOMETER_MARK' => l10n.reasonNoDoorNumber,
  'DISTRICT_MISMATCH' => l10n.reasonDistrict,
  'CEP_MISMATCH' => l10n.reasonCep,
  'CEP_NOT_IN_BASE' => l10n.reasonCepUnknown,
  'FAR_FROM_CEP_AREA' => l10n.reasonFarFromCep,
  'DISPERSED_POINTS' => l10n.reasonDispersed,
  'HOMONYM_STREETS' => l10n.reasonHomonym,
  'HOMONYM_RESOLVED_BY_DISTRICT' => l10n.reasonHomonymDistrict,
  'NO_POSTAL_CODE' => l10n.issueMissingCep,
  'COMPLEMENT_DIFFERS' => l10n.reasonComplement,
  'SNAP_FAR' => l10n.reasonSnapFar,
  'SNAP_FLAG' => l10n.reasonSnapFlag,
  _ => l10n.reasonUnknown,
};

/// Por que o rascunho não pode mudar agora ([AddressEntryState.draftLocked]).
String lockedMessage(AppLocalizations l10n, AddressEntryState state) =>
    state.commitLocked || state.recordUnreadable ? l10n.entryLocked : l10n.entryDecisionLocked;

String noticeMessage(AppLocalizations l10n, DecisionNotice notice) => switch (notice) {
  DecisionNotice.saved => l10n.reviewNoticeSaved,
  DecisionNotice.notSaved => l10n.reviewNoticeNotSaved,
  DecisionNotice.pointUnconfirmed => l10n.adjustUnconfirmed,
  DecisionNotice.pointRecovered => l10n.adjustRecovered,
  DecisionNotice.pointOutdated => l10n.adjustOutdated,
  DecisionNotice.groupChanged => l10n.reviewNoticeGroupChanged,
  DecisionNotice.commitNotApplied => l10n.entryCommitNotApplied,
  DecisionNotice.commitNotSent => l10n.entryCommitNotSent,
  DecisionNotice.commitNotStored => l10n.entryCommitNotStored,
  DecisionNotice.recordNotErased => l10n.entryRecordNotErased,
  DecisionNotice.heldDraft => l10n.entryHeldDraft,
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
  RuleViolationFailure(code: 'OUTSIDE_COVERAGE') => l10n.adjustOutsideCoverage,
  RuleViolationFailure(code: 'LOCATION_NOT_ROUTABLE') => l10n.reviewErrorNotRoutable,
  UnavailableFailure(code: 'ROUTING_UNAVAILABLE') => l10n.reviewErrorRoutingDown,
  NotFoundFailure() => l10n.entryErrorRouteGone,
  _ => failureMessage(l10n, failure),
};
