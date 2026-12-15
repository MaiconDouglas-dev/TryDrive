package br.dev.deliveryintelligence.addresses.domain;

import java.text.Normalizer;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;

/**
 * Normalização de texto de endereço para comparação e chaves (nunca para exibição). Exposta ao módulo de
 * geocodificação como interface nomeada {@code text}: os dois lados precisam gerar exatamente a mesma chave.
 */
@org.springframework.modulith.NamedInterface(name = "text", propagate = false)
public final class AddressText {

	/** Tipos de logradouro aceitos no início da rua, já dobrados (sem acento, maiúsculos, sem ponto). */
	static final Map<String, String> STREET_TYPES = Map.ofEntries(Map.entry("R", "RUA"), Map.entry("RUA", "RUA"),
			Map.entry("AV", "AVENIDA"), Map.entry("AVENIDA", "AVENIDA"), Map.entry("AL", "ALAMEDA"),
			Map.entry("ALAMEDA", "ALAMEDA"), Map.entry("TV", "TRAVESSA"), Map.entry("TRAV", "TRAVESSA"),
			Map.entry("TRAVESSA", "TRAVESSA"), Map.entry("EST", "ESTRADA"), Map.entry("ESTR", "ESTRADA"),
			Map.entry("ESTRADA", "ESTRADA"), Map.entry("ROD", "RODOVIA"), Map.entry("RODOVIA", "RODOVIA"),
			Map.entry("PC", "PRACA"), Map.entry("PCA", "PRACA"), Map.entry("PRACA", "PRACA"),
			Map.entry("LGO", "LARGO"), Map.entry("LARGO", "LARGO"), Map.entry("VIELA", "VIELA"),
			Map.entry("BECO", "BECO"), Map.entry("VIA", "VIA"), Map.entry("SERVIDAO", "SERVIDAO"),
			Map.entry("VILA", "VILA"), Map.entry("CONDOMINIO", "CONDOMINIO"));

	/** Abreviações comuns dentro do nome. */
	private static final Map<String, String> WORDS = Map.of("DR", "DOUTOR", "PROF", "PROFESSOR", "STA", "SANTA",
			"STO", "SANTO", "SR", "SENHOR", "SRA", "SENHORA", "GAL", "GENERAL", "CEL", "CORONEL", "PE", "PADRE");

	private AddressText() {
	}

	/** Sem acentos, maiúsculo, só letras/dígitos/espaço, espaços colapsados. */
	public static String fold(String value) {
		if (value == null) {
			return "";
		}
		String noAccents = Normalizer.normalize(value, Normalizer.Form.NFD).replaceAll("\\p{M}", "");
		return noAccents.toUpperCase(Locale.ROOT).replaceAll("[^A-Z0-9]+", " ").trim();
	}

	/** Tipo de logradouro reconhecido no primeiro token, por extenso. */
	static Optional<String> streetType(String firstToken) {
		return Optional.ofNullable(STREET_TYPES.get(fold(firstToken)));
	}

	/** "R. Dr. José Bonifácio" e "Rua Doutor Jose Bonifacio" geram a mesma chave. */
	public static String streetKey(String street) {
		String[] tokens = fold(street).split(" ");
		StringBuilder key = new StringBuilder();
		for (int i = 0; i < tokens.length; i++) {
			String token = tokens[i];
			if (token.isEmpty()) {
				continue;
			}
			String expanded = i == 0 ? STREET_TYPES.getOrDefault(token, token) : WORDS.getOrDefault(token, token);
			key.append(key.isEmpty() ? "" : " ").append(expanded);
		}
		return key.toString();
	}

	/** "S/N", "s/n", "SN" → "SN"; "12 A" → "12A". */
	public static String numberKey(String number) {
		return fold(number).replace(" ", "");
	}

	public static boolean isNoNumber(String number) {
		return "SN".equals(numberKey(number));
	}

}
