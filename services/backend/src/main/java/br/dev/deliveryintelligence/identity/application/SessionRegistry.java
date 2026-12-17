package br.dev.deliveryintelligence.identity.application;

import java.time.Instant;
import java.util.UUID;

import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.identity.domain.AuthSession;
import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;
import br.dev.deliveryintelligence.identity.infra.AuthSessionRepository;
import br.dev.deliveryintelligence.identity.infra.RefreshTokenRepository;

/**
 * Único ponto que abre e revoga sessões: a sessão ({@code auth_session}, que derruba os access tokens) e os refresh
 * tokens da família são sempre revogados juntos, na mesma transação.
 */
@Component
public class SessionRegistry {

	private final AuthSessionRepository sessions;

	private final RefreshTokenRepository refreshTokens;

	SessionRegistry(AuthSessionRepository sessions, RefreshTokenRepository refreshTokens) {
		this.sessions = sessions;
		this.refreshTokens = refreshTokens;
	}

	@Transactional(propagation = Propagation.MANDATORY)
	public void open(UUID sessionId, UUID userId, String deviceLabel, AuthSession.Platform platform, Instant now) {
		sessions.save(AuthSession.open(sessionId, userId, deviceLabel, platform, now));
	}

	/** Renovação: registra a última atividade. Sessão inexistente ou revogada não pode renovar. */
	@Transactional(propagation = Propagation.MANDATORY)
	public boolean seen(UUID sessionId, Instant now) {
		return sessions.findById(sessionId).filter(AuthSession::isActive).map(session -> {
			session.seen(now);
			return true;
		}).orElse(false);
	}

	@Transactional(propagation = Propagation.MANDATORY)
	public void revoke(UUID sessionId, RevokeReason reason, Instant now) {
		sessions.revoke(sessionId, reason, now);
		refreshTokens.revokeFamily(sessionId, reason, now);
	}

	/** Revoga todas as sessões do usuário; com {@code keep}, mantém essa (a sessão de quem pediu). */
	@Transactional(propagation = Propagation.MANDATORY)
	public int revokeAll(UUID userId, UUID keep, RevokeReason reason, Instant now) {
		int revoked = sessions.revokeAllOfUser(userId, keep, reason, now);
		if (keep == null) {
			refreshTokens.revokeAllOfUser(userId, reason, now);
		}
		else {
			refreshTokens.revokeAllOfUserExcept(userId, keep, reason, now);
		}
		return revoked;
	}

}
