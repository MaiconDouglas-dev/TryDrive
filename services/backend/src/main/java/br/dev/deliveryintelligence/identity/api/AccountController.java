package br.dev.deliveryintelligence.identity.api;

import java.time.Instant;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.responses.ApiResponse;

import br.dev.deliveryintelligence.identity.application.AccountDeletionPurger;
import br.dev.deliveryintelligence.identity.application.AccountLifecycleService;
import br.dev.deliveryintelligence.identity.application.AccountLifecycleService.AccountSummary;
import br.dev.deliveryintelligence.identity.application.AccountSecurityService;
import br.dev.deliveryintelligence.identity.application.AccountSecurityService.SessionView;
import br.dev.deliveryintelligence.identity.application.AccountSecurityService.SignInMethods;
import br.dev.deliveryintelligence.identity.domain.AccountDeletion;
import br.dev.deliveryintelligence.identity.domain.AccountDeletion.AppleRevocation;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity.Provider;
import br.dev.deliveryintelligence.platform.CurrentSession;
import br.dev.deliveryintelligence.platform.NotFoundException;

/**
 * Conta, segurança e privacidade do titular (ciclo 3.1.4). Nenhum id de usuário na URL: tudo vale para a conta do
 * access token. Operações sensíveis exigem autenticação recente nesta sessão ({@code POST /account/reauthenticate},
 * 403 {@code REAUTHENTICATION_REQUIRED} sem ela).
 */
@RestController
@RequestMapping("/api/v1/account")
class AccountController {

	private final AccountSecurityService security;

	private final AccountLifecycleService lifecycle;

	private final AccountDeletionPurger purger;

	AccountController(AccountSecurityService security, AccountLifecycleService lifecycle,
			AccountDeletionPurger purger) {
		this.security = security;
		this.lifecycle = lifecycle;
		this.purger = purger;
	}

	@GetMapping
	@Operation(summary = "Dados da conta (e-mail, criação, se tem senha)")
	AccountSummary account(CurrentSession session) {
		return lifecycle.summary(session);
	}

	// ---------- autenticação recente ----------

	@PostMapping("/reauthenticate")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	@Operation(summary = "Confirma a senha para liberar operações sensíveis",
			description = "Marca a sessão atual como autenticada agora (vale por di.identity.recent-auth-window, padrão "
					+ "5 min). Senha errada: 401 INVALID_CREDENTIALS; tentativas demais: 429.")
	@ApiResponse(responseCode = "204", description = "Autenticação recente registrada.")
	void reauthenticate(CurrentSession session, @Valid @RequestBody ReauthenticateRequest request) {
		security.reauthenticateWithPassword(session, request.password());
	}

	@PostMapping("/reauthenticate/{provider}")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	@Operation(summary = "Confirma a posse com Google ou Apple (conta sem senha)",
			description = "O ID token precisa ser novo e da identidade já vinculada a esta conta.")
	@ApiResponse(responseCode = "204", description = "Autenticação recente registrada.")
	void reauthenticateFederated(CurrentSession session, @PathVariable String provider,
			@Valid @RequestBody ProviderTokenRequest request) {
		security.reauthenticateWithProvider(session, provider(provider), request.idToken(), request.nonce());
	}

	// ---------- senha ----------

	@PostMapping("/password")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	@Operation(summary = "Troca a senha",
			description = "Confere a senha atual. Encerra as outras sessões; esta continua. Conta sem senha: 409 "
					+ "PASSWORD_NOT_SET (use a recuperação de senha para criar uma).")
	@ApiResponse(responseCode = "204", description = "Senha trocada; os outros aparelhos saíram da conta.")
	void changePassword(CurrentSession session, @Valid @RequestBody ChangePasswordRequest request) {
		security.changePassword(session, request.currentPassword(), request.newPassword());
	}

	// ---------- aparelhos ----------

	@GetMapping("/sessions")
	@Operation(summary = "Aparelhos conectados (sessões ativas)", description = "Sem tokens; a sessão atual vem marcada.")
	List<SessionView> sessions(CurrentSession session) {
		return security.sessions(session);
	}

	@DeleteMapping("/sessions/{sessionId}")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	@Operation(summary = "Encerra uma sessão",
			description = "Sessão de outra conta ou inexistente: 404. Já encerrada: 204. O access token dela deixa de "
					+ "valer na hora.")
	@ApiResponse(responseCode = "204", description = "Sessão encerrada.")
	void revokeSession(CurrentSession session, @PathVariable UUID sessionId) {
		security.revokeSession(session, sessionId);
	}

	@PostMapping("/sessions/revoke-others")
	@Operation(summary = "Encerra todas as sessões menos a atual")
	RevokedResponse revokeOthers(CurrentSession session) {
		return new RevokedResponse(security.revokeOtherSessions(session));
	}

	// ---------- métodos de acesso ----------

	@GetMapping("/sign-in-methods")
	@Operation(summary = "Métodos de acesso: senha e provedores vinculados",
			description = "available lista os provedores configurados neste servidor (os demais não podem ser vinculados).")
	SignInMethods signInMethods(CurrentSession session) {
		return security.signInMethods(session);
	}

	@PostMapping("/sign-in-methods/{provider}")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	@Operation(summary = "Vincula Google ou Apple à conta",
			description = "Exige autenticação recente e um ID token novo. Nunca vincula por coincidência de e-mail. "
					+ "Identidade já usada por outra conta: 409 IDENTITY_IN_USE.")
	@ApiResponse(responseCode = "204", description = "Provedor vinculado (ou já estava).")
	void link(CurrentSession session, @PathVariable String provider,
			@Valid @RequestBody ProviderTokenRequest request) {
		security.link(session, provider(provider), request.idToken(), request.nonce());
	}

	@PostMapping("/sign-in-methods/{provider}/unlink")
	@Operation(summary = "Desvincula Google ou Apple",
			description = "Exige autenticação recente. Não remove o último método de acesso (409 LAST_SIGN_IN_METHOD). "
					+ "Apple: appleRevocation diz se o vínculo foi revogado na Apple ou se o usuário precisa revogar "
					+ "nos Ajustes do iPhone.")
	UnlinkResponse unlink(CurrentSession session, @PathVariable String provider,
			@Valid @RequestBody(required = false) UnlinkRequest request) {
		String code = request == null ? null : request.appleAuthorizationCode();
		return new UnlinkResponse(security.unlink(session, provider(provider), code));
	}

	// ---------- privacidade ----------

	@PostMapping("/export")
	@Operation(summary = "Exporta os dados do titular (JSON)",
			description = "Exige autenticação recente. Gerado na hora, sem arquivo guardado no servidor e sem cache. "
					+ "Dados de destinatários (terceiros) aparecem só como quantidade.")
	@ApiResponse(responseCode = "200", description = "Arquivo JSON com os dados do titular.")
	ResponseEntity<Map<String, Object>> export(CurrentSession session) {
		Map<String, Object> body = lifecycle.export(session);
		return ResponseEntity.ok()
			.cacheControl(CacheControl.noStore())
			.header(HttpHeaders.CONTENT_DISPOSITION,
					ContentDisposition.attachment().filename("trydrive-meus-dados.json").build().toString())
			.body(body);
	}

	@PostMapping("/deletion")
	@ResponseStatus(HttpStatus.ACCEPTED)
	@Operation(summary = "Pede a exclusão da conta",
			description = "Exige autenticação recente e confirmation = \"EXCLUIR\". Bloqueia a conta e encerra todas as "
					+ "sessões na hora. status COMPLETED: dados removidos; PENDING: conta bloqueada e remoção agendada "
					+ "para purgeAfter. Nunca declara uma remoção que não aconteceu.")
	@ApiResponse(responseCode = "202", description = "Pedido registrado; veja status.")
	DeletionResponse requestDeletion(CurrentSession session, @Valid @RequestBody DeletionRequest request) {
		AccountDeletion requested = lifecycle.requestDeletion(session, request.confirmation(),
				request.appleAuthorizationCode());
		return DeletionResponse.from(purger.purgeIfDue(requested));
	}

	private static Provider provider(String value) {
		try {
			return Provider.valueOf(value.toUpperCase(Locale.ROOT));
		}
		catch (IllegalArgumentException ex) {
			throw new NotFoundException("Provider");
		}
	}

	record ReauthenticateRequest(@NotNull @Size(max = 512) String password) {

		@Override
		public String toString() {
			return "ReauthenticateRequest[***]";
		}

	}

	record ProviderTokenRequest(@NotBlank @Size(max = 8192) String idToken, @Size(max = 128) String nonce) {

		@Override
		public String toString() {
			return "ProviderTokenRequest[***]";
		}

	}

	record ChangePasswordRequest(@NotNull @Size(max = 512) String currentPassword,
			@NotNull @Size(max = 512) String newPassword) {

		@Override
		public String toString() {
			return "ChangePasswordRequest[***]";
		}

	}

	record UnlinkRequest(@Size(max = 512) String appleAuthorizationCode) {

		@Override
		public String toString() {
			return "UnlinkRequest[***]";
		}

	}

	record DeletionRequest(@NotBlank @Size(max = 20) String confirmation,
			@Size(max = 512) String appleAuthorizationCode) {

		@Override
		public String toString() {
			return "DeletionRequest[***]";
		}

	}

	record RevokedResponse(int revoked) {
	}

	record UnlinkResponse(AppleRevocation appleRevocation) {
	}

	record DeletionResponse(AccountDeletion.Status status, Instant requestedAt, Instant purgeAfter, Instant completedAt,
			AppleRevocation appleRevocation) {

		static DeletionResponse from(AccountDeletion d) {
			return new DeletionResponse(d.getStatus(), d.getRequestedAt(), d.getPurgeAfter(), d.getCompletedAt(),
					d.getAppleRevocation());
		}

	}

}
