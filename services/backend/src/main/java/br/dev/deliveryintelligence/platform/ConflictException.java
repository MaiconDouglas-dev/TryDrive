package br.dev.deliveryintelligence.platform;

/** Conflito de estado (409) com um {@code code} estável, ex.: {@code VERSION_CONFLICT}. */
public class ConflictException extends RuntimeException {

	public static final String VERSION_CONFLICT = "VERSION_CONFLICT";

	private final String code;

	public ConflictException(String code) {
		super(code);
		this.code = code;
	}

	public String code() {
		return code;
	}

	/** Lock otimista explícito: o cliente enviou a versão que leu e ela não é mais a atual. */
	public static void requireVersion(Long expected, Long actual) {
		if (expected != null && !expected.equals(actual)) {
			throw new ConflictException(VERSION_CONFLICT);
		}
	}

}
