package br.dev.deliveryintelligence.platform.web;

import java.util.UUID;

import org.springframework.core.MethodParameter;
import org.springframework.security.authentication.AuthenticationCredentialsNotFoundException;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.support.WebDataBinderFactory;
import org.springframework.web.context.request.NativeWebRequest;
import org.springframework.web.method.support.HandlerMethodArgumentResolver;
import org.springframework.web.method.support.ModelAndViewContainer;

import br.dev.deliveryintelligence.platform.CurrentSession;
import br.dev.deliveryintelligence.platform.CurrentUser;

class CurrentUserArgumentResolver implements HandlerMethodArgumentResolver {

	@Override
	public boolean supportsParameter(MethodParameter parameter) {
		return CurrentUser.class.equals(parameter.getParameterType())
				|| CurrentSession.class.equals(parameter.getParameterType());
	}

	@Override
	public Object resolveArgument(MethodParameter parameter, ModelAndViewContainer mavContainer,
			NativeWebRequest webRequest, WebDataBinderFactory binderFactory) {
		Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
		if (authentication == null || !(authentication.getPrincipal() instanceof Jwt jwt)) {
			throw new AuthenticationCredentialsNotFoundException("Bearer token required");
		}
		UUID userId = UUID.fromString(jwt.getSubject());
		if (CurrentSession.class.equals(parameter.getParameterType())) {
			// "sid" sempre presente: o decoder recusa token sem sessão ativa (SessionStatusValidator).
			return new CurrentSession(userId, UUID.fromString(jwt.getClaimAsString("sid")));
		}
		return new CurrentUser(userId);
	}

}
