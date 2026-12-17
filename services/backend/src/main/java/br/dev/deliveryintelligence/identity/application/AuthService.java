package br.dev.deliveryintelligence.identity.application;

import java.time.Clock;
import java.time.Instant;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.identity.domain.AppUser;
import br.dev.deliveryintelligence.identity.domain.AuthSession;
import br.dev.deliveryintelligence.identity.domain.EmailAddress;
import br.dev.deliveryintelligence.identity.domain.PasswordPolicy;
import br.dev.deliveryintelligence.identity.domain.RefreshToken;
import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;
import br.dev.deliveryintelligence.identity.infra.AccessTokenIssuer;
import br.dev.deliveryintelligence.identity.infra.AppUserRepository;
import br.dev.deliveryintelligence.identity.infra.AttemptLimiter;
import br.dev.deliveryintelligence.identity.infra.IdentityProperties;
import br.dev.deliveryintelligence.identity.infra.RefreshTokenRepository;
import br.dev.deliveryintelligence.identity.infra.TokenHashing;
import br.dev.deliveryintelligence.platform.Uuid7;

/**
 * Casos de uso de identidade (US-201, 202, 203, 205). Logs nunca contêm e-mail, senha ou tokens.
 */
@Service
public class AuthService {

	private static final Logger log = LoggerFactory.getLogger(AuthService.class);

	private final AppUserRepository users;

	private final RefreshTokenRepository refreshTokens;

	private final PasswordEncoder passwordEncoder;

	private final AccessTokenIssuer accessTokens;

	private final AttemptLimiter loginFailures;

	private final IdentityProperties properties;

	private final SessionRegistry sessions;

	private final Clock clock;

	/** Hash descartável usado quando o e-mail não existe, para igualar o tempo de resposta do login. */
	private final String dummyHash;

	AuthService(AppUserRepository users, RefreshTokenRepository refreshTokens, PasswordEncoder passwordEncoder,
			AccessTokenIssuer accessTokens, @Qualifier("loginFailures") AttemptLimiter loginFailures,
			IdentityProperties properties, SessionRegistry sessions, Clock clock) {
		this.users = users;
		this.refreshTokens = refreshTokens;
		this.passwordEncoder = passwordEncoder;
		this.accessTokens = accessTokens;
		this.loginFailures = loginFailures;
		this.properties = properties;
		this.sessions = sessions;
		this.clock = clock;
		this.dummyHash = passwordEncoder.encode(TokenHashing.newOpaqueToken());
	}

	@Transactional
	public UUID register(String rawEmail, String rawPassword) {
		EmailAddress email = EmailAddress.parse(rawEmail);
		PasswordPolicy.validate(rawPassword, email);
		if (users.existsByEmail(email.value())) {
			throw new EmailUnavailableException();
		}
		Instant now = clock.instant();
		AppUser user = AppUser.register(Uuid7.next(now), email, passwordEncoder.encode(rawPassword), now);
		try {
			users.saveAndFlush(user);
		}
		catch (DataIntegrityViolationException ex) { // cadastro concorrente com o mesmo e-mail
			throw new EmailUnavailableException();
		}
		log.info("identity.user_registered userId={}", user.getId());
		return user.getId();
	}

	@Transactional
	public TokenPair login(String rawEmail, String rawPassword, String deviceLabel, AuthSession.Platform platform) {
		EmailAddress email;
		try {
			email = EmailAddress.parse(rawEmail);
		}
		catch (RuntimeException ex) {
			throw new InvalidCredentialsException();
		}
		String limiterKey = TokenHashing.sha256Hex("login:" + email.value());
		// Reserva a tentativa ANTES de conferir a senha (atômico): tentativas simultâneas não furam o limite.
		// Sucesso zera o contador; só falhas acumulam.
		loginFailures.tryAcquire(limiterKey).ifPresent(remaining -> {
			throw new TooManyAttemptsException(remaining);
		});

		AppUser user = users.findByEmail(email.value()).orElse(null);
		// Conta só com login social (sem senha) passa pelo mesmo caminho de tempo da conta inexistente.
		boolean hasPassword = user != null && user.hasPassword();
		String hash = hasPassword ? user.getPasswordHash() : dummyHash;
		boolean passwordMatches = rawPassword != null && passwordEncoder.matches(rawPassword, hash);
		if (!hasPassword || !passwordMatches || !user.isActive()) {
			log.info("identity.login_failed");
			throw new InvalidCredentialsException();
		}
		loginFailures.reset(limiterKey);

		Instant now = clock.instant();
		if (passwordEncoder.upgradeEncoding(user.getPasswordHash())) {
			user.replacePasswordHash(passwordEncoder.encode(rawPassword), now);
		}
		log.info("identity.login_succeeded userId={}", user.getId());
		return openSession(user.getId(), deviceLabel, platform, now);
	}

	@Transactional
	public RefreshOutcome refresh(String rawRefreshToken) {
		if (!TokenHashing.looksLikeOpaqueToken(rawRefreshToken)) {
			return new RefreshOutcome.Rejected();
		}
		RefreshToken current = refreshTokens.findByTokenHashForUpdate(TokenHashing.sha256Hex(rawRefreshToken))
			.orElse(null);
		if (current == null) {
			return new RefreshOutcome.Rejected();
		}
		Instant now = clock.instant();
		if (current.getRevokedAt() != null) {
			if (current.wasRotated()) {
				sessions.revoke(current.getFamilyId(), RevokeReason.REUSE_DETECTED, now);
				log.warn("identity.refresh_token_reuse_detected userId={} familyId={}", current.getUserId(),
						current.getFamilyId());
			}
			return new RefreshOutcome.Rejected();
		}
		if (!current.isUsable(now)) {
			return new RefreshOutcome.Rejected();
		}
		boolean active = users.findById(current.getUserId()).map(AppUser::isActive).orElse(false);
		if (!active) {
			sessions.revoke(current.getFamilyId(), RevokeReason.USER_INACTIVE, now);
			return new RefreshOutcome.Rejected();
		}
		if (!sessions.seen(current.getFamilyId(), now)) { // sessão revogada por outro caminho (ex.: outro aparelho)
			refreshTokens.revokeFamily(current.getFamilyId(), RevokeReason.REVOKED_BY_USER, now);
			return new RefreshOutcome.Rejected();
		}
		return new RefreshOutcome.Renewed(
				issueTokens(current.getUserId(), current.getFamilyId(), current.getDeviceLabel(), now, current));
	}

	/** Idempotente: token desconhecido ou já revogado não gera erro (não revela estado). */
	@Transactional
	public void logout(String rawRefreshToken) {
		if (!TokenHashing.looksLikeOpaqueToken(rawRefreshToken)) {
			return;
		}
		refreshTokens.findByTokenHashForUpdate(TokenHashing.sha256Hex(rawRefreshToken))
			.ifPresent(token -> sessions.revoke(token.getFamilyId(), RevokeReason.LOGOUT, clock.instant()));
	}

	/** Revoga todas as sessões do usuário; os access tokens já emitidos deixam de valer na hora. */
	@Transactional
	public void logoutAll(UUID userId) {
		int revoked = sessions.revokeAll(userId, null, RevokeReason.LOGOUT_ALL, clock.instant());
		log.info("identity.logout_all userId={} revoked={}", userId, revoked);
	}

	/** Abre uma sessão nova (família de refresh nova) para um usuário já autenticado por outro meio (login social). */
	@Transactional
	public TokenPair startSession(UUID userId, String deviceLabel, AuthSession.Platform platform) {
		return openSession(userId, deviceLabel, platform, clock.instant());
	}

	private TokenPair openSession(UUID userId, String deviceLabel, AuthSession.Platform platform, Instant now) {
		UUID sessionId = Uuid7.next(now);
		String label = sanitize(deviceLabel);
		sessions.open(sessionId, userId, label, platform, now);
		return issueTokens(userId, sessionId, label, now, null);
	}

	private TokenPair issueTokens(UUID userId, UUID familyId, String deviceLabel, Instant now,
			RefreshToken predecessor) {
		String refreshValue = TokenHashing.newOpaqueToken();
		Instant refreshExpiresAt = now.plus(properties.refreshTokenTtl());
		RefreshToken next = RefreshToken.issue(Uuid7.next(now), userId, familyId,
				TokenHashing.sha256Hex(refreshValue), deviceLabel, now, refreshExpiresAt);
		refreshTokens.save(next);
		if (predecessor != null) {
			predecessor.rotateTo(next.getId(), now);
		}
		AccessTokenIssuer.IssuedAccessToken access = accessTokens.issue(userId, familyId, now);
		return new TokenPair(access.value(), access.expiresAt(), refreshValue, refreshExpiresAt);
	}

	private static String sanitize(String deviceLabel) {
		if (deviceLabel == null || deviceLabel.isBlank()) {
			return null;
		}
		String cleaned = deviceLabel.strip().replaceAll("\\p{Cntrl}", "");
		return cleaned.length() > 100 ? cleaned.substring(0, 100) : cleaned;
	}

}
