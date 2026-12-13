package br.dev.deliveryintelligence.platform;

/**
 * O plano do usuário não permite a operação (403 {@code ENTITLEMENT_EXCEEDED}). Leva a chave e o limite para o app
 * explicar o bloqueio e oferecer o plano adequado — sem cobrança no MVP.
 */
public class EntitlementExceededException extends RuntimeException {

	private final String entitlement;

	private final Integer limit;

	public EntitlementExceededException(String entitlement, Integer limit) {
		super("Entitlement exceeded: " + entitlement);
		this.entitlement = entitlement;
		this.limit = limit;
	}

	public String entitlement() {
		return entitlement;
	}

	public Integer limit() {
		return limit;
	}

}
