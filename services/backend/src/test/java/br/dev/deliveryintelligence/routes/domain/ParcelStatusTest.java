package br.dev.deliveryintelligence.routes.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.Map;
import java.util.Set;
import java.util.stream.Stream;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;

/** US-503: todas as 49 combinações origem × destino, contra uma cópia independente da tabela do PRD §4. */
class ParcelStatusTest {

	static final Map<ParcelStatus, Set<ParcelStatus>> PRD = Map.of(
			ParcelStatus.PENDING, Set.of(ParcelStatus.EN_ROUTE, ParcelStatus.RESCHEDULED, ParcelStatus.CANCELLED),
			ParcelStatus.EN_ROUTE, Set.of(ParcelStatus.AT_STOP, ParcelStatus.PENDING, ParcelStatus.CANCELLED),
			ParcelStatus.AT_STOP, Set.of(ParcelStatus.DELIVERED, ParcelStatus.FAILED, ParcelStatus.CANCELLED),
			ParcelStatus.FAILED, Set.of(ParcelStatus.PENDING, ParcelStatus.RESCHEDULED),
			ParcelStatus.RESCHEDULED, Set.of(ParcelStatus.PENDING),
			ParcelStatus.DELIVERED, Set.of(),
			ParcelStatus.CANCELLED, Set.of());

	static Stream<Arguments> allPairs() {
		return Stream.of(ParcelStatus.values())
			.flatMap(from -> Stream.of(ParcelStatus.values()).map(to -> Arguments.of(from, to)));
	}

	@ParameterizedTest(name = "{0} → {1}")
	@MethodSource("allPairs")
	void transitionTableMatchesThePrd(ParcelStatus from, ParcelStatus to) {
		assertThat(from.canMoveTo(to)).isEqualTo(PRD.get(from).contains(to));
	}

	@ParameterizedTest(name = "{0} → {1}")
	@MethodSource("allPairs")
	void parcelEnforcesTheTable(ParcelStatus from, ParcelStatus to) {
		Parcel parcel = RouteFixtures.parcelIn(from);
		FailureReason reason = to == ParcelStatus.FAILED ? FailureReason.RECIPIENT_ABSENT : null;
		if (PRD.get(from).contains(to)) {
			assertThat(parcel.transitionTo(to, reason, RouteFixtures.NOW)).isEqualTo(from);
			assertThat(parcel.getStatus()).isEqualTo(to);
		}
		else {
			assertThatThrownBy(() -> parcel.transitionTo(to, reason, RouteFixtures.NOW))
				.isInstanceOf(InvalidTransitionException.class);
			assertThat(parcel.getStatus()).isEqualTo(from);
		}
	}

}
