package br.dev.deliveryintelligence.vehicles.domain;

/** Fonte de energia. Define a unidade do consumo (km por {@link EnergyUnit}) e do preço (centavos por unidade). */
public enum FuelType {

	GASOLINE(EnergyUnit.LITER), ETHANOL(EnergyUnit.LITER), FLEX(EnergyUnit.LITER), DIESEL(EnergyUnit.LITER),
	/** GNV. */
	CNG(EnergyUnit.CUBIC_METER),
	ELECTRIC(EnergyUnit.KWH),
	OTHER(EnergyUnit.UNIT);

	private final EnergyUnit unit;

	FuelType(EnergyUnit unit) {
		this.unit = unit;
	}

	public EnergyUnit unit() {
		return unit;
	}

	public enum EnergyUnit {

		LITER, CUBIC_METER, KWH, UNIT

	}

}
