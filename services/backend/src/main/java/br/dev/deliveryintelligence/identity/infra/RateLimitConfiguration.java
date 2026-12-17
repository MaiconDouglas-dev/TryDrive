package br.dev.deliveryintelligence.identity.infra;

import java.time.Clock;

import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration(proxyBeanMethods = false)
class RateLimitConfiguration {

	@Bean
	@Qualifier("loginFailures")
	AttemptLimiter loginFailureLimiter(IdentityProperties properties, Clock clock) {
		var rl = properties.rateLimit();
		return new AttemptLimiter(rl.loginFailuresPerAccount(), rl.loginFailureWindow(), rl.maxTrackedKeys(), clock);
	}

	@Bean
	@Qualifier("passwordResetRequests")
	AttemptLimiter passwordResetRequestLimiter(IdentityProperties properties, Clock clock) {
		var reset = properties.passwordReset();
		return new AttemptLimiter(reset.requestsPerAccount(), reset.requestWindow(),
				properties.rateLimit().maxTrackedKeys(), clock);
	}

	@Bean
	FilterRegistrationBean<AuthRateLimitFilter> authRateLimitFilter(IdentityProperties properties, Clock clock) {
		var rl = properties.rateLimit();
		var filter = new AuthRateLimitFilter(new AttemptLimiter(rl.requestsPerIp(), rl.ipWindow(), rl.maxTrackedKeys(), clock));
		var registration = new FilterRegistrationBean<>(filter);
		registration.addUrlPatterns(AuthRateLimitFilter.AUTH_PATH + "/*");
		return registration;
	}

}
