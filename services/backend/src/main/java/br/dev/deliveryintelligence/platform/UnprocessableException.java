package br.dev.deliveryintelligence.platform;

/**
 * Pedido bem formado mas que o domínio recusa pelo conteúdo (422), com {@code code} estável — ex.: pino fora da
 * cobertura ou sem acesso viário. {@code details} vão para a resposta: nunca coloque dados pessoais.
 */
public class UnprocessableException extends RuntimeException {

	private final String code;

	private final java.util.Map<String, Object> details;

	public UnprocessableException(String code) {
		this(code, java.util.Map.of());
	}

	public UnprocessableException(String code, java.util.Map<String, Object> details) {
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
