package br.dev.deliveryintelligence.routes.domain;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

import br.dev.deliveryintelligence.platform.Uuid7;

final class RouteFixtures {

	static final Instant NOW = Instant.parse("2026-12-13T10:00:00Z");

	private RouteFixtures() {
	}

	static Route route() {
		return Route.create(UUID.randomUUID(), UUID.randomUUID(),
				new Route.Plan(LocalDate.of(2026, 12, 13), null, null, null, EndMode.RETURN_TO_START, null), NOW);
	}

	static Route.ImportedParcel line(int no, String key, String externalId, String complement) {
		return new Route.ImportedParcel(no, key, new StopAddress("Rua A", "1", "Centro", "Campinas", "SP", "13010000"),
				complement, externalId);
	}

	static Route.ImportResult add(Route route, List<Route.ImportedParcel> lines) {
		return route.addImportedParcels(lines, UUID.randomUUID(), 500, () -> Uuid7.next(NOW), NOW);
	}

	/** Uma encomenda levada até o estado pedido por um caminho válido. */
	static Parcel parcelIn(ParcelStatus status) {
		Route route = route();
		add(route, List.of(line(1, "K1", "P1", null)));
		Parcel p = route.getStops().get(0).getParcels().get(0);
		List<ParcelStatus> path = switch (status) {
			case PENDING -> List.of();
			case EN_ROUTE -> List.of(ParcelStatus.EN_ROUTE);
			case AT_STOP -> List.of(ParcelStatus.EN_ROUTE, ParcelStatus.AT_STOP);
			case DELIVERED -> List.of(ParcelStatus.EN_ROUTE, ParcelStatus.AT_STOP, ParcelStatus.DELIVERED);
			case FAILED -> List.of(ParcelStatus.EN_ROUTE, ParcelStatus.AT_STOP, ParcelStatus.FAILED);
			case RESCHEDULED -> List.of(ParcelStatus.RESCHEDULED);
			case CANCELLED -> List.of(ParcelStatus.CANCELLED);
		};
		for (ParcelStatus step : path) {
			p.transitionTo(step, step == ParcelStatus.FAILED ? FailureReason.RECIPIENT_ABSENT : null, NOW);
		}
		return p;
	}

}
