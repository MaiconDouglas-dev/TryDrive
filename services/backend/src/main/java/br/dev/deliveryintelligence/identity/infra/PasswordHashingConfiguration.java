package br.dev.deliveryintelligence.identity.infra;

import java.util.Map;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.crypto.argon2.Argon2PasswordEncoder;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.DelegatingPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;

/**
 * Argon2id para novos hashes (ADR-0007). O prefixo {id} permite trocar parâmetros/algoritmo no futuro
 * e re-hashear no próximo login ({@link PasswordEncoder#upgradeEncoding}).
 */
@Configuration(proxyBeanMethods = false)
class PasswordHashingConfiguration {

	static final String CURRENT = "argon2@SpringSecurity_v5_8";

	@Bean
	PasswordEncoder passwordEncoder() {
		return new DelegatingPasswordEncoder(CURRENT, Map.of(
				CURRENT, Argon2PasswordEncoder.defaultsForSpringSecurity_v5_8(),
				"bcrypt", new BCryptPasswordEncoder()));
	}

}
