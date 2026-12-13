package br.dev.deliveryintelligence.routes.application;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.HexFormat;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.orm.ObjectOptimisticLockingFailureException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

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
 * Execução (US-503): transições de estado da encomenda, com evento append-only e idempotência para ações reenviadas
 * pelo app depois de ficar sem sinal.
 *
 * <p>Idempotência sob concorrência (CTO REVIEW 002, item 8): a tentativa que perde a corrida (índice único da chave,
 * transição já aplicada ou versão da encomenda) é reavaliada numa transação NOVA: se a chave já existe com o mesmo
 * conteúdo, devolve o resultado original; com conteúdo diferente, 409 {@code IDEMPOTENCY_KEY_REUSED}.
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

	private final TransactionTemplate tx;

	private final Clock clock;

	ParcelService(ParcelRepository parcels, DeliveryEventRepository events, PlatformTransactionManager transactions,
			Clock clock) {
		this.parcels = parcels;
		this.events = events;
		this.tx = new TransactionTemplate(transactions);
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

	public TransitionResult transition(UUID userId, UUID parcelId, ParcelStatus target, FailureReason reason,
			Instant deviceTime, GeoPoint location, String idempotencyKey) {
		InvalidInputException.check(idempotencyKey == null || idempotencyKey.matches("[A-Za-z0-9_.:-]{8,100}"),
				"Idempotency-Key", "De 8 a 100 caracteres: letras, números, _ . : -");
		String fingerprint = fingerprint(parcelId, target, reason, deviceTime, location);
		try {
			return tx.execute(status -> apply(userId, parcelId, target, reason, deviceTime, location, idempotencyKey,
					fingerprint));
		}
		catch (DataIntegrityViolationException | ObjectOptimisticLockingFailureException | ConflictException ex) {
			if (idempotencyKey == null) {
				throw ex;
			}
			// Outra tentativa com a mesma chave pode ter vencido a corrida: decide com o estado já gravado.
			TransitionResult replay = tx.execute(status -> replayIfSameKey(userId, parcelId, idempotencyKey, fingerprint));
			if (replay == null) {
				throw ex;
			}
			return replay;
		}
	}

	private TransitionResult apply(UUID userId, UUID parcelId, ParcelStatus target, FailureReason reason,
			Instant deviceTime, GeoPoint location, String idempotencyKey, String fingerprint) {
		if (idempotencyKey != null) {
			TransitionResult replay = replayIfSameKey(userId, parcelId, idempotencyKey, fingerprint);
			if (replay != null) {
				return replay;
			}
		}
		Parcel parcel = owned(userId, parcelId);
		Instant now = clock.instant();
		Instant when = deviceTime == null ? now : deviceTime;
		InvalidInputException.check(!when.isAfter(now.plus(MAX_CLOCK_SKEW)), "deviceTime", "No futuro.");
		InvalidInputException.check(!when.isBefore(now.minus(MAX_OFFLINE_AGE)), "deviceTime", "Mais antigo que 7 dias.");

		ParcelStatus from = parcel.transitionTo(target, reason, now);
		// Insere o evento antes de atualizar a encomenda: o índice único da chave decide a corrida.
		DeliveryEvent event = events.saveAndFlush(DeliveryEvent.record(Uuid7.next(now), parcelId, userId, from, target,
				reason, when, now, location, idempotencyKey, idempotencyKey == null ? null : fingerprint));
		parcels.saveAndFlush(parcel);
		log.info("routes.parcel_transition parcelId={} from={} to={}", parcelId, from, target);
		return new TransitionResult(ParcelView.of(parcel), EventView.of(event), false);
	}

	/** Null se a chave ainda não foi usada; resultado original se o conteúdo bate; 409 se diverge. */
	private TransitionResult replayIfSameKey(UUID userId, UUID parcelId, String idempotencyKey, String fingerprint) {
		var previous = events.findByUserIdAndIdempotencyKey(userId, idempotencyKey);
		if (previous.isEmpty()) {
			return null;
		}
		DeliveryEvent event = previous.get();
		if (!event.getParcelId().equals(parcelId) || !fingerprint.equals(event.getRequestFingerprint())) {
			throw new ConflictException(IDEMPOTENCY_KEY_REUSED);
		}
		return new TransitionResult(ParcelView.of(owned(userId, parcelId)), EventView.of(event), true);
	}

	private Parcel owned(UUID userId, UUID parcelId) {
		return parcels.findOwnedInActiveRoute(parcelId, userId).orElseThrow(() -> new NotFoundException("Parcel"));
	}

	/** Conteúdo semântico do pedido (destino, motivo, horário e local informados), sem a chave. */
	static String fingerprint(UUID parcelId, ParcelStatus target, FailureReason reason, Instant deviceTime,
			GeoPoint location) {
		String canonical = String.join("|", parcelId.toString(), String.valueOf(target), String.valueOf(reason),
				deviceTime == null ? "-" : deviceTime.toString(),
				location == null ? "-" : location.lat().toPlainString() + "," + location.lng().toPlainString());
		try {
			return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(canonical.getBytes(StandardCharsets.UTF_8)));
		}
		catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException(e);
		}
	}

}
