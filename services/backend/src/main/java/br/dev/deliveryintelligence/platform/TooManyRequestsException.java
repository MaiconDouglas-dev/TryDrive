package br.dev.deliveryintelligence.platform;

/** Limite de uso atingido (429) com {@code code} estável — ex.: otimizações ativas ou diárias do plano. */
public class TooManyRequestsException extends RuntimeException {

	private final String code;

	private final java.util.Map<String, Object> details;

	public TooManyRequestsException(String code, java.util.Map<String, Object> details) {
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

}
