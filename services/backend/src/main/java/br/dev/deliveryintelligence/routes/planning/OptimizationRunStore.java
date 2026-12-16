package br.dev.deliveryintelligence.routes.planning;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Kind;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Status;

/**
 * Fila de otimização em PostgreSQL (sem broker: CTO REVIEW 005). Toda mudança de estado é um UPDATE com guarda do
 * estado anterior, então dois workers (ou worker × cancelamento) nunca "ganham" a mesma transição.
 */
@Component
class OptimizationRunStore {

	/** Chave do advisory lock que serializa reivindicações entre instâncias (teto global de execuções). */
	private static final long CLAIM_LOCK = 0x0D1_0071L;

	private static final long QUEUE_LOCK = 0x0D1_0072L;

	private final JdbcClient jdbc;

	OptimizationRunStore(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	record Run(UUID id, UUID routeId, UUID userId, Kind kind, String objective, Status status, long routeRevision,
			String requestJson, String requestHash, String idempotencyKey, int attempts, int maxAttempts, String worker,
			Instant heartbeatAt, Instant queuedAt, Instant startedAt, Instant finishedAt, Instant expiresAt,
			String errorCode, String resultJson, UUID appliedVersionId, Instant appliedAt) {
	}

	private static final String COLUMNS = """
			id, route_id, user_id, kind, objective, status, route_revision, CAST(request AS text) AS request,
			request_hash, idempotency_key, attempts, max_attempts, worker, heartbeat_at, queued_at, started_at,
			finished_at, expires_at, error_code, CAST(result AS text) AS result, applied_version_id, applied_at""";

	private static Run map(ResultSet rs, int i) throws SQLException {
		return new Run(rs.getObject("id", UUID.class), rs.getObject("route_id", UUID.class),
				rs.getObject("user_id", UUID.class), Kind.valueOf(rs.getString("kind")), rs.getString("objective"),
				Status.valueOf(rs.getString("status")), rs.getLong("route_revision"), rs.getString("request"),
				rs.getString("request_hash"), rs.getString("idempotency_key"), rs.getInt("attempts"),
				rs.getInt("max_attempts"), rs.getString("worker"), instant(rs, "heartbeat_at"), instant(rs, "queued_at"),
				instant(rs, "started_at"), instant(rs, "finished_at"), instant(rs, "expires_at"),
				rs.getString("error_code"), rs.getString("result"), rs.getObject("applied_version_id", UUID.class),
				instant(rs, "applied_at"));
	}

	private static Instant instant(ResultSet rs, String col) throws SQLException {
		Timestamp t = rs.getTimestamp(col);
		return t == null ? null : t.toInstant();
	}

	private static Timestamp ts(Instant i) {
		return i == null ? null : Timestamp.from(i);
	}

	void insert(UUID id, UUID routeId, UUID userId, Kind kind, String objective, long routeRevision, String requestJson,
			String requestHash, String idempotencyKey, int maxAttempts, Instant now, Instant expiresAt) {
		jdbc.sql("""
				INSERT INTO optimization_run (id, route_id, user_id, kind, objective, status, route_revision, request,
				                              request_hash, idempotency_key, max_attempts, queued_at, expires_at)
				VALUES (:id, :route, :user, :kind, :objective, 'QUEUED', :rev, CAST(:request AS jsonb), :hash, :key,
				        :max, :now, :expires)""")
			.param("id", id)
			.param("route", routeId)
			.param("user", userId)
			.param("kind", kind.name())
			.param("objective", objective)
			.param("rev", routeRevision)
			.param("request", requestJson)
			.param("hash", requestHash)
			.param("key", idempotencyKey)
			.param("max", maxAttempts)
			.param("now", ts(now))
			.param("expires", ts(expiresAt))
			.update();
	}

	Optional<Run> find(UUID id, UUID routeId, UUID userId) {
		return jdbc.sql("SELECT " + COLUMNS
				+ " FROM optimization_run WHERE id = :id AND route_id = :route AND user_id = :user")
			.param("id", id)
			.param("route", routeId)
			.param("user", userId)
			.query(OptimizationRunStore::map)
			.optional();
	}

	Optional<Run> byIdempotencyKey(UUID userId, String key) {
		return jdbc.sql("SELECT " + COLUMNS + " FROM optimization_run WHERE user_id = :user AND idempotency_key = :key")
			.param("user", userId)
			.param("key", key)
			.query(OptimizationRunStore::map)
			.optional();
	}

	Optional<Run> get(UUID id) {
		return jdbc.sql("SELECT " + COLUMNS + " FROM optimization_run WHERE id = :id")
			.param("id", id)
			.query(OptimizationRunStore::map)
			.optional();
	}

	int activeForUser(UUID userId) {
		return jdbc.sql("SELECT count(*) FROM optimization_run WHERE user_id = :u AND status IN ('QUEUED', 'RUNNING')")
			.param("u", userId)
			.query(Integer.class)
			.single();
	}

	int requestedSince(UUID userId, Instant since) {
		return jdbc.sql("SELECT count(*) FROM optimization_run WHERE user_id = :u AND queued_at >= :since")
			.param("u", userId)
			.param("since", ts(since))
			.query(Integer.class)
			.single();
	}

	int queued() {
		return jdbc.sql("SELECT count(*) FROM optimization_run WHERE status = 'QUEUED'").query(Integer.class).single();
	}

	int running() {
		return jdbc.sql("SELECT count(*) FROM optimization_run WHERE status = 'RUNNING'").query(Integer.class).single();
	}

	/** Trava por usuário durante a transação de enfileiramento (limites corretos entre instâncias). */
	/**
	 * Serializa a checagem do teto GLOBAL da fila com a inserção (CTO REVIEW 006, Missão 4): sem isto, pedidos simultâneos
	 * de usuários diferentes contavam a fila ao mesmo tempo e todos passavam. Sempre depois de {@link #lockUser}.
	 */
	void lockQueue() {
		jdbc.sql("SELECT pg_advisory_xact_lock(:k)").param("k", QUEUE_LOCK).query().singleRow();
	}

	void lockUser(UUID userId) {
		jdbc.sql("SELECT pg_advisory_xact_lock(hashtextextended(CAST(:u AS text), 77))")
			.param("u", userId)
			.query()
			.singleRow();
	}

	/**
	 * Reivindica o próximo pedido da fila, respeitando o teto GLOBAL de execuções (contado no banco sob advisory lock).
	 * Deve rodar numa transação curta própria.
	 */
	Optional<Run> claimNext(String worker, int maxRunningGlobal, Instant now) {
		jdbc.sql("SELECT pg_advisory_xact_lock(:k)").param("k", CLAIM_LOCK).query().singleRow();
		if (running() >= maxRunningGlobal) {
			return Optional.empty();
		}
		return jdbc.sql("""
				UPDATE optimization_run SET status = 'RUNNING', worker = :worker, attempts = attempts + 1,
				       started_at = :now, heartbeat_at = :now
				WHERE id = (SELECT id FROM optimization_run WHERE status = 'QUEUED' AND expires_at > :now
				            ORDER BY queued_at, id FOR UPDATE SKIP LOCKED LIMIT 1)
				RETURNING""" + " " + COLUMNS) // text block remove o espaço final
			.param("worker", worker)
			.param("now", ts(now))
			.query(OptimizationRunStore::map)
			.optional();
	}

	/**
	 * Fencing (CTO REVIEW 006, Missão 4): heartbeat, término e nova tentativa só valem para a tentativa atual
	 * (mesmo worker E mesmo número de tentativa). O nome do worker é fixo por instância, então sozinho não separa uma
	 * tentativa antiga de uma nova reivindicada pela mesma instância depois de uma recuperação.
	 */
	void heartbeat(UUID id, String worker, int attempt, Instant now) {
		jdbc.sql("""
				UPDATE optimization_run SET heartbeat_at = :now
				WHERE id = :id AND status = 'RUNNING' AND worker = :w AND attempts = :a""")
			.param("now", ts(now))
			.param("id", id)
			.param("w", worker)
			.param("a", attempt)
			.update();
	}

	/** A tentativa ainda é a atual e está rodando (nem cancelada, nem recuperada, nem retomada). */
	boolean holds(UUID id, String worker, int attempt) {
		return jdbc.sql("""
				SELECT count(*) FROM optimization_run
				WHERE id = :id AND status = 'RUNNING' AND worker = :w AND attempts = :a""")
			.param("id", id)
			.param("w", worker)
			.param("a", attempt)
			.query(Integer.class)
			.single() == 1;
	}

	Status status(UUID id) {
		return jdbc.sql("SELECT status FROM optimization_run WHERE id = :id")
			.param("id", id)
			.query((rs, i) -> Status.valueOf(rs.getString(1)))
			.single();
	}

	/** Termina uma execução deste worker. false = alguém mudou o estado antes (cancelado, recuperado). */
	boolean finish(UUID id, String worker, int attempt, Status to, String errorCode, String resultJson, Instant now) {
		return jdbc.sql("""
				UPDATE optimization_run SET status = :to, error_code = :err, result = CAST(:result AS jsonb),
				       finished_at = :now
				WHERE id = :id AND status = 'RUNNING' AND worker = :w AND attempts = :a""")
			.param("a", attempt)
			.param("to", to.name())
			.param("err", errorCode)
			.param("result", resultJson)
			.param("now", ts(now))
			.param("id", id)
			.param("w", worker)
			.update() == 1;
	}

	/** Falha transitória: volta para a fila se ainda houver tentativas; senão FAILED. */
	boolean requeueOrFail(UUID id, String worker, int attempt, String errorCode, Instant now) {
		return jdbc.sql("""
				UPDATE optimization_run
				SET status = CASE WHEN attempts < max_attempts THEN 'QUEUED' ELSE 'FAILED' END,
				    worker = NULL, error_code = :err,
				    finished_at = CASE WHEN attempts < max_attempts THEN NULL ELSE CAST(:now AS timestamptz) END
				WHERE id = :id AND status = 'RUNNING' AND worker = :w AND attempts = :a""")
			.param("a", attempt)
			.param("err", errorCode)
			.param("now", ts(now))
			.param("id", id)
			.param("w", worker)
			.update() == 1;
	}

	/** Cancela se ainda ativo. */
	boolean cancel(UUID id, UUID userId, Instant now) {
		return jdbc.sql("""
				UPDATE optimization_run SET status = 'CANCELLED', finished_at = :now
				WHERE id = :id AND user_id = :u AND status IN ('QUEUED', 'RUNNING')""")
			.param("now", ts(now))
			.param("id", id)
			.param("u", userId)
			.update() == 1;
	}

	/** Worker caiu (sem batimento): volta para a fila ou falha se esgotou as tentativas. */
	int recoverStale(Instant staleBefore, Instant now) {
		return jdbc.sql("""
				UPDATE optimization_run
				SET status = CASE WHEN attempts < max_attempts THEN 'QUEUED' ELSE 'FAILED' END,
				    error_code = CASE WHEN attempts < max_attempts THEN 'WORKER_LOST_RETRYING' ELSE 'WORKER_LOST' END,
				    worker = NULL,
				    finished_at = CASE WHEN attempts < max_attempts THEN NULL ELSE CAST(:now AS timestamptz) END
				WHERE status = 'RUNNING' AND heartbeat_at < :stale""")
			.param("stale", ts(staleBefore))
			.param("now", ts(now))
			.update();
	}

	int expire(Instant now) {
		return jdbc.sql("""
				UPDATE optimization_run SET status = 'FAILED', error_code = 'EXPIRED', finished_at = :now
				WHERE status = 'QUEUED' AND expires_at <= :now""")
			.param("now", ts(now))
			.update();
	}

	void markStale(UUID id) {
		jdbc.sql("UPDATE optimization_run SET status = 'STALE' WHERE id = :id AND status = 'SUCCEEDED' AND applied_at IS NULL")
			.param("id", id)
			.update();
	}

	boolean markApplied(UUID id, UUID versionId, Instant now) {
		return jdbc.sql("""
				UPDATE optimization_run SET applied_version_id = :v, applied_at = :now
				WHERE id = :id AND status = 'SUCCEEDED' AND applied_at IS NULL""")
			.param("v", versionId)
			.param("now", ts(now))
			.param("id", id)
			.update() == 1;
	}

	/** Revisão atual da rota, travando a linha até o fim da transação (aplicação atômica). */
	Optional<Long> lockRouteRevision(UUID routeId, UUID userId) {
		return jdbc.sql("""
				SELECT revision FROM route WHERE id = :id AND user_id = :u AND archived_at IS NULL FOR UPDATE""")
			.param("id", routeId)
			.param("u", userId)
			.query(Long.class)
			.optional();
	}

	long routeRevision(UUID routeId) {
		return jdbc.sql("SELECT revision FROM route WHERE id = :id").param("id", routeId).query(Long.class).single();
	}

	/** Paradas concluídas na ordem REAL: último evento de cada parada (servidor), desempate pela sequência. */
	List<UUID> completionOrder(UUID routeId) {
		return jdbc.sql("""
				SELECT p.stop_id FROM delivery_event e JOIN parcel p ON p.id = e.parcel_id
				WHERE p.route_id = :r GROUP BY p.stop_id ORDER BY max(e.server_time), p.stop_id""")
			.param("r", routeId)
			.query((rs, i) -> rs.getObject(1, UUID.class))
			.list();
	}

}
