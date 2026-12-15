package br.dev.deliveryintelligence.routes.domain;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.CollectionTable;
import jakarta.persistence.Column;
import jakarta.persistence.ElementCollection;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.OrderColumn;
import jakarta.persistence.Table;

import org.hibernate.annotations.Immutable;

/**
 * Sequência de paradas num momento (imutável). Toda mudança de ordem cria uma nova versão; o histórico permite
 * comparar ordem manual × otimizada e auditar reotimizações.
 */
@Entity
@Immutable
@Table(name = "route_version")
public class RouteVersion {

	public enum Kind {

		/** Paradas adicionadas por importação (na ordem das linhas). */
		IMPORT,
		/** Ordem definida pelo usuário. */
		MANUAL,
		OPTIMIZED,
		REOPTIMIZED

	}

	/** Qualidade da solução; MANUAL até existir otimização (Fase 2). Nunca OPTIMAL sem prova. */
	public enum Quality {

		MANUAL, OPTIMAL, FEASIBLE_APPROXIMATE, INFEASIBLE

	}

	@Id
	private UUID id;

	@Column(name = "route_id", nullable = false)
	private UUID routeId;

	@Column(nullable = false)
	private int number;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 20)
	private Kind kind;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 25)
	private Quality quality;

	@ElementCollection(fetch = FetchType.LAZY)
	@CollectionTable(name = "route_version_stop", joinColumns = @JoinColumn(name = "version_id"))
	@Column(name = "stop_id", nullable = false)
	@OrderColumn(name = "seq")
	private List<UUID> stopIds = new ArrayList<>();

	@Column(name = "created_at", nullable = false)
	private Instant createdAt;

	// ---------- resultado da otimização (ciclo 2.5) ----------

	@Column(name = "previous_version_id")
	private UUID previousVersionId;

	@Column(name = "optimization_run_id")
	private UUID optimizationRunId;

	@Column(length = 10)
	private String objective;

	@Column(length = 30)
	private String strategy;

	@Column(name = "distance_m")
	private Long distanceM;

	@Column(name = "duration_s")
	private Long durationS;

	@Column(name = "travel_s")
	private Long travelS;

	@Column(name = "service_s")
	private Long serviceS;

	@Column(name = "wait_s")
	private Long waitS;

	@Column(name = "late_s")
	private Long lateS;

	/** Explicação, violações, conflitos aprovados, baselines e geometria (JSON). */
	@org.hibernate.annotations.JdbcTypeCode(org.hibernate.type.SqlTypes.JSON)
	@Column(columnDefinition = "jsonb")
	private String details;

	protected RouteVersion() {
	}

	/** Métricas da versão otimizada (todas da MESMA matriz da otimização; durações sem trânsito real). */
	public record Metrics(String objective, String strategy, long distanceM, long durationS, long travelS,
			long serviceS, long waitS, long lateS) {
	}

	public static RouteVersion optimized(UUID id, UUID routeId, int number, Kind kind, Quality quality,
			List<UUID> stopIds, UUID previousVersionId, UUID runId, Metrics metrics, String detailsJson, Instant now) {
		RouteVersion v = of(id, routeId, number, kind, stopIds, now);
		v.quality = quality;
		v.previousVersionId = previousVersionId;
		v.optimizationRunId = runId;
		v.objective = metrics.objective();
		v.strategy = metrics.strategy();
		v.distanceM = metrics.distanceM();
		v.durationS = metrics.durationS();
		v.travelS = metrics.travelS();
		v.serviceS = metrics.serviceS();
		v.waitS = metrics.waitS();
		v.lateS = metrics.lateS();
		v.details = detailsJson;
		return v;
	}

	public UUID getPreviousVersionId() {
		return previousVersionId;
	}

	public UUID getOptimizationRunId() {
		return optimizationRunId;
	}

	public String getObjective() {
		return objective;
	}

	public String getStrategy() {
		return strategy;
	}

	public Long getDistanceM() {
		return distanceM;
	}

	public Long getDurationS() {
		return durationS;
	}

	public String getDetails() {
		return details;
	}

	public static RouteVersion of(UUID id, UUID routeId, int number, Kind kind, List<UUID> stopIds, Instant now) {
		RouteVersion v = new RouteVersion();
		v.id = id;
		v.routeId = routeId;
		v.number = number;
		v.kind = kind;
		v.quality = Quality.MANUAL;
		v.stopIds = new ArrayList<>(stopIds);
		v.createdAt = now;
		return v;
	}

	public UUID getId() {
		return id;
	}

	public int getNumber() {
		return number;
	}

	public Kind getKind() {
		return kind;
	}

	public Quality getQuality() {
		return quality;
	}

	public List<UUID> getStopIds() {
		return Collections.unmodifiableList(stopIds);
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

}
