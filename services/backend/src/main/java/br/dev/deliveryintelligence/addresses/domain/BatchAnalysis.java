package br.dev.deliveryintelligence.addresses.domain;

import java.util.ArrayList;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Análise do lote inteiro: duplicidades entre linhas e agrupamento em paradas (RF-04.6). Linhas ignoradas não
 * participam. Nenhuma linha é descartada: duplicidade vira problema para revisão.
 */
public final class BatchAnalysis {

	/** Entrada: número da linha, campos e se o usuário mandou ignorar. */
	/** {@code standalone}: o usuário pediu parada própria (agrupamento textual é só indicação preliminar). */
	public record Line(int lineNo, ParsedAddress address, boolean ignored, boolean tooLong, boolean standalone) {

		public Line(int lineNo, ParsedAddress address, boolean ignored, boolean tooLong) {
			this(lineNo, address, ignored, tooLong, false);
		}
	}

	/** Parada prevista: linhas (encomendas) que vão para o mesmo ponto. */
	public record StopGroup(int groupNo, List<Integer> lineNos) {
	}

	public record Result(Map<Integer, Set<AddressIssue>> issues, Map<Integer, Integer> groupOfLine,
			List<StopGroup> groups) {
	}

	private BatchAnalysis() {
	}

	public static Result analyze(List<Line> lines) {
		Map<Integer, Set<AddressIssue>> issues = new HashMap<>();
		Map<String, List<Integer>> byParcel = new HashMap<>();
		Map<String, List<Integer>> byFullAddress = new HashMap<>();
		Map<String, List<Integer>> byStop = new LinkedHashMap<>();

		for (Line line : lines) {
			Set<AddressIssue> lineIssues = line.tooLong() ? EnumSet.of(AddressIssue.LINE_TOO_LONG)
					: AddressCheck.lineIssues(line.address());
			issues.put(line.lineNo(), lineIssues);
			if (line.ignored() || line.tooLong()) {
				continue;
			}
			ParsedAddress a = line.address();
			if (a.parcelId() != null) {
				byParcel.computeIfAbsent(a.parcelId().toUpperCase(java.util.Locale.ROOT), k -> new ArrayList<>())
					.add(line.lineNo());
			}
			String stopKey = line.standalone() ? null : AddressCheck.stopKey(a);
			if (line.standalone()) {
				byStop.put("standalone#" + line.lineNo(), new ArrayList<>(List.of(line.lineNo())));
			}
			if (stopKey != null) {
				byStop.computeIfAbsent(stopKey, k -> new ArrayList<>()).add(line.lineNo());
				if (a.parcelId() == null) {
					byFullAddress.computeIfAbsent(stopKey + "|" + AddressText.fold(a.complement()), k -> new ArrayList<>())
						.add(line.lineNo());
				}
			}
		}
		byParcel.values().stream().filter(l -> l.size() > 1).flatMap(List::stream)
			.forEach(n -> issues.get(n).add(AddressIssue.DUPLICATE_PARCEL));
		byFullAddress.values().stream().filter(l -> l.size() > 1).flatMap(List::stream)
			.forEach(n -> issues.get(n).add(AddressIssue.POSSIBLE_DUPLICATE));

		List<StopGroup> groups = new ArrayList<>();
		Map<Integer, Integer> groupOfLine = new HashMap<>();
		for (List<Integer> lineNos : byStop.values()) {
			int groupNo = groups.size() + 1;
			groups.add(new StopGroup(groupNo, List.copyOf(lineNos)));
			lineNos.forEach(n -> groupOfLine.put(n, groupNo));
		}
		return new Result(issues, groupOfLine, groups);
	}

}
