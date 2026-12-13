package br.dev.deliveryintelligence.users.api;

import java.util.Set;

import jakarta.validation.Valid;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.users.application.ProfileService;
import br.dev.deliveryintelligence.users.domain.DeliveryPlatform;
import br.dev.deliveryintelligence.users.domain.NavApp;
import br.dev.deliveryintelligence.users.domain.Theme;
import br.dev.deliveryintelligence.users.domain.UserProfile;

/** Perfil do usuário autenticado. Não há id na URL: não existe como pedir o perfil de outra pessoa. */
@RestController
@RequestMapping("/api/v1/me")
class ProfileController {

	private final ProfileService service;

	ProfileController(ProfileService service) {
		this.service = service;
	}

	@GetMapping
	ProfileResponse get(CurrentUser user) {
		return ProfileResponse.from(service.get(user.id()));
	}

	@PutMapping
	ProfileResponse replace(CurrentUser user, @Valid @RequestBody ProfileRequest request) {
		var data = new UserProfile.ProfileData(request.displayName(), request.baseCity(), request.platforms(),
				request.navApp(), request.locale(), request.theme(), request.defaultServiceTimeS());
		return ProfileResponse.from(service.replace(user.id(), data, request.version()));
	}

	record ProfileRequest(String displayName, String baseCity, Set<DeliveryPlatform> platforms, NavApp navApp,
			String locale, Theme theme, Integer defaultServiceTimeS, Long version) {
	}

	record ProfileResponse(String displayName, String baseCity, Set<DeliveryPlatform> platforms, NavApp navApp,
			String locale, Theme theme, int defaultServiceTimeS, Long version) {

		static ProfileResponse from(UserProfile p) {
			return new ProfileResponse(p.getDisplayName(), p.getBaseCity(), p.getPlatforms(), p.getNavApp(),
					p.getLocale(), p.getTheme(), p.getDefaultServiceTimeS(), p.getVersion());
		}
	}

}
