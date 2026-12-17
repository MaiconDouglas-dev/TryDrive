package br.dev.deliveryintelligence.identity.application;

import br.dev.deliveryintelligence.identity.domain.AccountDeletion.AppleRevocation;

/**
 * Porta para revogar o vínculo "Entrar com Apple" (TN3194). A Apple só revoga com um refresh token ou access token
 * dela; o identity token não serve. Para não guardar credenciais da Apple, a estratégia escolhida é pedir um
 * {@code authorizationCode} novo ao usuário no momento da exclusão/desvínculo e trocá-lo (POST /auth/token) e
 * revogá-lo (POST /auth/revoke) na hora. Isso exige o client secret (JWT assinado com a chave .p8 da conta Apple
 * Developer), que ainda não existe: sem ele a implementação devolve {@link AppleRevocation#NOT_CONFIGURED} e a
 * exclusão segue mesmo assim (a Apple exige que a exclusão aconteça mesmo sem os tokens).
 */
public interface AppleCredentialRevoker {

	/** @param authorizationCode código de uso único obtido agora pelo app (pode ser nulo: não houve como obter) */
	AppleRevocation revoke(String authorizationCode);

}
