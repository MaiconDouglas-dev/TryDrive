package br.dev.deliveryintelligence.users.application;

import java.time.Clock;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.users.domain.UserProfile;
import br.dev.deliveryintelligence.users.infra.UserProfileRepository;

@Service
public class ProfileService {

	private final UserProfileRepository profiles;

	private final Clock clock;

	ProfileService(UserProfileRepository profiles, Clock clock) {
		this.profiles = profiles;
		this.clock = clock;
	}

	/** Perfil salvo ou, se nunca foi salvo, os padrões (sem gravar nada). */
	@Transactional(readOnly = true)
	public UserProfile get(UUID userId) {
		return profiles.findById(userId).orElseGet(() -> UserProfile.defaults(userId, clock.instant()));
	}

	/**
	 * @param expectedVersion versão lida pelo cliente; {@code null} = sem verificação (primeira gravação ou última
	 * escrita vence)
	 */
	@Transactional
	public UserProfile replace(UUID userId, UserProfile.ProfileData data, Long expectedVersion) {
		UserProfile profile = profiles.findById(userId).orElse(null);
		if (profile == null) {
			ConflictException.requireVersion(expectedVersion, null);
			profile = UserProfile.defaults(userId, clock.instant());
		}
		else {
			ConflictException.requireVersion(expectedVersion, profile.getVersion());
		}
		profile.replace(data, clock.instant());
		return profiles.saveAndFlush(profile);
	}

}
