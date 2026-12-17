package br.dev.deliveryintelligence.identity.infra;

import java.time.Instant;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

/**
 * Uso único no banco (vale com mais de uma instância): nonces emitidos pelo servidor e ID tokens já trocados por
 * sessão. Só hashes SHA-256 são guardados.
 */
@Component
public class FederatedReplayGuard {

	private final JdbcClient jdbc;

	FederatedReplayGuard(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	public void issueNonce(String nonceHash, Instant now, Instant expiresAt) {
		jdbc.sql("insert into federated_nonce (nonce_hash, created_at, expires_at) values (?, ?, ?)")
			.params(nonceHash, java.sql.Timestamp.from(now), java.sql.Timestamp.from(expiresAt))
			.update();
	}

	/** Consome o nonce de forma atômica: só um pedido consegue, e só se ainda estiver na validade. */
	public boolean consumeNonce(String nonceHash, Instant now) {
		return jdbc.sql("update federated_nonce set used_at = ? where nonce_hash = ? and used_at is null "
				+ "and expires_at > ?")
			.params(java.sql.Timestamp.from(now), nonceHash, java.sql.Timestamp.from(now))
			.update() == 1;
	}

	/** Registra o uso do ID token; devolve falso se ele já foi usado (replay). */
	public boolean markTokenUsed(String tokenHash, String provider, Instant now, Instant expiresAt) {
		return jdbc.sql("insert into federated_token_use (token_hash, provider, used_at, expires_at) "
				+ "values (?, ?, ?, ?) on conflict (token_hash) do nothing")
			.params(tokenHash, provider, java.sql.Timestamp.from(now), java.sql.Timestamp.from(expiresAt))
			.update() == 1;
	}

	public int purgeBefore(Instant before) {
		java.sql.Timestamp limit = java.sql.Timestamp.from(before);
		return jdbc.sql("delete from federated_nonce where expires_at < ?").params(limit).update()
				+ jdbc.sql("delete from federated_token_use where expires_at < ?").params(limit).update();
	}

}
