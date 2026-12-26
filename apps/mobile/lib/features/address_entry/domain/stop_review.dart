import '../../../core/api/generated/delivery_api.dart';
import 'correction_match.dart';
import 'delivery_point.dart';

/// Regras da conferência de paradas (CTO REVIEW 014-A). O servidor decide o agrupamento e o que falta; aqui só se lê
/// o que ele devolveu.

/// A linha vira encomenda (não foi retirada da lista).
bool isActive(LineResponse line) => line.resolution != LineResponseResolution.ignored;

/// Pendência de texto (rua, número, CEP…), separada da localização.
bool needsTextReview(LineResponse line) => isActive(line) && line.status == LineResponseStatus.needsReview;

/// Pendência de localização que depende da pessoa ou de nova tentativa.
bool needsLocation(LineResponse line) =>
    isActive(line) &&
    switch (line.geo?.status) {
      GeoStatus.needsReview ||
      GeoStatus.ambiguous ||
      GeoStatus.notFound ||
      GeoStatus.outOfCoverage ||
      GeoStatus.failed => true,
      _ => false,
    };

/// Dá para apontar o local da linha no mapa? Vale também para a já localizada. Enquanto o servidor localiza, não.
bool canAdjustLocation(LineResponse line) =>
    isActive(line) &&
    switch (line.geo?.status) {
      GeoStatus.located || GeoStatus.manual => true,
      _ => needsLocation(line),
    };

/// O servidor aceita a linha como está? Todas as ocorrências precisam permitir. Uma linha longa corrigida à mão
/// voltaria a ser recusada se deixasse de ser `FIXED`.
bool canAcceptAsIs(LineResponse line) =>
    needsTextReview(line) &&
    (line.issues ?? const <Issue>[]).isNotEmpty &&
    line.issues!.every((i) => i.acceptable == true) &&
    !(line.rawTruncated == true && line.resolution == LineResponseResolution.fixed);

/// Grupos que esperam a pessoa confirmar ou separar.
List<StopGroup> pendingGroups(BatchResponse? batch) => [
  for (final group in batch?.stopGroups ?? const <StopGroup>[])
    if (group.basis == 'NEEDS_CONFIRMATION') group,
];

/// Todas as linhas do grupo, na ordem do lote.
List<LineResponse> groupLines(BatchResponse? batch, StopGroup group) => [
  for (final line in batch?.lines ?? const <LineResponse>[])
    if (group.lineNos?.contains(line.lineNo) ?? false) line,
];

/// Pendências de verdade: linhas a resolver e grupos a decidir.
int pendingCount(BatchResponse? batch) =>
    (batch?.lines ?? const <LineResponse>[]).where((l) => needsTextReview(l) || needsLocation(l)).length +
    pendingGroups(batch).length;

LineResponse? lineOf(BatchResponse? batch, int lineNo) =>
    (batch?.lines ?? const <LineResponse>[]).where((l) => l.lineNo == lineNo).firstOrNull;

/// Local, grupo ou separação decididos mudaram entre duas respostas? `lineChanged` só vê o texto e a resolução. Sair de
/// "localizando" para localizado é o andamento normal, não uma mudança.
bool placementChanged(LineResponse? before, LineResponse? after) =>
    (before?.standalone ?? false) != (after?.standalone ?? false) ||
    (before?.groupConfirmed ?? false) != (after?.groupConfirmed ?? false) ||
    (before?.geo?.location != null && !_samePoint(before, after)) ||
    (before?.geo?.location == null && after?.geo?.location?.source == LocationSource.candidate) ||
    (before?.geo?.location == null && after?.geo?.location?.source == LocationSource.manual);

bool _samePoint(LineResponse? a, LineResponse? b) {
  final (p, q) = (a?.geo?.location, b?.geo?.location);
  return p?.lat == q?.lat && p?.lng == q?.lng && p?.source == q?.source;
}

/// O grupo que a pessoa viu continua igual em [now]: os mesmos membros, com o mesmo endereço e o mesmo local.
bool sameGroup(BatchResponse seen, BatchResponse? now, List<int> lineNos) {
  final group = (now?.stopGroups ?? const <StopGroup>[])
      .where((g) => g.lineNos?.contains(lineNos.first) ?? false)
      .firstOrNull;
  final members = {...?group?.lineNos};
  return members.length == lineNos.length &&
      members.containsAll(lineNos) &&
      lineNos.every((no) {
        final (a, b) = (lineOf(seen, no), lineOf(now, no));
        return a != null && b != null && !lineChanged(a, b) && _samePoint(a, b) && a.geo?.status == b.geo?.status;
      });
}

/// O grupo só é decidido depois que o texto e o local de cada membro estão resolvidos: escolher o local pode bastar para
/// o servidor confirmar o grupo, e nenhum problema de texto passa junto com a decisão.
bool groupDecidable(BatchResponse? batch, List<int> lineNos) => lineNos.every((no) {
  final line = lineOf(batch, no);
  return line != null && isActive(line) && !needsTextReview(line) && !needsLocation(line);
});

/// Uma decisão enviada ao servidor, guardada até haver prova do resultado.
sealed class LineDecision {
  const LineDecision(this.lineNo);

  final int lineNo;

  /// O estado do servidor mostra esta decisão em vigor?
  bool appliedTo(LineResponse? line);
}

final class AcceptLine extends LineDecision {
  const AcceptLine(super.lineNo);

  @override
  bool appliedTo(LineResponse? line) => line?.resolution == LineResponseResolution.accepted;
}

final class ChooseCandidate extends LineDecision {
  const ChooseCandidate(super.lineNo, this.candidate);

  final CandidateView candidate;

  @override
  bool appliedTo(LineResponse? line) {
    final location = line?.geo?.location;
    return line?.geo?.status == GeoStatus.located &&
        location?.source == LocationSource.candidate &&
        location?.lat == candidate.lat &&
        location?.lng == candidate.lng;
  }
}

/// Ponto escolhido pela pessoa no mapa.
final class PlacePoint extends LineDecision {
  const PlacePoint(super.lineNo, this.point);

  final DeliveryPoint point;

  @override
  bool appliedTo(LineResponse? line) {
    final location = line?.geo?.location;
    return line != null &&
        line.lineNo == lineNo &&
        isActive(line) &&
        line.geo?.status == GeoStatus.manual &&
        location?.source == LocationSource.manual &&
        DeliveryPoint.tryFrom(location?.lat, location?.lng) == point;
  }
}

final class ConfirmMember extends LineDecision {
  const ConfirmMember(super.lineNo);

  @override
  bool appliedTo(LineResponse? line) => line != null && isActive(line) && line.groupConfirmed == true;
}

final class SeparateLine extends LineDecision {
  const SeparateLine(super.lineNo);

  @override
  bool appliedTo(LineResponse? line) => line != null && isActive(line) && line.standalone == true;
}

/// Busca por rua ou número: cada palavra digitada começa uma palavra do endereço, sem diferenciar acento ou caixa.
/// Sem rua reconhecida, procura no texto original.
bool matchesSearch(LineResponse line, String query) {
  final street = line.fields?.street ?? '';
  final words = searchWords(street.isEmpty ? line.raw : '$street ${line.fields?.number ?? ''}');
  return searchWords(query).every((q) => words.any((w) => w.startsWith(q)));
}
