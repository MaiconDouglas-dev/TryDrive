package br.dev.deliveryintelligence.addresses.domain;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.EnumSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.junit.jupiter.api.Test;

/**
 * US-403: mede o parser e a detecção de problemas contra 100 linhas sintéticas rotuladas
 * (tests/benchmarks/addresses/generate_synthetic.py). Grava o relatório em target/address-benchmark.md.
 *
 * <p>Os limites abaixo são pisos de regressão, não metas de qualidade: o dataset foi escrito pela mesma equipe que
 * escreveu o parser, então os números são otimistas. Validação real exige dados de campo (Fase 4).
 */
class AddressParserBenchmarkTest {

	record Expected(String line, String street, String number, String complement, String district, String city,
			String state, String cep, String parcel, Set<AddressIssue> issues) {
	}

	/** LOW_CONFIDENCE não é rotulado no dataset (é um aviso do próprio parser). */
	static final Set<AddressIssue> NOT_LABELED = EnumSet.of(AddressIssue.LOW_CONFIDENCE);

	@Test
	void parserAndIssueDetectionMeetRegressionFloors() throws IOException {
		List<Expected> dataset = load();
		List<BatchAnalysis.Line> lines = new ArrayList<>();
		for (int i = 0; i < dataset.size(); i++) {
			lines.add(new BatchAnalysis.Line(i + 1, AddressParser.parse(dataset.get(i).line()), false, false));
		}
		BatchAnalysis.Result result = BatchAnalysis.analyze(lines);

		Map<String, Function<Expected, String>> truth = new LinkedHashMap<>();
		Map<String, Function<ParsedAddress, String>> actual = new LinkedHashMap<>();
		field(truth, actual, "street", Expected::street, ParsedAddress::street, AddressText::streetKey);
		field(truth, actual, "number", Expected::number, ParsedAddress::number, AddressText::numberKey);
		field(truth, actual, "complement", Expected::complement, ParsedAddress::complement, AddressText::fold);
		field(truth, actual, "district", Expected::district, ParsedAddress::district, AddressText::fold);
		field(truth, actual, "city", Expected::city, ParsedAddress::city, AddressText::fold);
		field(truth, actual, "state", Expected::state, ParsedAddress::state, AddressText::fold);
		field(truth, actual, "cep", Expected::cep, ParsedAddress::postalCode, AddressText::fold);
		field(truth, actual, "parcel_id", Expected::parcel, ParsedAddress::parcelId, AddressText::fold);

		Map<String, Integer> correct = new LinkedHashMap<>();
		List<String> misses = new ArrayList<>();
		int exactLines = 0;
		Map<AddressIssue, int[]> confusion = new TreeMap<>(); // tp, fp, fn
		for (int i = 0; i < dataset.size(); i++) {
			Expected e = dataset.get(i);
			ParsedAddress p = lines.get(i).address();
			boolean lineOk = true;
			for (String name : truth.keySet()) {
				String want = truth.get(name).apply(e);
				String got = actual.get(name).apply(p);
				if (want.equals(got)) {
					correct.merge(name, 1, Integer::sum);
				}
				else {
					lineOk = false;
					misses.add("L%d %s: esperado `%s`, obtido `%s`".formatted(i + 1, name, want, got));
				}
			}
			Set<AddressIssue> got = EnumSet.noneOf(AddressIssue.class);
			got.addAll(result.issues().get(i + 1));
			got.removeAll(NOT_LABELED);
			for (AddressIssue issue : AddressIssue.values()) {
				if (NOT_LABELED.contains(issue)) {
					continue;
				}
				int[] c = confusion.computeIfAbsent(issue, k -> new int[3]);
				boolean want = e.issues().contains(issue);
				boolean have = got.contains(issue);
				if (want && have) {
					c[0]++;
				}
				else if (have) {
					c[1]++;
					lineOk = false;
					misses.add("L%d issue a mais: %s".formatted(i + 1, issue));
				}
				else if (want) {
					c[2]++;
					lineOk = false;
					misses.add("L%d issue faltando: %s".formatted(i + 1, issue));
				}
			}
			if (lineOk) {
				exactLines++;
			}
		}

		int tp = confusion.values().stream().mapToInt(c -> c[0]).sum();
		int fp = confusion.values().stream().mapToInt(c -> c[1]).sum();
		int fn = confusion.values().stream().mapToInt(c -> c[2]).sum();
		double precision = tp + fp == 0 ? 1 : (double) tp / (tp + fp);
		double recall = tp + fn == 0 ? 1 : (double) tp / (tp + fn);
		long lowConfidence = result.issues().values().stream().filter(s -> s.contains(AddressIssue.LOW_CONFIDENCE)).count();

		StringBuilder report = new StringBuilder("# Benchmark do parser de endereços (sintético, 100 linhas)\n\n");
		report.append("| Campo | Acerto |\n|---|---|\n");
		truth.keySet().forEach(n -> report.append("| %s | %d%% |\n".formatted(n, correct.getOrDefault(n, 0))));
		report.append("\n| Problema | VP | FP | FN |\n|---|---|---|---|\n");
		confusion.forEach((k, c) -> {
			if (c[0] + c[1] + c[2] > 0) {
				report.append("| %s | %d | %d | %d |\n".formatted(k, c[0], c[1], c[2]));
			}
		});
		report.append("\nDetecção de problemas: precisão %.3f, revocação %.3f.%n".formatted(precision, recall));
		report.append("Linhas 100%% corretas (campos e problemas): %d/100. Linhas com LOW_CONFIDENCE: %d.%n%n"
			.formatted(exactLines, lowConfidence));
		report.append("Grupos de parada: ").append(result.groups().size()).append("\n\n## Divergências\n\n");
		misses.forEach(m -> report.append("- ").append(m).append('\n'));
		Path out = Path.of("target", "address-benchmark.md");
		Files.createDirectories(out.getParent());
		Files.writeString(out, report.toString());
		System.out.println(report);

		// Pisos de regressão (ver javadoc).
		assertThat(correct.get("street")).isGreaterThanOrEqualTo(FLOOR_STREET);
		assertThat(correct.get("number")).isGreaterThanOrEqualTo(FLOOR_NUMBER);
		assertThat(correct.get("cep")).isGreaterThanOrEqualTo(FLOOR_CEP);
		assertThat(correct.get("parcel_id")).isGreaterThanOrEqualTo(FLOOR_PARCEL);
		assertThat(correct.get("state")).isGreaterThanOrEqualTo(FLOOR_STATE);
		assertThat(correct.getOrDefault("city", 0)).isGreaterThanOrEqualTo(FLOOR_CITY);
		assertThat(correct.getOrDefault("district", 0)).isGreaterThanOrEqualTo(FLOOR_DISTRICT);
		assertThat(precision).isGreaterThanOrEqualTo(FLOOR_ISSUE_PRECISION);
		assertThat(recall).isGreaterThanOrEqualTo(FLOOR_ISSUE_RECALL);
	}

	// Medição de 2026-12-12: rua/número/complemento/UF/CEP/id 100%, bairro e cidade 88% (as 12 linhas sem
	// separadores caem em LOW_CONFIDENCE por projeto), problemas com precisão e revocação 1,000.
	static final int FLOOR_STREET = 98;
	static final int FLOOR_NUMBER = 98;
	static final int FLOOR_CEP = 98;
	static final int FLOOR_PARCEL = 98;
	static final int FLOOR_STATE = 98;
	static final int FLOOR_CITY = 85;
	static final int FLOOR_DISTRICT = 85;
	static final double FLOOR_ISSUE_PRECISION = 0.97;
	static final double FLOOR_ISSUE_RECALL = 0.97;

	private static void field(Map<String, Function<Expected, String>> truth,
			Map<String, Function<ParsedAddress, String>> actual, String name, Function<Expected, String> want,
			Function<ParsedAddress, String> got, Function<String, String> normalize) {
		truth.put(name, e -> normalize.apply(blankToNull(want.apply(e))));
		actual.put(name, p -> normalize.apply(got.apply(p)));
	}

	private static String blankToNull(String s) {
		return s == null || s.isBlank() ? null : s;
	}

	static List<Expected> load() throws IOException {
		try (InputStream in = AddressParserBenchmarkTest.class.getResourceAsStream("/addresses/synthetic-100.tsv")) {
			String[] rows = new String(in.readAllBytes(), StandardCharsets.UTF_8).split("\n");
			return Arrays.stream(rows).skip(1).filter(r -> !r.isBlank()).map(r -> {
				String[] c = r.split("\t", -1);
				Set<AddressIssue> issues = c[9].isBlank() ? EnumSet.noneOf(AddressIssue.class)
						: Arrays.stream(c[9].split(",")).map(AddressIssue::valueOf)
							.collect(Collectors.toCollection(() -> EnumSet.noneOf(AddressIssue.class)));
				return new Expected(c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], issues);
			}).toList();
		}
	}

}
