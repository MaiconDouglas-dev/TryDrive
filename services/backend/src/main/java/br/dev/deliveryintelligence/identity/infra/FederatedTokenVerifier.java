package br.dev.deliveryintelligence.identity.infra;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

import br.dev.deliveryintelligence.identity.domain.ExternalIdentity.Provider;

import org.springframework.security.oauth2.core.DelegatingOAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2TokenValidator;
import org.springframework.security.oauth2.jose.jws.SignatureAlgorithm;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtClaimValidator;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.security.oauth2.jwt.JwtTimestampValidator;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.stereotype.Component;

/**
 * Valida o ID token do provedor no servidor: assinatura RS256 com as chaves públicas oficiais (JWKS), emissor,
 * audiência (client IDs configurados) e validade ({@code exp}/{@code nbf}, 60 s de tolerância). Nada do que o app
 * envia além do próprio token assinado é aceito como prova.
 */
@Component
public class FederatedTokenVerifier {

	static final String GOOGLE_JWKS = "https://www.googleapis.com/oauth2/v3/certs";

	static final Set<String> GOOGLE_ISSUERS = Set.of("https://accounts.google.com", "accounts.google.com");

	static final String APPLE_JWKS = "https://appleid.apple.com/auth/keys";

	static final Set<String> APPLE_ISSUERS = Set.of("https://appleid.apple.com");

	private final FederatedProperties properties;

	private final Map<Provider, JwtDecoder> decoders = new ConcurrentHashMap<>();

	public FederatedTokenVerifier(FederatedProperties properties) {
		this.properties = properties;
	}

	public boolean enabled(Provider provider) {
		return config(provider).enabled();
	}

	/** @throws JwtException token inválido (assinatura, emissor, audiência, validade ou formato) */
	public VerifiedIdToken verify(Provider provider, String idToken) {
		Jwt jwt = decoders.computeIfAbsent(provider, this::decoder).decode(idToken);
		return new VerifiedIdToken(jwt.getSubject(), jwt.getClaimAsString("email"), flag(jwt, "email_verified"),
				flag(jwt, "is_private_email"), Optional.ofNullable(jwt.getClaimAsString("nonce")), jwt.getExpiresAt());
	}

	private JwtDecoder decoder(Provider provider) {
		NimbusJwtDecoder decoder = baseDecoder(provider);
		List<String> audiences = config(provider).audiences();
		Set<String> issuers = provider == Provider.GOOGLE ? GOOGLE_ISSUERS : APPLE_ISSUERS;
		OAuth2TokenValidator<Jwt> validator = new DelegatingOAuth2TokenValidator<>(new JwtTimestampValidator(),
				new JwtClaimValidator<Object>("iss", iss -> iss != null && issuers.contains(iss.toString())),
				new JwtClaimValidator<List<String>>("aud", aud -> aud != null && aud.stream().anyMatch(audiences::contains)),
				new JwtClaimValidator<Object>("exp", exp -> exp != null),
				new JwtClaimValidator<String>("sub", sub -> sub != null && !sub.isBlank() && sub.length() <= 255));
		decoder.setJwtValidator(validator);
		return decoder;
	}

	/** Só as chaves públicas oficiais do provedor. Testes trocam por uma chave local numa subclasse de teste. */
	protected NimbusJwtDecoder baseDecoder(Provider provider) {
		String jwks = provider == Provider.GOOGLE ? GOOGLE_JWKS : APPLE_JWKS;
		return NimbusJwtDecoder.withJwkSetUri(jwks).jwsAlgorithm(SignatureAlgorithm.RS256).build();
	}

	private FederatedProperties.Provider config(Provider provider) {
		return provider == Provider.GOOGLE ? properties.google() : properties.apple();
	}

	/** Google manda booleano; Apple às vezes manda a string "true". */
	private static boolean flag(Jwt jwt, String claim) {
		Object value = jwt.getClaims().get(claim);
		return Boolean.TRUE.equals(value) || "true".equals(value);
	}

	public record VerifiedIdToken(String subject, String email, boolean emailVerified, boolean privateRelayEmail,
			Optional<String> nonce, Instant expiresAt) {

		@Override
		public String toString() {
			return "VerifiedIdToken[***]";
		}

	}

}
