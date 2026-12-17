package br.dev.deliveryintelligence.identity.api;

import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import br.dev.deliveryintelligence.identity.application.EmailUnavailableException;
import br.dev.deliveryintelligence.identity.application.FederatedAccountExistsException;
import br.dev.deliveryintelligence.identity.application.FederatedEmailRequiredException;
import br.dev.deliveryintelligence.identity.application.FederatedLoginConflictException;
import br.dev.deliveryintelligence.identity.application.FederatedProviderUnavailableException;
import br.dev.deliveryintelligence.identity.application.FederatedTokenInvalidException;
import br.dev.deliveryintelligence.identity.application.InvalidCredentialsException;
import br.dev.deliveryintelligence.identity.application.PasswordResetUnavailableException;
import br.dev.deliveryintelligence.identity.application.ReauthenticationRequiredException;
import br.dev.deliveryintelligence.identity.application.ResetTokenExpiredException;
import br.dev.deliveryintelligence.identity.application.ResetTokenInvalidException;
import br.dev.deliveryintelligence.identity.application.TooManyAttemptsException;
import br.dev.deliveryintelligence.identity.domain.InvalidEmailException;
import br.dev.deliveryintelligence.identity.domain.WeakPasswordException;
import br.dev.deliveryintelligence.identity.infra.RetryAfter;

/** Erros RFC 9457 com {@code code} estável (docs/api/API_CONTRACTS.md). */
/** Precedência máxima: o handler global tem um {@code Exception.class} que, se viesse antes, engoliria estes. */
@RestControllerAdvice(assignableTypes = { AuthController.class, AccountController.class })
@org.springframework.core.annotation.Order(org.springframework.core.Ordered.HIGHEST_PRECEDENCE)
class IdentityExceptionHandler {

	@ExceptionHandler(InvalidEmailException.class)
	ProblemDetail invalidEmail() {
		return problem(HttpStatus.BAD_REQUEST, "INVALID_EMAIL", "E-mail inválido.");
	}

	@ExceptionHandler(WeakPasswordException.class)
	ProblemDetail weakPassword(WeakPasswordException ex) {
		ProblemDetail problem = problem(HttpStatus.BAD_REQUEST, "WEAK_PASSWORD", "Senha não atende à política.");
		problem.setProperty("reason", ex.violation().name());
		return problem;
	}

	@ExceptionHandler(EmailUnavailableException.class)
	ProblemDetail emailUnavailable() {
		return problem(HttpStatus.CONFLICT, "EMAIL_UNAVAILABLE", "Não foi possível cadastrar com este e-mail.");
	}

	@ExceptionHandler(InvalidCredentialsException.class)
	ProblemDetail invalidCredentials() {
		return problem(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS", "E-mail ou senha inválidos.");
	}

	@ExceptionHandler(AuthController.InvalidRefreshTokenException.class)
	ProblemDetail invalidRefresh() {
		return problem(HttpStatus.UNAUTHORIZED, "INVALID_REFRESH_TOKEN", "Sessão expirada. Entre novamente.");
	}

	@ExceptionHandler(TooManyAttemptsException.class)
	ResponseEntity<ProblemDetail> tooMany(TooManyAttemptsException ex) {
		return ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS)
			.header(HttpHeaders.RETRY_AFTER, String.valueOf(RetryAfter.seconds(ex.retryAfter())))
			.body(problem(HttpStatus.TOO_MANY_REQUESTS, "RATE_LIMITED", "Muitas tentativas. Tente mais tarde."));
	}

	@ExceptionHandler(ResetTokenInvalidException.class)
	ProblemDetail resetTokenInvalid() {
		return problem(HttpStatus.BAD_REQUEST, "RESET_TOKEN_INVALID", "Link de recuperação inválido ou já usado.");
	}

	@ExceptionHandler(ResetTokenExpiredException.class)
	ProblemDetail resetTokenExpired() {
		return problem(HttpStatus.BAD_REQUEST, "RESET_TOKEN_EXPIRED", "Link de recuperação expirado. Peça outro.");
	}

	@ExceptionHandler(PasswordResetUnavailableException.class)
	ProblemDetail passwordResetUnavailable() {
		return problem(HttpStatus.SERVICE_UNAVAILABLE, "PASSWORD_RESET_UNAVAILABLE",
				"Recuperação de senha indisponível no momento.");
	}

	@ExceptionHandler(FederatedProviderUnavailableException.class)
	ProblemDetail federatedUnavailable() {
		return problem(HttpStatus.SERVICE_UNAVAILABLE, "FEDERATED_PROVIDER_UNAVAILABLE",
				"Login com este provedor indisponível.");
	}

	@ExceptionHandler(FederatedTokenInvalidException.class)
	ProblemDetail federatedTokenInvalid() {
		return problem(HttpStatus.UNAUTHORIZED, "FEDERATED_TOKEN_INVALID", "Não foi possível confirmar o login.");
	}

	@ExceptionHandler(FederatedEmailRequiredException.class)
	ProblemDetail federatedEmailRequired() {
		return problem(HttpStatus.BAD_REQUEST, "FEDERATED_EMAIL_REQUIRED",
				"O provedor não informou um e-mail verificado.");
	}

	@ExceptionHandler(FederatedAccountExistsException.class)
	ProblemDetail federatedAccountExists() {
		return problem(HttpStatus.CONFLICT, "FEDERATED_ACCOUNT_EXISTS",
				"Já existe uma conta com este e-mail. Entre com e-mail e senha.");
	}

	@ExceptionHandler(FederatedLoginConflictException.class)
	ProblemDetail federatedConflict() {
		return problem(HttpStatus.CONFLICT, "FEDERATED_LOGIN_CONFLICT", "Tente entrar de novo.");
	}

	@ExceptionHandler(ReauthenticationRequiredException.class)
	ProblemDetail reauthenticationRequired() {
		return problem(HttpStatus.FORBIDDEN, "REAUTHENTICATION_REQUIRED", "Confirme sua senha para continuar.");
	}

	private static ProblemDetail problem(HttpStatus status, String code, String detail) {
		ProblemDetail problem = ProblemDetail.forStatusAndDetail(status, detail);
		problem.setProperty("code", code);
		return problem;
	}

}
