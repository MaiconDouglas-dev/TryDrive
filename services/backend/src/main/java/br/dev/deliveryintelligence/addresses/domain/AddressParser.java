package br.dev.deliveryintelligence.addresses.domain;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Parser determinístico de uma linha de endereço brasileiro em texto livre (RF-04.4).
 *
 * <p>Ordem: id da encomenda → CEP → segmentos rotulados ("Bairro: ...") → UF e cidade no fim → rua, número,
 * complemento e bairro no começo. Quando não há separador confiável entre bairro e cidade, o trecho vai para
 * {@code unparsed} em vez de ser adivinhado: dado errado é pior que dado ausente.
 */
public final class AddressParser {

	public static final int MAX_LINE_LENGTH = 300;

	private static final Pattern PARCEL_LABELED = Pattern.compile(
			"(?iu)\\b(?:pedido|encomenda|pacote|rastreio|rastreamento|c[oó]digo|c[oó]d\\.?)\\s*(?:n[º°o]\\.?)?\\s*[:#]?\\s*"
					+ "([A-Za-z0-9][A-Za-z0-9-]{3,29})");

	private static final Pattern PARCEL_HASH = Pattern.compile("^#\\s*([A-Za-z0-9][A-Za-z0-9-]{3,29})(?=[\\s,;|]|$)");

	/** Rastreio dos Correios, número longo ou prefixo de marketplace no começo da linha. */
	private static final Pattern PARCEL_LEADING = Pattern
		.compile("^([A-Z]{2}\\d{9}[A-Z]{2}|\\d{10,14}|[A-Z]{2,4}\\d{6,12})(?=[\\s,;|-])");

	private static final Pattern CEP_LABELED = Pattern.compile("(?i)\\bCEP\\b\\s*[:.]?\\s*(\\d[\\d.\\-]*\\d|\\d)?");

	private static final Pattern VALID_CEP_FORMAT = Pattern.compile("\\d{8}|\\d{5}-\\d{3}|\\d{2}\\.\\d{3}-\\d{3}");

	private static final Pattern CEP_FORMATTED =Pattern.compile("(?<![\\d.\\-])(\\d{2}\\.?\\d{3}-\\d{3})(?![\\d\\-])");

	private static final Pattern CEP_BARE = Pattern.compile("(?<![\\d.\\-])(\\d{8})(?![\\d\\-])");

	private static final Pattern LABELED_SEGMENT = Pattern.compile(
			"(?iu)^(endere[cç]o|logradouro|complemento|compl\\.?|bairro|cidade|munic[ií]pio|uf|estado|n[uú]mero)\\s*:\\s*(.*)$");

	private static final Pattern TRAILING_UF = Pattern.compile("(^|[\\s,;/\\-–]+)([A-Za-z]{2})$");

	private static final Pattern SEGMENT_SPLIT = Pattern.compile("\\s*,\\s*|\\s+[-–]\\s+");

	private static final Pattern NUMBER_TOKEN = Pattern.compile("(?i)(?:n[º°o]\\.?)?(\\d{1,6}[A-Za-z]?)");

	private static final Pattern NUMBER_LABEL = Pattern.compile("(?i)n[º°o]\\.?|n\\.");

	private static final Pattern NO_NUMBER = Pattern.compile("(?i)s/?n|s\\.n\\.?");

	private static final Pattern NUMBER_AT_START = Pattern
		.compile("(?i)^(?:n[º°o]\\.?\\s*)?(\\d{1,6}[A-Za-z]?|s/?n)(?:\\s+(.*))?$");

	private static final String KW_ID = "(?:apto?\\.?|apartamento|ap\\.?|bloco|bl\\.?|casa|cs\\.?|sala|sl\\.?|loja|lj\\.?"
			+ "|andar|conj(?:unto)?\\.?|cj\\.?|lote|lt\\.?|quadra|qd\\.?|torre|box|km)\\s*(?:\\d+[A-Za-z]?|[A-Za-z](?![\\p{L}\\d]))";

	private static final String KW_ALONE = "(?:fundos|frente|t[eé]rreo)(?![\\p{L}])";

	private static final Pattern COMPLEMENT = Pattern.compile(
			"(?iu)^((?:" + KW_ID + "|" + KW_ALONE + ")(?:\\s+(?:" + KW_ID + "|" + KW_ALONE + "))*)(?:\\s+(.*))?$");

	private AddressParser() {
	}

	public static ParsedAddress parse(String rawLine) {
		if (rawLine == null || rawLine.isBlank()) {
			return ParsedAddress.empty();
		}
		Builder b = new Builder();
		String s = rawLine.replaceAll("\\p{Cntrl}", " ").replaceAll("\\s+", " ").strip();

		s = extractParcel(s, b);
		s = extractPostalCode(s, b);

		// Segmentos rotulados ("Bairro: X | Cidade: Y"); o resto volta a ser texto livre.
		List<String> free = new ArrayList<>();
		for (String segment : s.split("\\s*[|;]\\s*")) {
			Matcher m = LABELED_SEGMENT.matcher(segment.strip());
			if (!m.matches()) {
				if (!segment.isBlank()) {
					free.add(segment.strip());
				}
				continue;
			}
			String label = AddressText.fold(m.group(1));
			String value = clean(m.group(2));
			switch (label) {
				case "ENDERECO", "LOGRADOURO" -> free.add(0, value);
				case "COMPLEMENTO", "COMPL" -> b.complement = value;
				case "BAIRRO" -> b.district = value;
				case "CIDADE", "MUNICIPIO" -> labeledCity(value, b);
				case "UF", "ESTADO" -> b.state = BrazilianStates.isUf(value) ? value.toUpperCase(Locale.ROOT) : b.state;
				case "NUMERO" -> b.number = value;
				default -> free.add(segment);
			}
		}
		String rest = clean(String.join(", ", free));

		if (b.city == null) {
			rest = extractCityAndState(rest, b);
		}
		parseHead(rest, b);
		return b.build();
	}

	private static String extractParcel(String s, Builder b) {
		Matcher labeled = PARCEL_LABELED.matcher(s);
		while (labeled.find()) {
			if (labeled.group(1).matches(".*\\d.*")) {
				b.parcelId = labeled.group(1);
				return clean(s.substring(0, labeled.start()) + " " + s.substring(labeled.end()));
			}
		}
		Matcher hash = PARCEL_HASH.matcher(s);
		if (hash.find()) {
			b.parcelId = hash.group(1);
			return clean(s.substring(hash.end()));
		}
		Matcher leading = PARCEL_LEADING.matcher(s);
		if (leading.find()) {
			b.parcelId = leading.group(1);
			return clean(s.substring(leading.end()));
		}
		return s;
	}

	private static String extractPostalCode(String s, Builder b) {
		Matcher labeled = CEP_LABELED.matcher(s);
		if (labeled.find()) {
			String value = labeled.group(1) == null ? "" : labeled.group(1);
			// Só formatos reconhecidos: "1301-0000" tem 8 dígitos, mas o hífen fora do lugar indica erro de digitação.
			if (VALID_CEP_FORMAT.matcher(value).matches()) {
				b.postalCode = value.replaceAll("\\D", "");
			}
			else {
				b.invalidPostalCode = true;
			}
			return clean(s.substring(0, labeled.start()) + " " + s.substring(labeled.end()));
		}
		for (Pattern pattern : List.of(CEP_FORMATTED, CEP_BARE)) {
			Matcher m = pattern.matcher(s);
			int start = -1;
			int end = -1;
			String value = null;
			while (m.find()) { // o último CEP da linha
				start = m.start();
				end = m.end();
				value = m.group(1);
			}
			if (value != null) {
				b.postalCode = value.replaceAll("\\D", "");
				return clean(s.substring(0, start) + " " + s.substring(end));
			}
		}
		return s;
	}

	private static void labeledCity(String value, Builder b) {
		Matcher m = TRAILING_UF.matcher(value);
		if (m.find() && BrazilianStates.isUf(m.group(2)) && !m.group(1).isEmpty()) {
			b.state = m.group(2).toUpperCase(Locale.ROOT);
			value = clean(value.substring(0, m.start()));
		}
		b.city = value.isEmpty() ? null : value;
	}

	/**
	 * UF no fim ("... Campinas - SP", "campinas/sp", "Rio de Janeiro RJ") e a cidade no segmento anterior. Sem "/"
	 * ou "-" antes, a UF só é aceita em maiúsculas, para não confundir com palavras.
	 */
	private static String extractCityAndState(String rest, Builder b) {
		Matcher m = TRAILING_UF.matcher(rest);
		if (!m.find() || !BrazilianStates.isUf(m.group(2))) {
			return rest;
		}
		String separator = m.group(1);
		boolean explicit = separator.contains("/") || separator.contains("-") || separator.contains("–")
				|| separator.contains(",");
		boolean uppercase = m.group(2).equals(m.group(2).toUpperCase(Locale.ROOT));
		if (m.start() == 0 || !(explicit || uppercase)) {
			return rest;
		}
		if (b.state == null) {
			b.state = m.group(2).toUpperCase(Locale.ROOT);
		}
		String before = clean(rest.substring(0, m.start()));

		int cut = lastSeparator(before);
		String candidate = clean(before.substring(cut));
		if (looksLikeCity(candidate)) {
			b.city = candidate;
			return clean(before.substring(0, cut));
		}
		return before;
	}

	private static int lastSeparator(String text) {
		int comma = text.lastIndexOf(',');
		Matcher dash = Pattern.compile("\\s[-–]\\s").matcher(text);
		int dashEnd = -1;
		while (dash.find()) {
			dashEnd = dash.end();
		}
		return Math.max(comma + 1, Math.max(dashEnd, 0));
	}

	private static boolean looksLikeCity(String candidate) {
		if (candidate.isEmpty() || candidate.matches(".*\\d.*")) {
			return false;
		}
		String[] words = candidate.split(" ");
		return words.length <= 6 && AddressText.streetType(words[0]).isEmpty();
	}

	/** Rua, número, complemento e bairro a partir do que sobrou. */
	private static void parseHead(String rest, Builder b) {
		if (rest.isEmpty()) {
			return;
		}
		List<String> segments = new ArrayList<>(List.of(SEGMENT_SPLIT.split(rest)));
		segments.removeIf(String::isBlank);
		if (segments.isEmpty()) {
			return;
		}
		String[] tokens = segments.remove(0).split(" ");
		boolean typed = AddressText.streetType(tokens[0]).isPresent();
		b.streetTypeRecognized = typed;

		// Número dentro do primeiro segmento: "Rua X 123 apto 4 ..."
		List<String> pieces = new ArrayList<>();
		boolean sameSegmentTail = false;
		int numberAt = b.number == null ? findNumber(tokens, typed) : -1;
		if (numberAt > 0) {
			b.street = String.join(" ", List.of(tokens).subList(0, numberAt));
			String numberToken = tokens[numberAt];
			int tailFrom = numberAt + 1;
			if (NUMBER_LABEL.matcher(numberToken).matches()) {
				numberToken = tokens[numberAt + 1];
				tailFrom++;
			}
			b.number = normalizeNumber(numberToken);
			String tail = String.join(" ", List.of(tokens).subList(Math.min(tailFrom, tokens.length), tokens.length));
			if (!tail.isBlank()) {
				pieces.add(tail);
				sameSegmentTail = true;
			}
		}
		else {
			b.street = String.join(" ", tokens);
			if (b.number == null && !segments.isEmpty()) {
				Matcher n = NUMBER_AT_START.matcher(segments.get(0));
				if (n.matches()) {
					segments.remove(0);
					b.number = normalizeNumber(n.group(1));
					if (n.group(2) != null && !n.group(2).isBlank()) {
						pieces.add(n.group(2));
					}
				}
			}
		}
		// Sem separador entre bairro e cidade, o resto do primeiro segmento é ambíguo.
		boolean ambiguousTail = sameSegmentTail && b.city == null && b.state != null;
		boolean first = true;
		List<String> unparsed = new ArrayList<>();
		for (String piece : concat(pieces, segments)) {
			boolean fromTail = first && sameSegmentTail;
			first = false;
			String remaining = piece.strip();
			Matcher c = COMPLEMENT.matcher(remaining);
			if (c.matches()) {
				b.complement = b.complement == null ? clean(c.group(1)) : b.complement + " " + clean(c.group(1));
				remaining = c.group(2) == null ? "" : c.group(2).strip();
			}
			if (remaining.isEmpty()) {
				continue;
			}
			if (fromTail && ambiguousTail) {
				unparsed.add(remaining);
			}
			else if (b.district == null && !remaining.matches(".*\\d.*")) {
				b.district = remaining;
			}
			else {
				unparsed.add(remaining);
			}
		}
		b.unparsed = unparsed.isEmpty() ? null : String.join(", ", unparsed);
	}

	/**
	 * Primeiro token numérico que não faz parte do nome da rua. Faz parte do nome: logo após o tipo ("Rua 10") ou
	 * seguido de "de" ("Rua 7 de Abril").
	 */
	private static int findNumber(String[] tokens, boolean typed) {
		for (int i = 1; i < tokens.length; i++) {
			String token = tokens[i].replaceAll("[,.]$", "");
			if (NO_NUMBER.matcher(token).matches()) {
				return i;
			}
			if (NUMBER_LABEL.matcher(token).matches() && i + 1 < tokens.length
					&& NUMBER_TOKEN.matcher(tokens[i + 1]).matches()) {
				return i;
			}
			if (NUMBER_TOKEN.matcher(token).matches()) {
				boolean partOfName = (typed && i == 1)
						|| (i + 1 < tokens.length && AddressText.fold(tokens[i + 1]).equals("DE"));
				if (!partOfName) {
					return i;
				}
			}
		}
		return -1;
	}

	private static String normalizeNumber(String token) {
		String t = token.replaceAll("[,.]$", "");
		if (NO_NUMBER.matcher(t).matches()) {
			return "S/N";
		}
		Matcher m = NUMBER_TOKEN.matcher(t);
		return m.matches() ? m.group(1).toUpperCase(Locale.ROOT) : t;
	}

	private static List<String> concat(List<String> a, List<String> b) {
		List<String> all = new ArrayList<>(a);
		all.addAll(b);
		return all;
	}

	/** Apara espaços e separadores soltos nas pontas. */
	private static String clean(String value) {
		return value.replaceAll("\\s+", " ").replaceAll("^[\\s,;|\\-–/:]+|[\\s,;|\\-–/:]+$", "").strip();
	}

	private static final class Builder {

		String street;

		String number;

		String complement;

		String district;

		String city;

		String state;

		String postalCode;

		String parcelId;

		String unparsed;

		boolean streetTypeRecognized;

		boolean invalidPostalCode;

		ParsedAddress build() {
			return new ParsedAddress(blankToNull(street), blankToNull(number), blankToNull(complement),
					blankToNull(district), blankToNull(city), state, postalCode, parcelId, blankToNull(unparsed),
					streetTypeRecognized, invalidPostalCode);
		}

		private static String blankToNull(String value) {
			return value == null || value.isBlank() ? null : value.strip();
		}

	}

}
