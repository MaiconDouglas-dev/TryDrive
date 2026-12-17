package br.dev.deliveryintelligence.identity.application;

import java.time.Instant;

/**
 * Porta de envio do e-mail de recuperação de senha. Nenhum provedor real está contratado: em desenvolvimento a
 * implementação grava a mensagem numa pasta local (DevOutboxPasswordResetMailer); em produção, sem provedor
 * configurado, não há bean e a recuperação responde 503 (nunca finge que enviou).
 */
public interface PasswordResetMailer {

	void send(PasswordResetMail mail);

	/**
	 * @param to e-mail do titular da conta (nunca registrado em log)
	 * @param token valor do token (segredo; nunca registrado em log)
	 * @param link link para o app abrir a tela de nova senha com o token
	 */
	record PasswordResetMail(String to, String token, String link, Instant expiresAt) {

		@Override
		public String toString() {
			return "PasswordResetMail[***]";
		}

	}

}
