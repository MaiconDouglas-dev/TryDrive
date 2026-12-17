package br.dev.deliveryintelligence.identity.api;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.UUID;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.identity.application.AuthService;
import br.dev.deliveryintelligence.identity.application.PasswordResetService;
import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.identity.application.RefreshOutcome;
import br.dev.deliveryintelligence.identity.application.TokenPair;

@RestController
@RequestMapping("/api/v1/auth")
class AuthController {

	private final AuthService auth;

	private final PasswordResetService passwordReset;

	private final Clock clock;

	AuthController(AuthService auth, PasswordResetService passwordReset, Clock clock) {
		this.auth = auth;
		this.passwordReset = passwordReset;
		this.clock = clock;
	}

	@PostMapping("/register")
	@ResponseStatus(HttpStatus.CREATED)
	RegisterResponse register(@Valid @RequestBody RegisterRequest request) {
		return new RegisterResponse(auth.register(request.email(), request.password()));
	}

	@PostMapping("/login")
	TokenResponse login(@Valid @RequestBody LoginRequest request) {
		return toResponse(auth.login(request.email(), request.password(), request.deviceLabel()));
	}

	@PostMapping("/refresh")
	@ApiResponse(responseCode = "200", description = "Par de tokens novo; o refresh token anterior deixa de valer.")
	ResponseEntity<TokenResponse> refresh(@Valid @RequestBody RefreshRequest request) {
		return switch (auth.refresh(request.refreshToken())) {
			case RefreshOutcome.Renewed renewed -> ResponseEntity.ok(toResponse(renewed.tokens()));
			case RefreshOutcome.Rejected rejected -> throw new InvalidRefreshTokenException();
		};
	}

	@PostMapping("/logout")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	void logout(@Valid @RequestBody RefreshRequest request) {
		auth.logout(request.refreshToken());
	}

	@PostMapping("/logout-all")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	void logoutAll(CurrentUser user) {
		auth.logoutAll(user.id());
	}

	@PostMapping("/password/forgot")
	@ResponseStatus(HttpStatus.ACCEPTED)
	@Operation(summary = "Pede o e-mail de recuperação de senha",
			description = "Resposta igual para conta existente ou não (não revela cadastro). Sem provedor de e-mail "
					+ "configurado responde 503 PASSWORD_RESET_UNAVAILABLE.")
	@ApiResponse(responseCode = "202", description = "Pedido aceito; se a conta existir, o e-mail é enviado.")
	void forgotPassword(@Valid @RequestBody ForgotPasswordRequest request) {
		passwordReset.requestReset(request.email());
	}

	@PostMapping("/password/reset")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	@Operation(summary = "Define uma nova senha com o token do e-mail",
			description = "Token de uso único. Revoga todas as sessões da conta; é preciso entrar de novo.")
	@ApiResponse(responseCode = "204", description = "Senha redefinida; todas as sessões foram encerradas.")
	void resetPassword(@Valid @RequestBody ResetPasswordRequest request) {
		passwordReset.resetPassword(request.token(), request.newPassword());
	}

	private TokenResponse toResponse(TokenPair tokens) {
		long expiresIn = Math.max(0, Duration.between(clock.instant(), tokens.accessTokenExpiresAt()).toSeconds());
		return new TokenResponse("Bearer", tokens.accessToken(), expiresIn, tokens.refreshToken(),
				tokens.refreshTokenExpiresAt());
	}

	record RegisterRequest(@NotBlank @Size(max = 254) String email, @NotNull @Size(max = 512) String password) {

		@Override
		public String toString() {
			return "RegisterRequest[***]";
		}
	}

	record ForgotPasswordRequest(@NotBlank @Size(max = 254) String email) {

		@Override
		public String toString() {
			return "ForgotPasswordRequest[***]";
		}

	}

	record ResetPasswordRequest(@NotBlank @Size(max = 128) String token,
			@NotNull @Size(max = 512) String newPassword) {

		@Override
		public String toString() {
			return "ResetPasswordRequest[***]";
		}

	}

	record RegisterResponse(UUID userId) {
	}

	record LoginRequest(@NotBlank @Size(max = 254) String email, @NotNull @Size(max = 512) String password,
			@Size(max = 100) String deviceLabel) {

		@Override
		public String toString() {
			return "LoginRequest[***]";
		}
	}

	record RefreshRequest(@NotBlank @Size(max = 128) String refreshToken) {

		@Override
		public String toString() {
			return "RefreshRequest[***]";
		}
	}

	record TokenResponse(String tokenType, String accessToken, long expiresIn, String refreshToken,
			Instant refreshTokenExpiresAt) {
	}

	static class InvalidRefreshTokenException extends RuntimeException {

		InvalidRefreshTokenException() {
			super("Invalid refresh token");
		}

	}

}
