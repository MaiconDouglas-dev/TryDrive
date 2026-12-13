package br.dev.deliveryintelligence.vehicles.domain;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

import br.dev.deliveryintelligence.platform.InvalidInputException;

@Entity
@Table(name = "vehicle")
public class Vehicle {

	static final BigDecimal MAX_CONSUMPTION = new BigDecimal("200");

	static final int MAX_FUEL_PRICE_CENTS = 50_000;

	static final BigDecimal MAX_COST_PER_KM_CENTS = new BigDecimal("100000");

	static final int MAX_VOLUME_L = 100_000;

	static final int MAX_WEIGHT_KG = 50_000;

	/** Avisos devolvidos ao app; não impedem o uso do veículo. */
	public static final String WARNING_MOTORCYCLE_ROUTED_AS_CAR = "MOTORCYCLE_ROUTED_AS_CAR";

	public static final String WARNING_COST_PER_KM_UNKNOWN = "COST_PER_KM_UNKNOWN";

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 20)
	private VehicleType type;

	@Column(nullable = false, length = 60)
	private String name;

	@Enumerated(EnumType.STRING)
	@Column(name = "fuel_type", nullable = false, length = 20)
	private FuelType fuelType;

	@Column(name = "consumption_km_per_unit", precision = 6, scale = 2)
	private BigDecimal consumptionKmPerUnit;

	@Column(name = "fuel_price_cents")
	private Integer fuelPriceCents;

	@Column(name = "cost_per_km_override_cents", precision = 10, scale = 2)
	private BigDecimal costPerKmOverrideCents;

	@Column(name = "capacity_volume_l")
	private Integer capacityVolumeL;

	@Column(name = "capacity_weight_kg")
	private Integer capacityWeightKg;

	@Column(name = "archived_at")
	private Instant archivedAt;

	@Column(name = "created_at", nullable = false, updatable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Version
	private Long version;

	protected Vehicle() {
	}

	public static Vehicle create(UUID id, UUID userId, VehicleData data, Instant now) {
		Vehicle vehicle = new Vehicle();
		vehicle.id = id;
		vehicle.userId = userId;
		vehicle.createdAt = now;
		vehicle.replace(data, now);
		return vehicle;
	}

	/** Substitui todos os dados editáveis (semântica de PUT). Valida tudo antes de alterar qualquer campo. */
	public void replace(VehicleData data, Instant now) {
		InvalidInputException.check(data.type() != null, "type", "Obrigatório.");
		InvalidInputException.check(data.fuelType() != null, "fuelType", "Obrigatório.");
		String cleanName = data.name() == null ? "" : data.name().strip();
		InvalidInputException.check(!cleanName.isEmpty(), "name", "Obrigatório.");
		InvalidInputException.check(cleanName.length() <= 60, "name", "Máximo de 60 caracteres.");
		InvalidInputException.check(cleanName.codePoints().noneMatch(Character::isISOControl), "name", "Caracteres inválidos.");

		BigDecimal consumption = data.consumptionKmPerUnit();
		if (consumption != null) {
			InvalidInputException.check(consumption.signum() > 0 && consumption.compareTo(MAX_CONSUMPTION) <= 0
					&& consumption.stripTrailingZeros().scale() <= 2, "consumptionKmPerUnit",
					"Deve ser maior que 0 e no máximo 200, com até 2 casas decimais.");
		}
		inRange(data.fuelPriceCents(), 1, MAX_FUEL_PRICE_CENTS, "fuelPriceCents");
		BigDecimal override = data.costPerKmOverrideCents();
		if (override != null) {
			InvalidInputException.check(override.signum() > 0 && override.compareTo(MAX_COST_PER_KM_CENTS) <= 0
					&& override.stripTrailingZeros().scale() <= 2, "costPerKmOverrideCents",
					"Deve ser maior que 0, com até 2 casas decimais.");
		}
		inRange(data.capacityVolumeL(), 1, MAX_VOLUME_L, "capacityVolumeL");
		inRange(data.capacityWeightKg(), 1, MAX_WEIGHT_KG, "capacityWeightKg");

		this.type = data.type();
		this.name = cleanName;
		this.fuelType = data.fuelType();
		this.consumptionKmPerUnit = consumption == null ? null : consumption.setScale(2, RoundingMode.UNNECESSARY);
		this.fuelPriceCents = data.fuelPriceCents();
		this.costPerKmOverrideCents = override == null ? null : override.setScale(2, RoundingMode.UNNECESSARY);
		this.capacityVolumeL = data.capacityVolumeL();
		this.capacityWeightKg = data.capacityWeightKg();
		this.updatedAt = now;
	}

	public void archive(Instant now) {
		if (archivedAt == null) {
			archivedAt = now;
			updatedAt = now;
		}
	}

	/** Custo informado pelo usuário, senão preço ÷ consumo, senão desconhecido. */
	public CostPerKm costPerKm() {
		if (costPerKmOverrideCents != null) {
			return new CostPerKm(costPerKmOverrideCents, CostPerKm.Source.OVERRIDE);
		}
		if (fuelPriceCents != null && consumptionKmPerUnit != null) {
			BigDecimal cents = BigDecimal.valueOf(fuelPriceCents).divide(consumptionKmPerUnit, 2, RoundingMode.HALF_UP);
			return new CostPerKm(cents, CostPerKm.Source.FUEL_ONLY);
		}
		return new CostPerKm(null, CostPerKm.Source.UNKNOWN);
	}

	public List<String> warnings() {
		List<String> warnings = new ArrayList<>();
		if (type == VehicleType.MOTORCYCLE) {
			warnings.add(WARNING_MOTORCYCLE_ROUTED_AS_CAR);
		}
		if (costPerKm().source() == CostPerKm.Source.UNKNOWN) {
			warnings.add(WARNING_COST_PER_KM_UNKNOWN);
		}
		return warnings;
	}

	private static void inRange(Integer value, int min, int max, String field) {
		if (value != null) {
			InvalidInputException.check(value >= min && value <= max, field, "Deve estar entre " + min + " e " + max + ".");
		}
	}

	public record VehicleData(VehicleType type, String name, FuelType fuelType, BigDecimal consumptionKmPerUnit,
			Integer fuelPriceCents, BigDecimal costPerKmOverrideCents, Integer capacityVolumeL,
			Integer capacityWeightKg) {
	}

	public UUID getId() {
		return id;
	}

	public UUID getUserId() {
		return userId;
	}

	public VehicleType getType() {
		return type;
	}

	public String getName() {
		return name;
	}

	public FuelType getFuelType() {
		return fuelType;
	}

	public BigDecimal getConsumptionKmPerUnit() {
		return consumptionKmPerUnit;
	}

	public Integer getFuelPriceCents() {
		return fuelPriceCents;
	}

	public BigDecimal getCostPerKmOverrideCents() {
		return costPerKmOverrideCents;
	}

	public Integer getCapacityVolumeL() {
		return capacityVolumeL;
	}

	public Integer getCapacityWeightKg() {
		return capacityWeightKg;
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

	public Long getVersion() {
		return version;
	}

}
