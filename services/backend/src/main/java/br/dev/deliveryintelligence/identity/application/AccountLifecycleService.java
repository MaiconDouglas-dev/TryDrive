package br.dev.deliveryintelligence.identity.application;

import java.time.Clock;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.identity.domain.AccountDeletion;
import br.dev.deliveryintelligence.identity.domain.AccountDeletion.AppleRevocation;
import br.dev.deliveryintelligence.identity.domain.AppUser;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity.Provider;
import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;
import br.dev.deliveryintelligence.identity.infra.AccountDeletionRepository;
import br.dev.deliveryintelligence.identity.infra.AppUserRepository;
import br.dev.deliveryintelligence.identity.infra.ExternalIdentityRepository;
import br.dev.deliveryintelligence.identity.infra.IdentityProperties;
import br.dev.deliveryintelligence.platform.CurrentSession;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;
import br.dev.deliveryintelligence.platform.privacy.PersonalDataContributor;

/**
 * Ciclo de vida da conta (CTO REVIEW 010, M5, M9, M10): resumo, exportação dos dados do titular e exclusão.
 *
 * <p>
 * Exclusão: o pedido bloqueia a conta e encerra todas as sessões na hora (mesma transação). A remoção dos dados é um
 * {@code DELETE} do {@code app_user}: todas as tabelas do titular apontam para ele com {@code ON DELETE CASCADE}
 * (mapa em docs/security/PRIVACY_BY_DESIGN.md), então não sobra perfil, veículo, rota, parada, encomenda, evento,
 * importação, memória, otimização, identidade externa, sessão nem token. Fica só o comprovante em
 * {@code account_deletion} (id aleatório e datas). Sem prazo de carência configurado, a remoção roda logo após o
 * pedido; se falhar, o job tenta de novo — a resposta diz o estado real ({@code PENDING} ou {@code COMPLETED}).
 */
@Service
public class AccountLifecycleService {

	public static final String DELETION_CONFIRMATION = "EXCLUIR";

	private static final Logger log = LoggerFactory.getLogger(AccountLifecycleService.class);

	private final AppUserRepository users;

	private final ExternalIdentityRepository identities;

	private final AccountDeletionRepository deletions;

	private final AccountSecurityService security;

	private final SessionRegistry sessions;

	private final AppleCredentialRevoker apple;

	private final List<PersonalDataContributor> contributors;

	private final JdbcClient jdbc;

	private final IdentityProperties properties;

	private final Clock clock;

	AccountLifecycleService(AppUserRepository users, ExternalIdentityRepository identities,
			AccountDeletionRepository deletions, AccountSecurityService security, SessionRegistry sessions,
			AppleCredentialRevoker apple, List<PersonalDataContributor> contributors, JdbcClient jdbc,
			IdentityProperties properties, Clock clock) {
		this.users = users;
		this.identities = identities;
		this.deletions = deletions;
		this.security = security;
		this.sessions = sessions;
		this.apple = apple;
		this.contributors = contributors;
		this.jdbc = jdbc;
		this.properties = properties;
		this.clock = clock;
	}

	@Transactional(readOnly = true)
	public AccountSummary summary(CurrentSession current) {
		AppUser user = activeUser(current.userId());
		return new AccountSummary(user.getId(), user.getEmail(), user.getCreatedAt(), user.getEmailVerifiedAt() != null,
				user.hasPassword());
	}

	// ---------- exportação ----------

	/**
	 * Arquivo JSON com os dados do titular. Gerado na hora e devolvido na resposta: nada é gravado no servidor (sem
	 * arquivo temporário para expirar ou vazar). Exige autenticação recente.
	 */
	@Transactional(readOnly = true)
	public Map<String, Object> export(CurrentSession current) {
		security.requireRecent(current);
		AppUser user = activeUser(current.userId());
		Map<String, Object> account = new LinkedHashMap<>();
		account.put("id", user.getId());
		account.put("email", user.getEmail());
		account.put("createdAt", user.getCreatedAt());
		account.put("emailVerified", user.getEmailVerifiedAt() != null);
		account.put("hasPassword", user.hasPassword());
		account.put("signInMethods", security.signInMethods(current).linked());
		account.put("activeSessions", security.sessions(current));

		Map<String, Object> sections = new TreeMap<>();
		Map<String, Long> thirdParty = new TreeMap<>();
		for (PersonalDataContributor contributor : contributors) {
			PersonalDataContributor.Section section = contributor.export(user.getId());
			sections.put(section.name(), section.data());
			thirdParty.putAll(section.thirdPartyCounts());
		}

		Map<String, Object> notIncluded = new LinkedHashMap<>();
		notIncluded.put("thirdPartyRecordCounts", thirdParty);
		notIncluded.put("explanation", "Endereços, complementos e posições de entrega dos destinatários são dados de "
				+ "terceiros e não entram neste arquivo; aparecem só as quantidades.");
		notIncluded.put("devicePreferences", "Tema e vibração ficam guardados só no aparelho.");

		Map<String, Object> export = new LinkedHashMap<>();
		export.put("format", "trydrive.personal-data-export");
		export.put("formatVersion", 1);
		export.put("generatedAt", clock.instant());
		export.put("account", account);
		export.put("data", sections);
		export.put("notIncluded", notIncluded);
		log.info("identity.data_exported userId={} sections={}", user.getId(), sections.size());
		return export;
	}

	// ---------- exclusão ----------

	/**
	 * Pede a exclusão: exige autenticação recente e a confirmação digitada. Bloqueia a conta e encerra todas as
	 * sessões na mesma transação. A remoção dos dados é feita por {@link #purge(UUID)}.
	 */
	@Transactional
	public AccountDeletion requestDeletion(CurrentSession current, String confirmation,
			String appleAuthorizationCode) {
		security.requireRecent(current);
		if (!DELETION_CONFIRMATION.equals(confirmation)) {
			throw new InvalidInputException("confirmation", "DELETION_CONFIRMATION_REQUIRED");
		}
		AppUser user = activeUser(current.userId());
		Instant now = clock.instant();
		AppleRevocation appleResult = identities.findByUserIdAndProvider(user.getId(), Provider.APPLE).isPresent()
				? apple.revoke(appleAuthorizationCode) : AppleRevocation.NOT_APPLICABLE;
		user.requestDeletion(now);
		int revoked = sessions.revokeAll(user.getId(), null, RevokeReason.ACCOUNT_DELETION, now);
		AccountDeletion deletion = deletions.save(AccountDeletion.request(Uuid7.next(now), user.getId(), now,
				now.plus(properties.accountDeletion().grace()), appleResult));
		log.info("identity.account_deletion_requested userId={} sessionsRevoked={} appleRevocation={}", user.getId(),
				revoked, appleResult);
		return deletion;
	}

	/**
	 * Remove os dados de uma conta com exclusão pedida e vencida. Idempotente: conta já removida só confirma o
	 * comprovante. Devolve o estado final do pedido.
	 */
	@Transactional
	public AccountDeletion purge(UUID userId) {
		AccountDeletion deletion = deletions.findByUserId(userId).orElseThrow(() -> new NotFoundException("Deletion"));
		if (deletion.getStatus() == AccountDeletion.Status.COMPLETED
				|| deletion.getPurgeAfter().isAfter(clock.instant())) {
			return deletion;
		}
		deletion.attempted();
		int removed = jdbc.sql("delete from app_user where id = ? and status = 'DELETION_PENDING'")
			.params(userId)
			.update();
		deletion.completed(clock.instant());
		log.info("identity.account_deleted userId={} removed={}", userId, removed);
		return deletion;
	}

	@Transactional(readOnly = true)
	public List<UUID> dueDeletions() {
		return deletions.findDue(clock.instant());
	}

	private AppUser activeUser(UUID userId) {
		return users.findById(userId).filter(AppUser::isActive).orElseThrow(() -> new NotFoundException("Account"));
	}

	public record AccountSummary(UUID id, String email, Instant createdAt, boolean emailVerified,
			boolean hasPassword) {
	}

}
