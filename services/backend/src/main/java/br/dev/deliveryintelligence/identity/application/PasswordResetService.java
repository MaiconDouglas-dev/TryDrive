package br.dev.deliveryintelligence.identity.application;

import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.time.Instant;

import br.dev.deliveryintelligence.identity.domain.AppUser;
import br.dev.deliveryintelligence.identity.domain.EmailAddress;
import br.dev.deliveryintelligence.identity.domain.PasswordPolicy;
import br.dev.deliveryintelligence.identity.domain.PasswordResetToken;
import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;
import br.dev.deliveryintelligence.identity.infra.AppUserRepository;
import br.dev.deliveryintelligence.identity.infra.AttemptLimiter;
import br.dev.deliveryintelligence.identity.infra.IdentityProperties;
import br.dev.deliveryintelligence.identity.infra.PasswordResetTokenRepository;
import br.dev.deliveryintelligence.identity.infra.RefreshTokenRepository;
import br.dev.deliveryintelligence.identity.infra.TokenHashing;
import br.dev.deliveryintelligence.platform.Uuid7;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Recuperação de senha (CTO REVIEW 009, M6). A resposta ao pedido é a mesma para conta existente, inexistente,
 * inativa ou acima do limite: só o titular do e-mail fica sabendo, ao receber o link. Logs nunca têm e-mail ou token.
 */
@Service
public class PasswordResetService {

	private static final Logger log = LoggerFactory.getLogger(PasswordResetService.class);

	private final AppUserRepository users;

	private final PasswordResetTokenRepository resetTokens;

	private final RefreshTokenRepository refreshTokens;

	private final PasswordEncoder passwordEncoder;

	private final ObjectProvider<PasswordResetMailer> mailer;

	private final AttemptLimiter requests;

	private final AttemptLimiter loginFailures;

	private final IdentityProperties.PasswordReset properties;

	private final java.time.Clock clock;

	PasswordResetService(AppUserRepository users, PasswordResetTokenRepository resetTokens,
			RefreshTokenRepository refreshTokens, PasswordEncoder passwordEncoder,
			ObjectProvider<PasswordResetMailer> mailer, @Qualifier("passwordResetRequests") AttemptLimiter requests,
			@Qualifier("loginFailures") AttemptLimiter loginFailures, IdentityProperties properties,
			java.time.Clock clock) {
		this.users = users;
		this.resetTokens = resetTokens;
		this.refreshTokens = refreshTokens;
		this.passwordEncoder = passwordEncoder;
		this.mailer = mailer;
		this.requests = requests;
		this.loginFailures = loginFailures;
		this.properties = properties.passwordReset();
		this.clock = clock;
	}

	/** Sem provedor de e-mail configurado, a recuperação fica indisponível (o app mostra isso, não finge envio). */
	public boolean available() {
		return mailer.getIfAvailable() != null;
	}

	@Transactional
	public void requestReset(String rawEmail) {
		PasswordResetMailer sender = mailer.getIfAvailable();
		if (sender == null) {
			throw new PasswordResetUnavailableException();
		}
		EmailAddress email;
		try {
			email = EmailAddress.parse(rawEmail);
		}
		catch (RuntimeException ex) {
			return; // mesma resposta: não revela nada
		}
		if (requests.tryAcquire(TokenHashing.sha256Hex("reset:" + email.value())).isPresent()) {
			log.info("identity.password_reset_throttled");
			return;
		}
		AppUser user = users.findByEmail(email.value()).filter(AppUser::isActive).orElse(null);
		if (user == null) {
			log.info("identity.password_reset_requested_unknown");
			return;
		}
		Instant now = clock.instant();
		resetTokens.invalidateOpen(user.getId(), now);
		String raw = TokenHashing.newOpaqueToken();
		Instant expiresAt = now.plus(properties.tokenTtl());
		resetTokens.save(PasswordResetToken.issue(Uuid7.next(now), user.getId(), TokenHashing.sha256Hex(raw), now,
				expiresAt));
		String link = properties.linkBase() + "?token=" + URLEncoder.encode(raw, StandardCharsets.UTF_8);
		try {
			sender.send(new PasswordResetMailer.PasswordResetMail(user.getEmail(), raw, link, expiresAt));
			log.info("identity.password_reset_mail_sent userId={}", user.getId());
		}
		catch (RuntimeException ex) {
			// A resposta continua igual (não revela que a conta existe); o titular pode pedir de novo.
			log.warn("identity.password_reset_mail_failed userId={} error={}", user.getId(),
					ex.getClass().getSimpleName());
		}
	}

	/**
	 * Troca a senha com um token válido, uma única vez. Senha fraca não consome o token. Ao concluir, invalida os
	 * outros links abertos e revoga todas as sessões (refresh tokens); access tokens já emitidos expiram sozinhos
	 * em até {@code di.identity.access-token-ttl}.
	 */
	@Transactional
	public void resetPassword(String rawToken, String newPassword) {
		if (!TokenHashing.looksLikeOpaqueToken(rawToken)) {
			throw new ResetTokenInvalidException();
		}
		PasswordResetToken token = resetTokens.findByTokenHashForUpdate(TokenHashing.sha256Hex(rawToken))
			.orElseThrow(ResetTokenInvalidException::new);
		Instant now = clock.instant();
		if (token.isUsed()) {
			throw new ResetTokenInvalidException();
		}
		if (token.isExpired(now)) {
			throw new ResetTokenExpiredException();
		}
		AppUser user = users.findById(token.getUserId())
			.filter(AppUser::isActive)
			.orElseThrow(ResetTokenInvalidException::new);
		EmailAddress email = EmailAddress.parse(user.getEmail());
		PasswordPolicy.validate(newPassword, email);
		user.replacePasswordHash(passwordEncoder.encode(newPassword), now);
		token.markUsed(now);
		resetTokens.invalidateOpen(user.getId(), now);
		int revoked = refreshTokens.revokeAllOfUser(user.getId(), RevokeReason.PASSWORD_RESET, now);
		loginFailures.reset(TokenHashing.sha256Hex("login:" + email.value()));
		log.info("identity.password_reset_completed userId={} sessionsRevoked={}", user.getId(), revoked);
	}

	@Transactional
	public int purgeExpired() {
		return resetTokens.deleteExpiredBefore(clock.instant().minus(properties.retention()));
	}

}
