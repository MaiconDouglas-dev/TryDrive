package br.dev.deliveryintelligence.platform.security;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;

/**
 * Política HTTP: API stateless autenticada por access token JWT (ADR-0007), negar por padrão.
 * O {@code JwtDecoder} é fornecido pelo módulo identity. Rotas públicas são listadas explicitamente.
 */
@Configuration(proxyBeanMethods = false)
@EnableWebSecurity
class SecurityConfiguration {

	static final String[] PUBLIC_ENDPOINTS = {
			"/actuator/health", "/actuator/health/**", "/actuator/info",
			"/v3/api-docs", "/v3/api-docs/**", "/swagger-ui.html", "/swagger-ui/**",
			"/error"
	};

	static final String[] PUBLIC_AUTH_ENDPOINTS = {
			"/api/v1/auth/register", "/api/v1/auth/login", "/api/v1/auth/refresh", "/api/v1/auth/logout",
			"/api/v1/auth/password/forgot", "/api/v1/auth/password/reset", "/api/v1/auth/federated/nonce",
			"/api/v1/auth/federated/google", "/api/v1/auth/federated/apple"
	};

	@Bean
	SecurityFilterChain apiSecurityFilterChain(HttpSecurity http) throws Exception {
		http
			// API stateless com tokens Bearer (sem cookies de sessão): CSRF não se aplica.
			.csrf(csrf -> csrf.disable())
			.sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
			.httpBasic(basic -> basic.disable())
			.formLogin(form -> form.disable())
			.logout(logout -> logout.disable())
			.authorizeHttpRequests(auth -> auth
				.requestMatchers(PUBLIC_ENDPOINTS).permitAll()
				.requestMatchers(HttpMethod.POST, PUBLIC_AUTH_ENDPOINTS).permitAll()
				.anyRequest().authenticated())
			// 401 com "WWW-Authenticate: Bearer" (RFC 6750) quando o token falta ou é inválido.
			.oauth2ResourceServer(oauth2 -> oauth2.jwt(Customizer.withDefaults()));
		return http.build();
	}

}
