package br.dev.deliveryintelligence.identity.infra;

import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.oauth2.core.OAuth2Error;
import org.springframework.security.oauth2.core.OAuth2ErrorCodes;
import org.springframework.security.oauth2.core.OAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2TokenValidatorResult;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Component;

/**
 * CTO REVIEW 010, 1.2: além de assinatura e validade, o access token só vale se a sessão dele ({@code sid}) continua
 * ativa e a conta continua ativa. Uma consulta por chave primária por requisição autenticada (sem cache: revogar
 * tem efeito imediato). Token sem {@code sid} (emitido antes desta versão) é recusado; o app renova e segue.
 */
@Component
class SessionStatusValidator implements OAuth2TokenValidator<Jwt> {

	private static final OAuth2TokenValidatorResult REVOKED = OAuth2TokenValidatorResult
		.failure(new OAuth2Error(OAuth2ErrorCodes.INVALID_TOKEN, "Session is no longer active", null));

	private final JdbcClient jdbc;

	SessionStatusValidator(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	@Override
	public OAuth2TokenValidatorResult validate(Jwt token) {
		UUID sessionId = uuid(token.getClaimAsString(AccessTokenIssuer.SESSION_CLAIM));
		UUID userId = uuid(token.getSubject());
		if (sessionId == null || userId == null) {
			return REVOKED;
		}
		boolean active = jdbc.sql("""
				select exists (select 1 from auth_session s join app_user u on u.id = s.user_id
				where s.id = ? and s.user_id = ? and s.revoked_at is null and u.status = 'ACTIVE')""")
			.params(sessionId, userId)
			.query(Boolean.class)
			.single();
		return active ? OAuth2TokenValidatorResult.success() : REVOKED;
	}

	private static UUID uuid(String value) {
		if (value == null) {
			return null;
		}
		try {
			return UUID.fromString(value);
		}
		catch (IllegalArgumentException ex) {
			return null;
		}
	}

}
