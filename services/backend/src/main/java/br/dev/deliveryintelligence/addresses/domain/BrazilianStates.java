package br.dev.deliveryintelligence.addresses.domain;

import java.util.List;
import java.util.Optional;
import java.util.Set;

/**
 * UFs e faixas de CEP por UF (Correios, consultadas em 2026-12-12 via ruacep.com.br; ver
 * docs/research/ADDRESS_PARSING.md). Faixas são estáveis, mas os Correios podem ajustá-las.
 */
public final class BrazilianStates {

	public static final Set<String> UFS = Set.of("AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT",
			"MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO");

	private record Range(String uf, int from, int to) {
	}

	/** Prefixo de 5 dígitos. Ordem importa: RR está dentro da faixa de AM e precisa vir antes. */
	private static final List<Range> RANGES = List.of(new Range("SP", 1000, 19999), new Range("RJ", 20000, 28999),
			new Range("ES", 29000, 29999), new Range("MG", 30000, 39999), new Range("BA", 40000, 48999),
			new Range("SE", 49000, 49999), new Range("PE", 50000, 56999), new Range("AL", 57000, 57999),
			new Range("PB", 58000, 58999), new Range("RN", 59000, 59999), new Range("CE", 60000, 63999),
			new Range("PI", 64000, 64999), new Range("MA", 65000, 65999), new Range("PA", 66000, 68899),
			new Range("AP", 68900, 68999), new Range("RR", 69300, 69399), new Range("AM", 69000, 69899),
			new Range("AC", 69900, 69999), new Range("DF", 70000, 72799), new Range("DF", 73000, 73699),
			new Range("GO", 72800, 72999), new Range("GO", 73700, 76799), new Range("RO", 76800, 76999),
			new Range("TO", 77000, 77999), new Range("MT", 78000, 78899), new Range("MS", 79000, 79999),
			new Range("PR", 80000, 87999), new Range("SC", 88000, 89999), new Range("RS", 90000, 99999));

	private BrazilianStates() {
	}

	public static boolean isUf(String value) {
		return value != null && UFS.contains(value.toUpperCase(java.util.Locale.ROOT));
	}

	/** UF dona do CEP (8 dígitos), ou vazio se o CEP está fora de todas as faixas. */
	public static Optional<String> stateOfPostalCode(String postalCode) {
		if (postalCode == null || !postalCode.matches("\\d{8}")) {
			return Optional.empty();
		}
		int prefix = Integer.parseInt(postalCode.substring(0, 5));
		return RANGES.stream().filter(r -> prefix >= r.from() && prefix <= r.to()).map(Range::uf).findFirst();
	}

}
