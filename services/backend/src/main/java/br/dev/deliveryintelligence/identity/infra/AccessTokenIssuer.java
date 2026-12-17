package br.dev.deliveryintelligence.identity.infra;

import java.time.Instant;
import java.util.UUID;

import com.nimbusds.jose.jwk.RSAKey;

import org.springframework.security.oauth2.jose.jws.SignatureAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.stereotype.Component;

/**
 * Emite access tokens JWT curtos. O {@code sub} é o id do usuário e {@code sid} o da sessão; nenhum dado pessoal vai
 * no token.
 */
@Component
public class AccessTokenIssuer {

	private final JwtEncoder encoder;

	private final IdentityProperties properties;

	private final String keyId;

	AccessTokenIssuer(JwtEncoder encoder, IdentityProperties properties, RSAKey jwtSigningKey) {
		this.encoder = encoder;
		this.properties = properties;
		this.keyId = jwtSigningKey.getKeyID();
	}

	/** Nome da claim com o id da sessão ({@code auth_session.id}). */
	public static final String SESSION_CLAIM = "sid";

	public IssuedAccessToken issue(UUID userId, UUID sessionId, Instant now) {
		Instant expiresAt = now.plus(properties.accessTokenTtl());
		JwtClaimsSet claims = JwtClaimsSet.builder()
			.issuer(properties.issuer())
			.subject(userId.toString())
			.issuedAt(now)
			.expiresAt(expiresAt)
			.id(UUID.randomUUID().toString())
			.claim(SESSION_CLAIM, sessionId.toString())
			.build();
		JwsHeader header = JwsHeader.with(SignatureAlgorithm.RS256).keyId(keyId).build();
		String value = encoder.encode(JwtEncoderParameters.from(header, claims)).getTokenValue();
		return new IssuedAccessToken(value, expiresAt);
	}

	public record IssuedAccessToken(String value, Instant expiresAt) {
	}

}
