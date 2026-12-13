package br.dev.deliveryintelligence.users.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Instant;
import java.util.Set;
import java.util.UUID;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.platform.InvalidInputException;

class UserProfileTest {

	static final Instant NOW = Instant.parse("2026-12-12T10:00:00Z");

	static UserProfile.ProfileData valid() {
		return new UserProfile.ProfileData("  Carlos  ", "", Set.of(DeliveryPlatform.SHOPEE, DeliveryPlatform.AMAZON),
				NavApp.WAZE, "pt-BR", Theme.DARK, 90);
	}

	@Test
	void defaultsAreSensibleForABrazilianDriver() {
		UserProfile p = UserProfile.defaults(UUID.randomUUID(), NOW);
		assertThat(p.getLocale()).isEqualTo("pt-BR");
		assertThat(p.getNavApp()).isEqualTo(NavApp.GOOGLE_MAPS);
		assertThat(p.getTheme()).isEqualTo(Theme.SYSTEM);
		assertThat(p.getDefaultServiceTimeS()).isEqualTo(120);
		assertThat(p.getPlatforms()).isEmpty();
	}

	@Test
	void replaceNormalizesText() {
		UserProfile p = UserProfile.defaults(UUID.randomUUID(), NOW);
		p.replace(valid(), NOW);
		assertThat(p.getDisplayName()).isEqualTo("Carlos");
		assertThat(p.getBaseCity()).isNull();
		assertThat(p.getPlatforms()).containsExactlyInAnyOrder(DeliveryPlatform.SHOPEE, DeliveryPlatform.AMAZON);
	}

	@Test
	void rejectsInvalidValuesWithoutChangingAnything() {
		UserProfile p = UserProfile.defaults(UUID.randomUUID(), NOW);
		var bad = new UserProfile.ProfileData("Carlos", null, Set.of(), NavApp.WAZE, "fr-FR", Theme.DARK, 90);
		assertThatThrownBy(() -> p.replace(bad, NOW))
			.isInstanceOfSatisfying(InvalidInputException.class, ex -> assertThat(ex.field()).isEqualTo("locale"));
		assertThat(p.getDisplayName()).isNull();
		assertThat(p.getNavApp()).isEqualTo(NavApp.GOOGLE_MAPS);
	}

	@Test
	void rejectsServiceTimeOutOfRangeAndControlCharacters() {
		UserProfile p = UserProfile.defaults(UUID.randomUUID(), NOW);
		assertThatThrownBy(() -> p.replace(new UserProfile.ProfileData(null, null, null, NavApp.ASK, "pt-BR", Theme.LIGHT, 3601), NOW))
			.isInstanceOfSatisfying(InvalidInputException.class, ex -> assertThat(ex.field()).isEqualTo("defaultServiceTimeS"));
		assertThatThrownBy(() -> p.replace(new UserProfile.ProfileData("a\u0000b", null, null, NavApp.ASK, "pt-BR", Theme.LIGHT, 60), NOW))
			.isInstanceOfSatisfying(InvalidInputException.class, ex -> assertThat(ex.field()).isEqualTo("displayName"));
	}

}
