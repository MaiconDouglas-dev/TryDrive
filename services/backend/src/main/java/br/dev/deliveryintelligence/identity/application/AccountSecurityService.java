package br.dev.deliveryintelligence.identity.application;

import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.identity.domain.AccountDeletion.AppleRevocation;
import br.dev.deliveryintelligence.identity.domain.AppUser;
import br.dev.deliveryintelligence.identity.domain.AuthSession;
import br.dev.deliveryintelligence.identity.domain.EmailAddress;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity.Provider;
import br.dev.deliveryintelligence.identity.domain.PasswordPolicy;
import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;
import br.dev.deliveryintelligence.identity.infra.AppUserRepository;
import br.dev.deliveryintelligence.identity.infra.AttemptLimiter;
import br.dev.deliveryintelligence.identity.infra.AuthSessionRepository;
import br.dev.deliveryintelligence.identity.infra.ExternalIdentityRepository;
import br.dev.deliveryintelligence.identity.infra.FederatedTokenVerifier.VerifiedIdToken;
import br.dev.deliveryintelligence.identity.infra.IdentityProperties;
import br.dev.deliveryintelligence.identity.infra.TokenHashing;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.CurrentSession;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;

/**
 * Segurança da conta (CTO REVIEW 010, M5–M7): autenticação recente, troca de senha, aparelhos conectados e métodos
 * de acesso. Toda leitura e escrita é filtrada pela conta da sessão (anti-BOLA).
 */
@Service
public class AccountSecurityService {

	private static final Logger log = LoggerFactory.getLogger(AccountSecurityService.class);

	private final AppUserRepository users;

	private final AuthSessionRepository sessionsRepo;

	private final SessionRegistry sessions;

	private final ExternalIdentityRepository identities;

	private final FederatedLoginService federated;

	private final PasswordEncoder passwordEncoder;

	private final AttemptLimiter failures;

	private final AppleCredentialRevoker apple;

	private final IdentityProperties properties;

	private final Clock clock;

	AccountSecurityService(AppUserRepository users, AuthSessionRepository sessionsRepo, SessionRegistry sessions,
			ExternalIdentityRepository identities, FederatedLoginService federated, PasswordEncoder passwordEncoder,
			@Qualifier("loginFailures") AttemptLimiter failures, AppleCredentialRevoker apple,
			IdentityProperties properties, Clock clock) {
		this.users = users;
		this.sessionsRepo = sessionsRepo;
		this.sessions = sessions;
		this.identities = identities;
		this.federated = federated;
		this.passwordEncoder = passwordEncoder;
		this.failures = failures;
		this.apple = apple;
		this.properties = properties;
		this.clock = clock;
	}

	// ---------- autenticação recente ----------

	/** Confirma a senha e marca a sessão como autenticada agora. Falhas contam no mesmo limite do login. */
	@Transactional
	public void reauthenticateWithPassword(CurrentSession current, String password) {
		AppUser user = activeUser(current.userId());
		checkPassword(user, password);
		session(current).reauthenticated(clock.instant());
	}

	/** Confirma posse com um ID token novo do provedor já vinculado a esta conta (conta sem senha). */
	@Transactional
	public void reauthenticateWithProvider(CurrentSession current, Provider provider, String idToken, String nonce) {
		VerifiedIdToken token = federated.verifyFresh(provider, idToken, nonce);
		boolean owns = identities.findByProviderAndSubject(provider, token.subject())
			.map(identity -> identity.getUserId().equals(current.userId()))
			.orElse(false);
		if (!owns) {
			throw new FederatedTokenInvalidException();
		}
		session(current).reauthenticated(clock.instant());
	}

	/** Exige prova de posse nesta sessão há no máximo {@code di.identity.recent-auth-window} (padrão 5 min). */
	@Transactional(readOnly = true)
	public void requireRecent(CurrentSession current) {
		Instant limit = clock.instant().minus(properties.recentAuthWindow());
		if (!session(current).reauthenticatedSince(limit)) {
			throw new ReauthenticationRequiredException();
		}
	}

	// ---------- senha ----------

	/**
	 * Troca a senha conferindo a atual (a própria senha é a prova recente). Encerra as outras sessões; esta continua.
	 * Conta sem senha (só login social) usa "Esqueci minha senha" para criar uma.
	 */
	@Transactional
	public void changePassword(CurrentSession current, String currentPassword, String newPassword) {
		AppUser user = activeUser(current.userId());
		if (!user.hasPassword()) {
			throw new ConflictException("PASSWORD_NOT_SET");
		}
		checkPassword(user, currentPassword);
		PasswordPolicy.validate(newPassword, EmailAddress.parse(user.getEmail()));
		if (passwordEncoder.matches(newPassword, user.getPasswordHash())) {
			throw new ConflictException("PASSWORD_UNCHANGED");
		}
		Instant now = clock.instant();
		user.replacePasswordHash(passwordEncoder.encode(newPassword), now);
		int revoked = sessions.revokeAll(user.getId(), current.sessionId(), RevokeReason.PASSWORD_CHANGED, now);
		session(current).reauthenticated(now);
		log.info("identity.password_changed userId={} otherSessionsRevoked={}", user.getId(), revoked);
	}

	// ---------- aparelhos ----------

	@Transactional(readOnly = true)
	public List<SessionView> sessions(CurrentSession current) {
		return sessionsRepo.findActiveByUser(current.userId())
			.stream()
			.map(s -> new SessionView(s.getId(), s.getDeviceLabel(), s.getPlatform(), s.getCreatedAt(),
					s.getLastSeenAt(), s.getId().equals(current.sessionId())))
			.toList();
	}

	/**
	 * Encerra uma sessão da própria conta. Sessão de outra conta ou inexistente: 404 (não revela que existe). Já
	 * encerrada: nada a fazer (idempotente).
	 */
	@Transactional
	public void revokeSession(CurrentSession current, UUID sessionId) {
		AuthSession target = sessionsRepo.findByIdAndUserId(sessionId, current.userId())
			.orElseThrow(() -> new NotFoundException("Session"));
		if (target.isActive()) {
			sessions.revoke(target.getId(), RevokeReason.REVOKED_BY_USER, clock.instant());
			log.info("identity.session_revoked userId={} self={}", current.userId(),
					target.getId().equals(current.sessionId()));
		}
	}

	@Transactional
	public int revokeOtherSessions(CurrentSession current) {
		int revoked = sessions.revokeAll(current.userId(), current.sessionId(), RevokeReason.REVOKED_BY_USER,
				clock.instant());
		log.info("identity.other_sessions_revoked userId={} revoked={}", current.userId(), revoked);
		return revoked;
	}

	// ---------- métodos de acesso ----------

	@Transactional(readOnly = true)
	public SignInMethods signInMethods(CurrentSession current) {
		AppUser user = activeUser(current.userId());
		List<LinkedIdentity> linked = identities.findByUserIdOrderByCreatedAt(user.getId())
			.stream()
			.map(i -> new LinkedIdentity(i.getProvider(), i.getCreatedAt(), i.getLastLoginAt(), i.isPrivateRelayEmail()))
			.toList();
		List<Provider> available = List.of(Provider.values())
			.stream()
			.filter(federated::enabled)
			.toList();
		return new SignInMethods(user.hasPassword(), linked, available);
	}

	/**
	 * Vincula um provedor à conta logada. Exige autenticação recente e um ID token novo do provedor: o vínculo nunca
	 * acontece por coincidência de e-mail, e uma identidade externa nunca fica em duas contas.
	 */
	@Transactional
	public void link(CurrentSession current, Provider provider, String idToken, String nonce) {
		requireRecent(current);
		AppUser user = activeUser(current.userId());
		VerifiedIdToken token = federated.verifyFresh(provider, idToken, nonce);
		var existing = identities.findByProviderAndSubject(provider, token.subject());
		if (existing.isPresent()) {
			if (existing.get().getUserId().equals(user.getId())) {
				return; // já vinculada a esta conta: idempotente
			}
			log.warn("identity.link_identity_in_use provider={} userId={}", provider, user.getId());
			throw new ConflictException("IDENTITY_IN_USE");
		}
		if (identities.findByUserIdAndProvider(user.getId(), provider).isPresent()) {
			throw new ConflictException("PROVIDER_ALREADY_LINKED");
		}
		Instant now = clock.instant();
		try {
			identities.saveAndFlush(ExternalIdentity.link(Uuid7.next(now), user.getId(), provider, token.subject(),
					token.privateRelayEmail(), now));
		}
		catch (DataIntegrityViolationException ex) { // vínculo concorrente da mesma identidade
			throw new ConflictException("IDENTITY_IN_USE");
		}
		log.info("identity.provider_linked provider={} userId={}", provider, user.getId());
	}

	/**
	 * Desvincula um provedor. Exige autenticação recente e não deixa a conta sem nenhum método de acesso. Apple:
	 * tenta revogar com um código novo (se houver credenciais); o resultado volta para a tela orientar o usuário.
	 */
	@Transactional
	public AppleRevocation unlink(CurrentSession current, Provider provider, String appleAuthorizationCode) {
		requireRecent(current);
		AppUser user = activeUser(current.userId());
		ExternalIdentity identity = identities.findByUserIdAndProvider(user.getId(), provider)
			.orElseThrow(() -> new NotFoundException("Identity"));
		long others = identities.findByUserIdOrderByCreatedAt(user.getId()).size() - 1L;
		if (!user.hasPassword() && others == 0) {
			throw new ConflictException("LAST_SIGN_IN_METHOD");
		}
		identities.delete(identity);
		AppleRevocation revocation = provider == Provider.APPLE ? apple.revoke(appleAuthorizationCode)
				: AppleRevocation.NOT_APPLICABLE;
		log.info("identity.provider_unlinked provider={} userId={} appleRevocation={}", provider, user.getId(),
				revocation);
		return revocation;
	}

	// ---------- apoio ----------

	private AppUser activeUser(UUID userId) {
		return users.findById(userId).filter(AppUser::isActive).orElseThrow(() -> new NotFoundException("Account"));
	}

	private AuthSession session(CurrentSession current) {
		return sessionsRepo.findByIdAndUserId(current.sessionId(), current.userId())
			.filter(AuthSession::isActive)
			.orElseThrow(ReauthenticationRequiredException::new);
	}

	private void checkPassword(AppUser user, String password) {
		String key = TokenHashing.sha256Hex("reauth:" + user.getId());
		failures.tryAcquire(key).ifPresent(remaining -> {
			throw new TooManyAttemptsException(remaining);
		});
		if (!user.hasPassword() || password == null || !passwordEncoder.matches(password, user.getPasswordHash())) {
			log.info("identity.reauth_failed userId={}", user.getId());
			throw new InvalidCredentialsException();
		}
		failures.reset(key);
	}

	public record SessionView(UUID id, String deviceLabel, AuthSession.Platform platform, Instant createdAt,
			Instant lastSeenAt, boolean current) {
	}

	public record LinkedIdentity(Provider provider, Instant linkedAt, Instant lastLoginAt, boolean privateRelayEmail) {
	}

	public record SignInMethods(boolean password, List<LinkedIdentity> linked, List<Provider> available) {
	}

}
