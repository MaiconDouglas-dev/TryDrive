package br.dev.deliveryintelligence.vehicles.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.platform.InvalidInputException;

class VehicleTest {

	static final Instant NOW = Instant.parse("2026-12-12T10:00:00Z");

	static Vehicle.VehicleData data(VehicleType type, String consumption, Integer price, String override) {
		return new Vehicle.VehicleData(type, "Meu veículo", FuelType.GASOLINE,
				consumption == null ? null : new BigDecimal(consumption), price,
				override == null ? null : new BigDecimal(override), null, null);
	}

	static Vehicle vehicle(Vehicle.VehicleData data) {
		return Vehicle.create(UUID.randomUUID(), UUID.randomUUID(), data, NOW);
	}

	@Test
	void costPerKmIsFuelPriceDividedByConsumptionKeepingFractionOfCent() {
		// R$ 6,29/l ÷ 38 km/l (moto) = 16,5526… centavos/km
		CostPerKm cost = vehicle(data(VehicleType.MOTORCYCLE, "38", 629, null)).costPerKm();
		assertThat(cost.source()).isEqualTo(CostPerKm.Source.FUEL_ONLY);
		assertThat(cost.cents()).isEqualByComparingTo("16.55");
	}

	@Test
	void overrideWinsOverCalculation() {
		CostPerKm cost = vehicle(data(VehicleType.CAR, "12", 600, "75.50")).costPerKm();
		assertThat(cost).isEqualTo(new CostPerKm(new BigDecimal("75.50"), CostPerKm.Source.OVERRIDE));
	}

	@Test
	void costIsUnknownWithoutConsumptionOrPriceAndWarns() {
		Vehicle v = vehicle(data(VehicleType.VAN, null, 600, null));
		assertThat(v.costPerKm()).isEqualTo(new CostPerKm(null, CostPerKm.Source.UNKNOWN));
		assertThat(v.warnings()).containsExactly(Vehicle.WARNING_COST_PER_KM_UNKNOWN);
	}

	@Test
	void motorcycleWarnsThatRoutingUsesCarProfile() {
		assertThat(vehicle(data(VehicleType.MOTORCYCLE, "40", 600, null)).warnings())
			.containsExactly(Vehicle.WARNING_MOTORCYCLE_ROUTED_AS_CAR);
	}

	@Test
	void electricUsesKwh() {
		assertThat(FuelType.ELECTRIC.unit()).isEqualTo(FuelType.EnergyUnit.KWH);
		assertThat(FuelType.CNG.unit()).isEqualTo(FuelType.EnergyUnit.CUBIC_METER);
	}

	@Test
	void rejectsOutOfRangeValuesNamingTheField() {
		assertField(data(VehicleType.CAR, "0", 600, null), "consumptionKmPerUnit");
		assertField(data(VehicleType.CAR, "200.01", 600, null), "consumptionKmPerUnit");
		assertField(data(VehicleType.CAR, "12.345", 600, null), "consumptionKmPerUnit");
		assertField(data(VehicleType.CAR, "12", 0, null), "fuelPriceCents");
		assertField(data(VehicleType.CAR, "12", 50_001, null), "fuelPriceCents");
		assertField(data(VehicleType.CAR, "12", 600, "-1"), "costPerKmOverrideCents");
		assertField(data(null, "12", 600, null), "type");
		assertField(new Vehicle.VehicleData(VehicleType.CAR, "   ", FuelType.FLEX, null, null, null, null, null), "name");
		assertField(new Vehicle.VehicleData(VehicleType.CAR, "x".repeat(61), FuelType.FLEX, null, null, null, null, null), "name");
		assertField(new Vehicle.VehicleData(VehicleType.CAR, "Fiorino", FuelType.FLEX, null, null, null, 0, null), "capacityVolumeL");
	}

	@Test
	void failedReplaceLeavesVehicleUnchanged() {
		Vehicle v = vehicle(data(VehicleType.CAR, "12", 600, null));
		assertThatThrownBy(() -> v.replace(data(VehicleType.VAN, "12", 0, null), NOW)).isInstanceOf(InvalidInputException.class);
		assertThat(v.getType()).isEqualTo(VehicleType.CAR);
		assertThat(v.getFuelPriceCents()).isEqualTo(600);
	}

	@Test
	void trimsName() {
		Vehicle v = vehicle(new Vehicle.VehicleData(VehicleType.CAR, "  Fiorino  ", FuelType.FLEX, null, null, null, null, null));
		assertThat(v.getName()).isEqualTo("Fiorino");
	}

	private static void assertField(Vehicle.VehicleData data, String field) {
		assertThatThrownBy(() -> vehicle(data))
			.isInstanceOfSatisfying(InvalidInputException.class, ex -> assertThat(ex.field()).isEqualTo(field));
	}

}
