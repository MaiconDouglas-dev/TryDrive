package br.dev.deliveryintelligence.routes.domain;

import static br.dev.deliveryintelligence.routes.domain.RouteFixtures.NOW;
import static br.dev.deliveryintelligence.routes.domain.RouteFixtures.add;
import static br.dev.deliveryintelligence.routes.domain.RouteFixtures.line;
import static br.dev.deliveryintelligence.routes.domain.RouteFixtures.route;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.InvalidInputException;

class RouteTest {

	@Test
	void sameStopKeyBecomesOneStopWithManyParcels() {
		Route route = route();
		var result = add(route, List.of(line(1, "K1", "P1", "Apto 11"), line(2, "K1", "P2", "Apto 52"),
				line(3, "K1", "P3", "Apto 103"), line(4, null, null, null), line(5, null, null, null)));
		assertThat(result.stopsCreated()).isEqualTo(3); // K1 + duas linhas sem chave, cada uma sozinha
		assertThat(result.parcelsCreated()).isEqualTo(5);
		assertThat(route.getStops().get(0).getParcels()).extracting(Parcel::getComplement)
			.containsExactly("Apto 11", "Apto 52", "Apto 103");
	}

	@Test
	void laterImportMergesIntoExistingStop() {
		Route route = route();
		add(route, List.of(line(1, "K1", "P1", null)));
		var second = add(route, List.of(line(1, "K1", "P2", null), line(2, "K2", "P3", null)));
		assertThat(second.stopsCreated()).isEqualTo(1);
		assertThat(second.mergedIntoExisting()).isEqualTo(1);
		assertThat(route.getStops()).hasSize(2);
	}

	/** Item 3 (CTO REVIEW 002): o domínio aponta as linhas cuja encomenda já está na rota, sem diferenciar caixa. */
	@Test
	void detectsParcelsAlreadyInRoute() {
		Route route = route();
		add(route, List.of(line(1, "K1", "BR1", null)));
		assertThat(route.linesWithParcelAlreadyInRoute(List.of(line(1, "K9", "br1", null), line(2, "K9", "BR2", null),
				line(3, "K9", null, null)))).containsExactly(1);
	}

	@Test
	void newStopsForCountsOnlyStopsThatWouldBeCreated() {
		Route route = route();
		add(route, List.of(line(1, "K1", null, null)));
		assertThat(route.newStopsFor(List.of(line(1, "K1", null, null), line(2, "K2", null, null),
				line(3, "K2", null, null), line(4, null, null, null), line(5, null, null, null)))).isEqualTo(3);
	}

	@Test
	void stopLimitIsCheckedBeforeChangingAnything() {
		Route route = route();
		List<Route.ImportedParcel> lines = List.of(line(1, "K1", null, null), line(2, "K2", null, null));
		assertThatThrownBy(() -> route.addImportedParcels(lines, UUID.randomUUID(), 1, UUID::randomUUID, NOW))
			.isInstanceOfSatisfying(ConflictException.class, e -> assertThat(e.code()).isEqualTo(Route.ROUTE_STOP_LIMIT));
		assertThat(route.getStops()).isEmpty();
	}

	@Test
	void reorderMustBeAPermutationAndRespectLocksAndVisitedStops() {
		Route route = route();
		add(route, List.of(line(1, "K1", null, null), line(2, "K2", null, null), line(3, "K3", null, null)));
		List<UUID> current = route.getStops().stream().map(Stop::getId).toList();
		UUID a = current.get(0);
		UUID b = current.get(1);
		UUID c = current.get(2);

		assertThat(route.checkReorder(current, List.of(c, b, a))).isTrue();
		assertThat(route.checkReorder(current, current)).isFalse();
		assertThatThrownBy(() -> route.checkReorder(current, List.of(a, b))).isInstanceOf(InvalidInputException.class);
		assertThatThrownBy(() -> route.checkReorder(current, List.of(a, a, b))).isInstanceOf(InvalidInputException.class);
		assertThatThrownBy(() -> route.checkReorder(current, List.of(a, b, UUID.randomUUID())))
			.isInstanceOf(InvalidInputException.class);

		route.planStop(a, StopPriority.HIGH, true, null, null, null, null, current, NOW);
		assertThat(route.stop(a).orElseThrow().getLockedPosition()).isEqualTo(1);
		assertThatThrownBy(() -> route.checkReorder(current, List.of(b, a, c)))
			.isInstanceOfSatisfying(ConflictException.class, e -> assertThat(e.code()).isEqualTo(Route.LOCKED_POSITION_VIOLATED));

		Parcel atC = route.stop(c).orElseThrow().getParcels().get(0);
		atC.transitionTo(ParcelStatus.EN_ROUTE, null, NOW);
		atC.transitionTo(ParcelStatus.AT_STOP, null, NOW);
		atC.transitionTo(ParcelStatus.DELIVERED, null, NOW);
		assertThatThrownBy(() -> route.checkReorder(current, List.of(a, c, b)))
			.isInstanceOfSatisfying(ConflictException.class, e -> assertThat(e.code()).isEqualTo(Route.SETTLED_STOP_MOVED));
	}

	@Test
	void statusProgressAndNextStopFollowParcels() {
		Route route = route();
		add(route, List.of(line(1, "K1", null, null), line(2, "K2", null, null)));
		List<UUID> sequence = route.getStops().stream().map(Stop::getId).toList();
		assertThat(route.status()).isEqualTo(Route.Status.PLANNING);
		assertThat(route.nextStop(sequence)).contains(sequence.get(0));

		Parcel first = route.getStops().get(0).getParcels().get(0);
		first.transitionTo(ParcelStatus.EN_ROUTE, null, NOW);
		assertThat(route.status()).isEqualTo(Route.Status.IN_PROGRESS);
		assertThat(route.getStops().get(0).status()).isEqualTo(Stop.Status.ACTIVE);
		first.transitionTo(ParcelStatus.AT_STOP, null, NOW);
		first.transitionTo(ParcelStatus.FAILED, FailureReason.RECIPIENT_ABSENT, NOW);
		assertThat(route.getStops().get(0).status()).isEqualTo(Stop.Status.PARTIAL);
		assertThat(route.nextStop(sequence)).contains(sequence.get(1));

		route.getStops().get(1).getParcels().get(0).transitionTo(ParcelStatus.CANCELLED, null, NOW);
		assertThat(route.status()).isEqualTo(Route.Status.COMPLETED);
		assertThat(route.nextStop(sequence)).isEmpty();
	}

	@Test
	void failedNeedsAReasonAndReasonIsOnlyForFailedOrCancelled() {
		Parcel atStop = RouteFixtures.parcelIn(ParcelStatus.AT_STOP);
		assertThatThrownBy(() -> atStop.transitionTo(ParcelStatus.FAILED, null, NOW))
			.isInstanceOfSatisfying(InvalidInputException.class, e -> assertThat(e.field()).isEqualTo("reason"));
		assertThatThrownBy(() -> atStop.transitionTo(ParcelStatus.DELIVERED, FailureReason.OTHER, NOW))
			.isInstanceOf(InvalidInputException.class);
		atStop.transitionTo(ParcelStatus.FAILED, FailureReason.ADDRESS_NOT_FOUND, NOW);
		atStop.transitionTo(ParcelStatus.PENDING, null, NOW);
		assertThat(atStop.getFailureReason()).isNull();
	}

	@Test
	void planValidation() {
		Route route = route();
		assertThat(route.getName()).isEqualTo("Rota 13/12/2026");
		GeoPoint depot = GeoPoint.of(new BigDecimal("-22.9056"), new BigDecimal("-47.0608"), "Base", "end");
		assertThatThrownBy(() -> route.replacePlan(new Route.Plan(LocalDate.now(), null, null, null, EndMode.FIXED_END, null), NOW))
			.isInstanceOfSatisfying(InvalidInputException.class, e -> assertThat(e.field()).isEqualTo("end"));
		assertThatThrownBy(() -> route.replacePlan(new Route.Plan(LocalDate.now(), null, null, null, EndMode.OPEN, depot), NOW))
			.isInstanceOf(InvalidInputException.class);
		assertThatThrownBy(() -> GeoPoint.of(new BigDecimal("91"), BigDecimal.ZERO, null, "start"))
			.isInstanceOf(InvalidInputException.class);
		route.replacePlan(new Route.Plan(LocalDate.of(2026, 12, 14), "Zona Sul", null, null, EndMode.FIXED_END, depot), NOW);
		assertThat(route.getEnd().label()).isEqualTo("Base");
	}

	@Test
	void stopPlanningValidatesWindowAndServiceTime() {
		Route route = route();
		add(route, List.of(line(1, "K1", null, null)));
		UUID id = route.getStops().get(0).getId();
		List<UUID> seq = new ArrayList<>(List.of(id));
		assertThatThrownBy(() -> route.planStop(id, StopPriority.NORMAL, false, java.time.LocalTime.of(10, 0), null, null, null, seq, NOW))
			.isInstanceOf(InvalidInputException.class);
		assertThatThrownBy(() -> route.planStop(id, StopPriority.NORMAL, false, java.time.LocalTime.of(10, 0),
				java.time.LocalTime.of(9, 0), null, null, seq, NOW)).isInstanceOf(InvalidInputException.class);
		assertThatThrownBy(() -> route.planStop(id, StopPriority.NORMAL, false, null, null, 3601, null, seq, NOW))
			.isInstanceOf(InvalidInputException.class);
		route.planStop(id, StopPriority.URGENT, false, java.time.LocalTime.of(8, 0), java.time.LocalTime.of(12, 0), 300,
				" Portão azul\nInterfone 12 ", seq, NOW);
		assertThat(route.getStops().get(0).getNotes()).isEqualTo("Portão azul\nInterfone 12");
	}

}
