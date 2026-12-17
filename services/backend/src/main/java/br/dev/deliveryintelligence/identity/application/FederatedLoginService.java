package br.dev.deliveryintelligence.identity.application;

import java.time.Instant;
import java.util.UUID;

import br.dev.deliveryintelligence.identity.domain.AppUser;
import br.dev.deliveryintelligence.identity.domain.AuthSession;
import br.dev.deliveryintelligence.identity.domain.EmailAddress;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity.Provider;
import br.dev.deliveryintelligence.identity.infra.AppUserRepository;
import br.dev.deliveryintelligence.identity.infra.ExternalIdentityRepository;
import br.dev.deliveryintelligence.identity.infra.FederatedProperties;
import br.dev.deliveryintelligence.identity.infra.FederatedReplayGuard;
import br.dev.deliveryintelligence.identity.infra.FederatedTokenVerifier;
import br.dev.deliveryintelligence.identity.infra.FederatedTokenVerifier.VerifiedIdToken;
import br.dev.deliveryintelligence.identity.infra.TokenHashing;
import br.dev.deliveryintelligence.platform.Uuid7;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Login com Google e Apple (CTO REVIEW 009, M7; ADR-0013). O ID token é validado no servidor e usado uma única vez;
 * a conta é achada pelo {@code sub} do provedor. Conta existente com o mesmo e-mail **não** é vinculada
 * automaticamente: o vínculo exige prova de posse da conta (entrar com senha e vincular — ciclo 3.1.4).
 */
@Service
public class FederatedLoginService {

	private static final Logger log = LoggerFactory.getLogger(FederatedLoginService.class);

	private final FederatedTokenVerifier verifier;

	private final FederatedReplayGuard guard;

	private final ExternalIdentityRepository identities;

	private final AppUserRepository users;

	private final AuthService auth;

	private final FederatedProperties properties;

	private final java.time.Clock clock;

	FederatedLoginService(FederatedTokenVerifier verifier, FederatedReplayGuard guard,
			ExternalIdentityRepository identities, AppUserRepository users, AuthService auth,
			FederatedProperties properties, java.time.Clock clock) {
		this.verifier = verifier;
		this.guard = guard;
		this.identities = identities;
		this.users = users;
		this.auth = auth;
		this.properties = properties;
		this.clock = clock;
	}

	/** Nonce de uso único para o app embutir no pedido ao provedor (Apple recebe o SHA-256 dele). */
	@Transactional
	public IssuedNonce issueNonce() {
		Instant now = clock.instant();
		String nonce = TokenHashing.newOpaqueToken();
		Instant expiresAt = now.plus(properties.nonceTtl());
		guard.issueNonce(TokenHashing.sha256Hex(nonce), now, expiresAt);
		return new IssuedNonce(nonce, expiresAt);
	}

	@Transactional
	public TokenPair login(Provider provider, String idToken, String rawNonce, String deviceLabel,
			AuthSession.Platform platform) {
		VerifiedIdToken token = verifyFresh(provider, idToken, rawNonce);
		Instant now = clock.instant();
		UUID userId = identities.findByProviderAndSubject(provider, token.subject())
			.map(identity -> {
				identity.loggedIn(now);
				return identity.getUserId();
			})
			.orElseGet(() -> register(provider, token, now));
		AppUser user = users.findById(userId).filter(AppUser::isActive).orElseThrow(InvalidCredentialsException::new);
		log.info("identity.federated_login_succeeded provider={} userId={}", provider, user.getId());
		return auth.startSession(user.getId(), deviceLabel, platform);
	}

	/**
	 * Valida um ID token novo do provedor: assinatura, emissor, audiência, validade, nonce e uso único. Usado no login,
	 * na autenticação recente e no vínculo de um provedor a uma conta já existente.
	 */
	@Transactional
	public VerifiedIdToken verifyFresh(Provider provider, String idToken, String rawNonce) {
		if (!verifier.enabled(provider)) {
			throw new FederatedProviderUnavailableException();
		}
		VerifiedIdToken token;
		try {
			token = verifier.verify(provider, idToken);
		}
		catch (JwtException ex) {
			log.info("identity.federated_token_rejected provider={} reason={}", provider, ex.getClass().getSimpleName());
			throw new FederatedTokenInvalidException();
		}
		Instant now = clock.instant();
		checkNonce(provider, token, rawNonce, now);
		if (!guard.markTokenUsed(TokenHashing.sha256Hex(idToken), provider.name(), now, token.expiresAt())) {
			log.warn("identity.federated_token_replay provider={}", provider);
			throw new FederatedTokenInvalidException();
		}
		return token;
	}

	public boolean enabled(Provider provider) {
		return verifier.enabled(provider);
	}

	/**
	 * Apple: o app manda ao provedor o SHA-256 do nonce; o token traz esse hash e o app manda o nonce original para o
	 * servidor, que confere e consome. Google: o plugin oficial só aceita um nonce por execução do app
	 * ({@code initialize} uma vez), então o nonce é opcional; a proteção contra replay vem do uso único do token.
	 */
	private void checkNonce(Provider provider, VerifiedIdToken token, String rawNonce, Instant now) {
		boolean required = provider == Provider.APPLE;
		if (rawNonce == null || rawNonce.isBlank()) {
			if (required || token.nonce().isPresent()) {
				throw new FederatedTokenInvalidException();
			}
			return;
		}
		String expected = provider == Provider.APPLE ? TokenHashing.sha256Hex(rawNonce) : rawNonce;
		if (!token.nonce().map(expected::equals).orElse(false)
				|| !guard.consumeNonce(TokenHashing.sha256Hex(rawNonce), now)) {
			throw new FederatedTokenInvalidException();
		}
	}

	private UUID register(Provider provider, VerifiedIdToken token, Instant now) {
		if (token.email() == null || !token.emailVerified()) {
			throw new FederatedEmailRequiredException();
		}
		EmailAddress email;
		try {
			email = EmailAddress.parse(token.email());
		}
		catch (RuntimeException ex) {
			throw new FederatedEmailRequiredException();
		}
		if (users.existsByEmail(email.value())) {
			// Sem vínculo automático por e-mail (risco de tomada de conta): o titular entra com senha e vincula.
			log.info("identity.federated_account_exists provider={}", provider);
			throw new FederatedAccountExistsException();
		}
		AppUser user = AppUser.registerFederated(Uuid7.next(now), email, now);
		try {
			users.saveAndFlush(user);
			identities.saveAndFlush(ExternalIdentity.link(Uuid7.next(now), user.getId(), provider, token.subject(),
					token.privateRelayEmail(), now));
		}
		catch (DataIntegrityViolationException ex) { // primeiro login simultâneo da mesma conta
			throw new FederatedLoginConflictException();
		}
		log.info("identity.federated_user_registered provider={} userId={}", provider, user.getId());
		return user.getId();
	}

	@Transactional
	public int purgeExpired() {
		return guard.purgeBefore(clock.instant().minus(java.time.Duration.ofDays(1)));
	}

	public record IssuedNonce(String nonce, Instant expiresAt) {

		@Override
		public String toString() {
			return "IssuedNonce[***]";
		}

	}

}
