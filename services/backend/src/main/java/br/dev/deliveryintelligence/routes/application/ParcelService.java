package br.dev.deliveryintelligence.routes.application;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;
import br.dev.deliveryintelligence.routes.application.RouteViews.ParcelView;
import br.dev.deliveryintelligence.routes.domain.DeliveryEvent;
import br.dev.deliveryintelligence.routes.domain.FailureReason;
import br.dev.deliveryintelligence.routes.domain.GeoPoint;
import br.dev.deliveryintelligence.routes.domain.Parcel;
import br.dev.deliveryintelligence.routes.domain.ParcelStatus;
import br.dev.deliveryintelligence.routes.infra.DeliveryEventRepository;
import br.dev.deliveryintelligence.routes.infra.ParcelRepository;

/**
 * Execução (US-503): transições de estado da encomenda, com evento append-only e idempotência para ações
 * reenviadas pelo app depois de ficar sem sinal.
 */
@Service
public class ParcelService {

	public static final String IDEMPOTENCY_KEY_REUSED = "IDEMPOTENCY_KEY_REUSED";

	/** Tolerância para relógio adiantado do celular. */
	static final Duration MAX_CLOCK_SKEW = Duration.ofMinutes(5);

	/** Ação offline mais antiga aceita. */
	static final Duration MAX_OFFLINE_AGE = Duration.ofDays(7);

	private static final Logger log = LoggerFactory.getLogger(ParcelService.class);

	private final ParcelRepository parcels;

	private final DeliveryEventRepository events;

	private final Clock clock;

	ParcelService(ParcelRepository parcels, DeliveryEventRepository events, Clock clock) {
		this.parcels = parcels;
		this.events = events;
		this.clock = clock;
	}

	public record EventView(UUID id, ParcelStatus from, ParcelStatus to, FailureReason reason, Instant deviceTime,
			Instant serverTime) {

		static EventView of(DeliveryEvent e) {
			return new EventView(e.getId(), e.getFromStatus(), e.getToStatus(), e.getReason(), e.getDeviceTime(),
					e.getServerTime());
		}
	}

	public record TransitionResult(ParcelView parcel, EventView event, boolean replayed) {
	}

	@Transactional
	public TransitionResult transition(UUID userId, UUID parcelId, ParcelStatus target, FailureReason reason,
			Instant deviceTime, GeoPoint location, String idempotencyKey) {
		InvalidInputException.check(idempotencyKey == null || idempotencyKey.matches("[A-Za-z0-9_.:-]{8,100}"),
				"Idempotency-Key", "De 8 a 100 caracteres: letras, números, _ . : -");
		if (idempotencyKey != null) {
			var previous = events.findByUserIdAndIdempotencyKey(userId, idempotencyKey);
			if (previous.isPresent()) {
				DeliveryEvent event = previous.get();
				if (!event.getParcelId().equals(parcelId) || event.getToStatus() != target) {
					throw new ConflictException(IDEMPOTENCY_KEY_REUSED);
				}
				Parcel parcel = owned(userId, parcelId);
				return new TransitionResult(ParcelView.of(parcel), EventView.of(event), true);
			}
		}
		Parcel parcel = owned(userId, parcelId);
		Instant now = clock.instant();
		Instant when = deviceTime == null ? now : deviceTime;
		InvalidInputException.check(!when.isAfter(now.plus(MAX_CLOCK_SKEW)), "deviceTime", "No futuro.");
		InvalidInputException.check(!when.isBefore(now.minus(MAX_OFFLINE_AGE)), "deviceTime", "Mais antigo que 7 dias.");

		ParcelStatus from = parcel.transitionTo(target, reason, now);
		DeliveryEvent event;
		try {
			event = events.saveAndFlush(DeliveryEvent.record(Uuid7.next(now), parcelId, userId, from, target, reason,
					when, now, location, idempotencyKey));
		}
		catch (DataIntegrityViolationException ex) { // mesma chave chegou em paralelo
			throw new ConflictException(IDEMPOTENCY_KEY_REUSED);
		}
		parcels.saveAndFlush(parcel);
		log.info("routes.parcel_transition parcelId={} from={} to={}", parcelId, from, target);
		return new TransitionResult(ParcelView.of(parcel), EventView.of(event), false);
	}

	private Parcel owned(UUID userId, UUID parcelId) {
		return parcels.findOwnedInActiveRoute(parcelId, userId).orElseThrow(() -> new NotFoundException("Parcel"));
	}

}
