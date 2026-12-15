package br.dev.deliveryintelligence.platform;

/**
 * Dependência interna fora do ar (503) com {@code code} estável — ex.: motor de rotas indisponível. O cliente pode
 * tentar de novo depois; a resposta traz {@code Retry-After}.
 */
public class ServiceUnavailableException extends RuntimeException {

	private final String code;

	public ServiceUnavailableException(String code) {
		super(code);
		this.code = code;
	}

	public String code() {
		return code;
	}

}
