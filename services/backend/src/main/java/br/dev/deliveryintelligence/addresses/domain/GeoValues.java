package br.dev.deliveryintelligence.addresses.domain;

import java.math.BigDecimal;
import java.math.RoundingMode;

/** Arredondamentos das colunas geográficas (numeric(9,6), numeric(4,3), numeric(9,1)). */
final class GeoValues {

	private GeoValues() {
	}

	static BigDecimal coordinate(double value) {
		return BigDecimal.valueOf(value).setScale(6, RoundingMode.HALF_UP);
	}

	static BigDecimal confidence(double value) {
		return BigDecimal.valueOf(Math.max(0, Math.min(1, value))).setScale(3, RoundingMode.HALF_UP);
	}

	static BigDecimal meters(Double value) {
		return value == null ? null : BigDecimal.valueOf(value).setScale(1, RoundingMode.HALF_UP);
	}

	/** Distância aproximada em metros (haversine): agrupamento local, não métrica de rota. */
	static double meters(BigDecimal lat1, BigDecimal lng1, BigDecimal lat2, BigDecimal lng2) {
		double r = 6_371_000;
		double a1 = Math.toRadians(lat1.doubleValue());
		double a2 = Math.toRadians(lat2.doubleValue());
		double dLat = a2 - a1;
		double dLng = Math.toRadians(lng2.doubleValue() - lng1.doubleValue());
		double h = Math.pow(Math.sin(dLat / 2), 2) + Math.cos(a1) * Math.cos(a2) * Math.pow(Math.sin(dLng / 2), 2);
		return 2 * r * Math.asin(Math.sqrt(h));
	}

}
