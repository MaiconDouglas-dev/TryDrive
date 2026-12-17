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
import br.dev.deliveryintelligence.identity.application.FederatedLoginService;
import br.dev.deliveryintelligence.identity.application.PasswordResetService;
import br.dev.deliveryintelligence.identity.domain.AuthSession;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity;
import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.identity.application.RefreshOutcome;
import br.dev.deliveryintelligence.identity.application.TokenPair;

@RestController
@RequestMapping("/api/v1/auth")
class AuthController {

	private final AuthService auth;

	private final PasswordResetService passwordReset;

	private final FederatedLoginService federated;

	private final Clock clock;

	AuthController(AuthService auth, PasswordResetService passwordReset, FederatedLoginService federated,
			Clock clock) {
		this.auth = auth;
		this.passwordReset = passwordReset;
		this.federated = federated;
		this.clock = clock;
	}

	@PostMapping("/register")
	@ResponseStatus(HttpStatus.CREATED)
	RegisterResponse register(@Valid @RequestBody RegisterRequest request) {
		return new RegisterResponse(auth.register(request.email(), request.password()));
	}

	@PostMapping("/login")
	TokenResponse login(@Valid @RequestBody LoginRequest request) {
		return toResponse(auth.login(request.email(), request.password(), request.deviceLabel(), request.platform()));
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
	@Operation(summary = "Encerra todas as sessões da conta",
			description = "Inclui a sessão atual. Os access tokens já emitidos deixam de valer na hora.")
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

	@PostMapping("/federated/nonce")
	@ResponseStatus(HttpStatus.CREATED)
	@Operation(summary = "Nonce de uso único para login social",
			description = "O app embute o SHA-256 do nonce no pedido à Apple e devolve o nonce original no login.")
	NonceResponse federatedNonce() {
		var issued = federated.issueNonce();
		return new NonceResponse(issued.nonce(), issued.expiresAt());
	}

	@PostMapping("/federated/google")
	@Operation(summary = "Entrar com Google",
			description = "Valida o ID token no servidor (assinatura, emissor, audiência, validade, uso único) e devolve "
					+ "a sessão do TryDrive. Conta nova é criada; conta existente com o mesmo e-mail NÃO é vinculada.")
	TokenResponse federatedGoogle(@Valid @RequestBody FederatedLoginRequest request) {
		return toResponse(federated.login(ExternalIdentity.Provider.GOOGLE, request.idToken(), request.nonce(),
				request.deviceLabel(), request.platform()));
	}

	@PostMapping("/federated/apple")
	@Operation(summary = "Entrar com Apple",
			description = "Como o Google, e o nonce (de /federated/nonce) é obrigatório: o token deve trazer o SHA-256 dele.")
	TokenResponse federatedApple(@Valid @RequestBody FederatedLoginRequest request) {
		return toResponse(federated.login(ExternalIdentity.Provider.APPLE, request.idToken(), request.nonce(),
				request.deviceLabel(), request.platform()));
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

	record FederatedLoginRequest(@NotBlank @Size(max = 8192) String idToken, @Size(max = 128) String nonce,
			@Size(max = 100) String deviceLabel, AuthSession.Platform platform) {

		@Override
		public String toString() {
			return "FederatedLoginRequest[***]";
		}

	}

	record NonceResponse(String nonce, Instant expiresAt) {

		@Override
		public String toString() {
			return "NonceResponse[***]";
		}

	}

	record RegisterResponse(UUID userId) {
	}

	record LoginRequest(@NotBlank @Size(max = 254) String email, @NotNull @Size(max = 512) String password,
			@Size(max = 100) String deviceLabel, AuthSession.Platform platform) {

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
