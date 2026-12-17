package br.dev.deliveryintelligence.identity.infra;

import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.identity.application.AppleCredentialRevoker;
import br.dev.deliveryintelligence.identity.domain.AccountDeletion.AppleRevocation;

/** Sem credenciais de servidor da Apple (Team ID, Key ID, chave .p8): nada a revogar daqui. Não finge sucesso. */
@Component
class NotConfiguredAppleCredentialRevoker implements AppleCredentialRevoker {

	@Override
	public AppleRevocation revoke(String authorizationCode) {
		return AppleRevocation.NOT_CONFIGURED;
	}

}
