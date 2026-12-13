package br.dev.deliveryintelligence.platform;

/** Recurso inexistente ou de outro usuário: as duas situações respondem 404, sem distinção. */
public class NotFoundException extends RuntimeException {

	public NotFoundException(String resource) {
		super(resource + " not found");
	}

}
