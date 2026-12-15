package br.dev.deliveryintelligence.users.application;

import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.users.UserDefaults;

@Service
class UserDefaultsService implements UserDefaults {

	private final ProfileService profiles;

	UserDefaultsService(ProfileService profiles) {
		this.profiles = profiles;
	}

	@Override
	@Transactional(readOnly = true)
	public int defaultServiceTimeS(UUID userId) {
		return profiles.get(userId).getDefaultServiceTimeS();
	}

}
