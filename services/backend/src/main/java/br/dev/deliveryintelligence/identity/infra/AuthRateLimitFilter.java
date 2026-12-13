package br.dev.deliveryintelligence.identity.infra;

import java.io.IOException;
import java.time.Duration;
import java.util.Optional;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Limita requisições aos endpoints públicos de autenticação por IP de origem.
 * Atrás de proxy reverso, configurar {@code server.forward-headers-strategy} para obter o IP real.
 */
class AuthRateLimitFilter extends OncePerRequestFilter {

	static final String AUTH_PATH = "/api/v1/auth";

	private final AttemptLimiter limiter;

	AuthRateLimitFilter(AttemptLimiter limiter) {
		this.limiter = limiter;
	}

	@Override
	protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
			throws ServletException, IOException {
		String key = TokenHashing.sha256Hex("ip:" + request.getRemoteAddr());
		Optional<Duration> blocked = limiter.tryAcquire(key); // consulta e registra atomicamente
		if (blocked.isPresent()) {
			response.setStatus(HttpStatus.TOO_MANY_REQUESTS.value());
			response.setHeader(HttpHeaders.RETRY_AFTER, String.valueOf(RetryAfter.seconds(blocked.get())));
			response.setContentType(MediaType.APPLICATION_PROBLEM_JSON_VALUE);
			response.getWriter().write("{\"type\":\"about:blank\",\"title\":\"Too Many Requests\",\"status\":429,"
					+ "\"code\":\"RATE_LIMITED\"}");
			return;
		}
		chain.doFilter(request, response);
	}

}
