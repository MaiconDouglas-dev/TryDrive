package br.dev.deliveryintelligence.routes.application;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.List;
import java.util.UUID;

import br.dev.deliveryintelligence.routes.domain.EndMode;
import br.dev.deliveryintelligence.routes.domain.FailureReason;
import br.dev.deliveryintelligence.routes.domain.GeoPoint;
import br.dev.deliveryintelligence.routes.domain.Parcel;
import br.dev.deliveryintelligence.routes.domain.ParcelStatus;
import br.dev.deliveryintelligence.routes.domain.Route;
import br.dev.deliveryintelligence.routes.domain.RouteVersion;
import br.dev.deliveryintelligence.routes.domain.Stop;
import br.dev.deliveryintelligence.routes.domain.StopAddress;
import br.dev.deliveryintelligence.routes.domain.StopPriority;

/** Modelos de leitura montados dentro da transação (a API não toca em entidades lazy). */
public final class RouteViews {

	private RouteViews() {
	}

	/** Resumo da lista: estado e progresso vêm junto para a Home não precisar abrir cada rota (ciclo 3.2.1). */
	public record RouteSummary(UUID id, LocalDate serviceDate, String name, UUID vehicleId, Instant createdAt,
			Route.Status status, Progress progress) {

		static RouteSummary of(Route r) {
			return new RouteSummary(r.getId(), r.getServiceDate(), r.getName(), r.getVehicleId(), r.getCreatedAt(),
					r.status(), Progress.of(r));
		}
	}

	public record Progress(int stops, int stopsCompleted, int parcels, int delivered, int failed, int open) {

		static Progress of(Route r) {
			List<Parcel> parcels = r.getStops().stream().flatMap(s -> s.getParcels().stream()).toList();
			return new Progress(r.getStops().size(),
					(int) r.getStops().stream().filter(s -> s.status() == Stop.Status.COMPLETED).count(), parcels.size(),
					(int) parcels.stream().filter(p -> p.getStatus() == ParcelStatus.DELIVERED).count(),
					(int) parcels.stream().filter(p -> p.getStatus() == ParcelStatus.FAILED).count(),
					(int) parcels.stream().filter(p -> p.getStatus().isOpen()).count());
		}
	}

	public record VersionView(int number, RouteVersion.Kind kind, RouteVersion.Quality quality, int stopCount,
			Instant createdAt) {

		static VersionView of(RouteVersion v) {
			return v == null ? null
					: new VersionView(v.getNumber(), v.getKind(), v.getQuality(), v.getStopIds().size(), v.getCreatedAt());
		}
	}

	public record ParcelView(UUID id, String externalId, String complement, ParcelStatus status,
			FailureReason failureReason, Long version) {

		static ParcelView of(Parcel p) {
			return new ParcelView(p.getId(), p.getExternalId(), p.getComplement(), p.getStatus(), p.getFailureReason(),
					p.getVersion());
		}
	}

	/** Ponto da parada: precisão e origem para o app mostrar o que precisa de revisão. */
	public record LocationView(java.math.BigDecimal lat, java.math.BigDecimal lng, String precision, String source,
			String entrance) {
	}

	public record StopView(UUID id, int seq, Stop.Status status, StopAddress address, Stop.GroupingBasis groupingBasis,
			StopPriority priority,
			boolean locked, LocalTime windowStart, LocalTime windowEnd, Integer serviceTimeS, String notes,
			LocationView location, List<ParcelView> parcels, Long version) {

		static StopView of(Stop s, int seq) {
			LocationView location = s.location()
				.map(l -> new LocationView(l.lat(), l.lng(), l.precision(), l.source(), l.entrance()))
				.orElse(null);
			return new StopView(s.getId(), seq, s.status(), s.address(), s.getGroupingBasis(), s.getPriority(), s.getLockedPosition() != null,
					s.getWindowStart(), s.getWindowEnd(), s.getServiceTimeS(), s.getNotes(), location,
					s.getParcels().stream().map(ParcelView::of).toList(), s.getVersion());
		}
	}

	public record RouteDetails(UUID id, LocalDate serviceDate, String name, UUID vehicleId, GeoPoint start,
			EndMode endMode, GeoPoint end, Route.Status status, Progress progress, UUID nextStopId,
			VersionView currentVersion, List<StopView> stops, Long version, long revision) {

		static RouteDetails of(Route r, RouteVersion current) {
			return of(r, current, r.getRevision());
		}

		/** {@code revision} lido do banco depois do flush: os triggers mudam a revisão sem atualizar a entidade. */
		static RouteDetails of(Route r, RouteVersion current, long revision) {
			List<UUID> sequence = current == null ? List.of() : current.getStopIds();
			List<StopView> stops = new java.util.ArrayList<>();
			for (int i = 0; i < sequence.size(); i++) {
				int seq = i + 1;
				r.stop(sequence.get(i)).ifPresent(s -> stops.add(StopView.of(s, seq)));
			}
			Progress progress = Progress.of(r);
			return new RouteDetails(r.getId(), r.getServiceDate(), r.getName(), r.getVehicleId(), r.getStart(),
					r.getEndMode(), r.getEnd(), r.status(), progress, r.nextStop(sequence).orElse(null),
					VersionView.of(current), stops, r.getVersion(), revision);
		}
	}

	/** {@code skippedDuplicateLineNos}: linhas puladas por {@code onDuplicateParcel=SKIP} (encomenda já na rota). */
	public record CommitResult(int stopsCreated, int parcelsCreated, int mergedIntoExistingStops,
			List<Integer> skippedDuplicateLineNos, RouteDetails route) {
	}

}
