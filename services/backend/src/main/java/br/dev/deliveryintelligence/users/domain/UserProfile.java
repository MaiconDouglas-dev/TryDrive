package br.dev.deliveryintelligence.users.domain;

import java.time.Instant;
import java.util.Arrays;
import java.util.EnumSet;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

import br.dev.deliveryintelligence.platform.InvalidInputException;

/**
 * Perfil do entregador. Criado na primeira gravação; antes disso a API devolve {@link #defaults(UUID, Instant)}
 * sem persistir. Contém só o necessário para operar (minimização LGPD).
 */
@Entity
@Table(name = "user_profile")
public class UserProfile {

	public static final Set<String> SUPPORTED_LOCALES = Set.of("pt-BR", "en-US", "es");

	public static final int DEFAULT_SERVICE_TIME_S = 120;

	public static final int MAX_SERVICE_TIME_S = 3600;

	@Id
	@Column(name = "user_id")
	private UUID userId;

	@Column(name = "display_name", length = 80)
	private String displayName;

	@Column(name = "base_city", length = 100)
	private String baseCity;

	@Column(name = "platforms", nullable = false, columnDefinition = "varchar(40)[]")
	private String[] platforms;

	@Enumerated(EnumType.STRING)
	@Column(name = "nav_app", nullable = false, length = 20)
	private NavApp navApp;

	@Column(nullable = false, length = 10)
	private String locale;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 10)
	private Theme theme;

	@Column(name = "default_service_time_s", nullable = false)
	private int defaultServiceTimeS;

	@Column(name = "created_at", nullable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Version
	private Long version;

	protected UserProfile() {
	}

	public static UserProfile defaults(UUID userId, Instant now) {
		UserProfile profile = new UserProfile();
		profile.userId = userId;
		profile.platforms = new String[0];
		profile.navApp = NavApp.GOOGLE_MAPS;
		profile.locale = "pt-BR";
		profile.theme = Theme.SYSTEM;
		profile.defaultServiceTimeS = DEFAULT_SERVICE_TIME_S;
		profile.createdAt = now;
		profile.updatedAt = now;
		return profile;
	}

	/** Substitui todas as preferências (semântica de PUT). Valida tudo antes de alterar qualquer campo. */
	public void replace(ProfileData data, Instant now) {
		String name = Text.optional(data.displayName(), 80, "displayName");
		String city = Text.optional(data.baseCity(), 100, "baseCity");
		InvalidInputException.check(data.navApp() != null, "navApp", "Obrigatório.");
		InvalidInputException.check(data.theme() != null, "theme", "Obrigatório.");
		InvalidInputException.check(data.locale() != null && SUPPORTED_LOCALES.contains(data.locale()), "locale",
				"Idioma não suportado.");
		InvalidInputException.check(data.defaultServiceTimeS() != null && data.defaultServiceTimeS() >= 0
				&& data.defaultServiceTimeS() <= MAX_SERVICE_TIME_S, "defaultServiceTimeS", "Deve estar entre 0 e 3600 segundos.");
		Set<DeliveryPlatform> platformSet = data.platforms() == null ? Set.of() : data.platforms();
		// stream em vez de contains(null): Set.of() lança NPE ao consultar null
		InvalidInputException.check(platformSet.stream().allMatch(java.util.Objects::nonNull), "platforms",
				"Valor inválido.");

		this.displayName = name;
		this.baseCity = city;
		this.platforms = platformSet.stream().map(Enum::name).sorted().toArray(String[]::new);
		this.navApp = data.navApp();
		this.locale = data.locale();
		this.theme = data.theme();
		this.defaultServiceTimeS = data.defaultServiceTimeS();
		this.updatedAt = now;
	}

	public record ProfileData(String displayName, String baseCity, Set<DeliveryPlatform> platforms, NavApp navApp,
			String locale, Theme theme, Integer defaultServiceTimeS) {
	}

	public UUID getUserId() {
		return userId;
	}

	public String getDisplayName() {
		return displayName;
	}

	public String getBaseCity() {
		return baseCity;
	}

	public Set<DeliveryPlatform> getPlatforms() {
		return Arrays.stream(platforms)
			.map(DeliveryPlatform::valueOf)
			.collect(Collectors.toCollection(() -> EnumSet.noneOf(DeliveryPlatform.class)));
	}

	public NavApp getNavApp() {
		return navApp;
	}

	public String getLocale() {
		return locale;
	}

	public Theme getTheme() {
		return theme;
	}

	public int getDefaultServiceTimeS() {
		return defaultServiceTimeS;
	}

	public Long getVersion() {
		return version;
	}

}
