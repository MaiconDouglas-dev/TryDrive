package br.dev.deliveryintelligence.platform;

/** Conflito de estado (409) com um {@code code} estável, ex.: {@code VERSION_CONFLICT}. */
public class ConflictException extends RuntimeException {

	public static final String VERSION_CONFLICT = "VERSION_CONFLICT";

	private final String code;

	private final java.util.Map<String, Object> details;

	public ConflictException(String code) {
		this(code, java.util.Map.of());
	}

	/** {@code details} vão para a resposta (ex.: números de linha); nunca coloque dados pessoais aqui. */
	public ConflictException(String code, java.util.Map<String, Object> details) {
		super(code);
		this.code = code;
		this.details = java.util.Map.copyOf(details);
	}

	public String code() {
		return code;
	}

	public java.util.Map<String, Object> details() {
		return details;
	}

	/** Lock otimista explícito: o cliente enviou a versão que leu e ela não é mais a atual. */
	public static void requireVersion(Long expected, Long actual) {
		if (expected != null && !expected.equals(actual)) {
			throw new ConflictException(VERSION_CONFLICT);
		}
	}

}
