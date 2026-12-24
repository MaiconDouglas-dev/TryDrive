package br.dev.deliveryintelligence.routes.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

import com.jayway.jsonpath.JsonPath;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.test.util.AopTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionExecution;
import org.springframework.transaction.TransactionExecutionListener;
import org.springframework.transaction.support.TransactionTemplate;

import tools.jackson.databind.json.JsonMapper;

import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.addresses.ImportCommits;

/**
 * US-1218: o que acontece quando a confirmação de um lote termina depois que o app consultou o lote. São testes de
 * caracterização: descrevem o comportamento ATUAL, inclusive o indesejado. "MUDA COM A ADR-0011" marca a expectativa que
 * a correção proposta inverte. "SEGUE POSSÍVEL" marca o que o servidor continuará aceitando entre lotes independentes:
 * ali a correção é o app só liberar a edição depois da recuperação, nunca por esta leitura.
 *
 * <p>As transações são as reais, abertas pelos próprios endpoints, em threads e conexões diferentes. A ordem é
 * controlada por portões (nunca por espera de tempo): o portão para a requisição depois de ler o lote ou depois de
 * gravar e antes do commit no banco.
 */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, LateCommitIT.Gates.class })
@Timeout(60)
class LateCommitIT {

	/** Três encomendas no mesmo prédio e uma em outra rua: 2 paradas e 4 encomendas. Sem código de encomenda. */
	static final String LIST = """
			Rua das Palmeiras, 100 - Apto 11 - Centro, Campinas - SP, 13010-000
			Rua das Palmeiras, 100 - Apto 52 - Centro, Campinas - SP, 13010-000
			Rua das Palmeiras, 100 - Apto 103 - Centro, Campinas - SP, 13010-000
			Rua São Bento, 20, Centro, Campinas - SP, 13010-200
			""";

	static final String LIST_WITH_PARCEL_ID = "#BR111111111BR Rua São Bento, 20, Centro, Campinas - SP, 13010-200";

	final JsonMapper json = JsonMapper.builder().build();

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	PlatformTransactionManager transactions;

	@Autowired
	Gates gates;

	@MockitoSpyBean
	ImportCommits importCommits;

	final ExecutorService pool = Executors.newCachedThreadPool();

	String token;

	@BeforeEach
	void setUp() throws Exception {
		token = TestUsers.newUserToken(mvc);
		ImportCommits target = AopTestUtils.getUltimateTargetObject(importCommits);
		doAnswer(call -> {
			Object lines = call.callRealMethod();
			gates.pass(gates.afterRead);
			return lines;
		}).when(target).commit(any(), any(), any());
	}

	@AfterEach
	void tearDown() throws Exception {
		gates.openAll();
		pool.shutdown();
		assertThat(pool.awaitTermination(20, TimeUnit.SECONDS)).as("nenhuma transação presa").isTrue();
	}

	// ---------- 1. leitura intermediária ----------

	/** A mesma leitura "lote aberto" antecede os dois desfechos: ela não diz o que aconteceu com a tentativa. */
	@Test
	void openReadDuringTheCommitPrecedesBothOutcomes() throws Exception {
		for (boolean fails : List.of(false, true)) {
			String route = newRoute(token);
			String batch = newBatch(token, LIST);
			String reviewed = read(token, batch).body();
			long version = version(batch);

			Gate gate = gates.arm(gates.beforeCommit, fails);
			Future<Response> attempt = pool.submit(() -> commit(token, route, batch));
			gate.awaitArrival();
			// A já gravou na própria transação (a linha do lote está travada), mas nada foi efetivado.
			assertRowLocked(() -> jdbc.queryForList("select id from import_batch where id = ?::uuid for update nowait", batch));
			assertThat(read(token, batch).body()).as("falha=%s", fails).isEqualTo(reviewed);
			assertThat(parcels(route)).isZero();

			gate.open();
			assertThat(attempt.get(20, TimeUnit.SECONDS).status()).isEqualTo(fails ? 500 : 200);
			if (fails) {
				assertThat(read(token, batch).body()).isEqualTo(reviewed);
				assertThat(parcels(route)).isZero();
			}
			else {
				assertThat(read(token, batch).<String>at("$.committedRouteId")).isEqualTo(route);
				assertThat(version(batch)).isEqualTo(version + 1);
				assertThat(List.of(stops(route), parcels(route))).containsExactly(2, 4);
			}
		}
	}

	/** SEGUE POSSÍVEL. Lista reenviada depois da leitura intermediária: as mesmas entregas entram duas vezes. */
	@Test
	void secondImportOfTheSameListAfterTheOpenReadDuplicatesDeliveries() throws Exception {
		String route = newRoute(token);
		String first = newBatch(token, LIST);
		Gate gate = gates.arm(gates.beforeCommit, false);
		Future<Response> attempt = pool.submit(() -> commit(token, route, first));
		gate.awaitArrival();
		assertThat(read(token, first).has("$.committedRouteId")).isFalse();
		String second = newBatch(token, LIST); // o app liberou a edição e a pessoa verificou a lista de novo
		gate.open();
		assertThat(attempt.get(20, TimeUnit.SECONDS).status()).isEqualTo(200);

		Response again = commit(token, route, second);
		assertThat(again.status()).isEqualTo(200);
		assertThat(again.<Integer>at("$.stopsCreated")).as("junta nas paradas existentes").isZero();
		assertThat(List.of(stops(route), parcels(route))).as("4 entregas viraram 8").containsExactly(2, 8);
	}

	/** SEGUE POSSÍVEL. Em outra rota nem é preciso esperar: o segundo lote é efetivado antes do primeiro. */
	@Test
	void secondImportIntoAnotherRouteFinishesBeforeTheLateCommit() throws Exception {
		String route = newRoute(token);
		String other = newRoute(token);
		String first = newBatch(token, LIST);
		Gate gate = gates.arm(gates.beforeCommit, false);
		Future<Response> attempt = pool.submit(() -> commit(token, route, first));
		gate.awaitArrival();
		assertThat(commit(token, other, newBatch(token, LIST)).status()).isEqualTo(200);
		assertThat(List.of(parcels(route), parcels(other))).containsExactly(0, 4);
		gate.open();
		assertThat(attempt.get(20, TimeUnit.SECONDS).status()).isEqualTo(200);
		assertThat(List.of(parcels(route), parcels(other))).containsExactly(4, 4);
	}

	/** SEGUE POSSÍVEL sem recuperação. Requisição que ainda não chegou: sem transação em curso, nenhuma trava a detectaria. */
	@Test
	void requestThatArrivesAfterTheOpenReadIsStillAccepted() throws Exception {
		String route = newRoute(token);
		String first = newBatch(token, LIST);
		assertThat(read(token, first).has("$.committedRouteId")).isFalse();
		assertThat(commit(token, route, newBatch(token, LIST)).status()).isEqualTo(200);
		assertThat(commit(token, route, first).status()).as("a tentativa antiga chega agora").isEqualTo(200);
		assertThat(parcels(route)).isEqualTo(8);
	}

	/** O código da encomenda protege só dentro da mesma rota. */
	@Test
	void parcelIdOnlyProtectsTheSameRoute() throws Exception {
		String route = newRoute(token);
		assertThat(commit(token, route, newBatch(token, LIST_WITH_PARCEL_ID)).status()).isEqualTo(200);
		String second = newBatch(token, LIST_WITH_PARCEL_ID);
		long version = version(second);

		Response refused = commit(token, route, second);
		assertThat(refused.code()).isEqualTo("PARCEL_ALREADY_IN_ROUTE");
		// Rollback pela regra: o lote já tinha sido marcado na transação, e a marca foi desfeita.
		assertThat(read(token, second).has("$.committedRouteId")).isFalse();
		assertThat(version(second)).isEqualTo(version);
		assertThat(parcels(route)).isEqualTo(1);

		String other = newRoute(token);
		assertThat(commit(token, other, second).status()).isEqualTo(200);
		assertThat(parcels(other)).isEqualTo(1);
	}

	// ---------- 2. versão revisada ----------

	/** MUDA COM A ADR-0011. A confirmação antiga leva para a rota a versão mais nova, que aquela pessoa não viu. */
	@Test
	void staleConfirmationCommitsAVersionTheDriverDidNotReview() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		Response reviewed = read(token, batch);
		long version = version(batch);
		assertThat(reviewed.<Integer>at("$.stats.stops")).isEqualTo(2);

		assertThat(separate(batch, 3, version).status()).isEqualTo(200); // outro aparelho
		assertThat(read(token, batch).<Boolean>at("$.readyToCommit")).isTrue();
		assertThat(version(batch)).isEqualTo(version + 1);

		Response committed = commit(token, route, batch); // quem confirma ainda vê 2 paradas
		assertThat(committed.status()).isEqualTo(200);
		assertThat(committed.<Integer>at("$.stopsCreated")).as("revisou 2 paradas, entraram 3").isEqualTo(3);
		assertThat(List.of(stops(route), parcels(route))).containsExactly(3, 4);
		// O que ficou gravado mostra só a versão final: nem a revisada, nem a tentativa.
		assertThat(version(batch)).isEqualTo(version + 2);
		assertThat(jdbc.queryForMap("select * from import_batch where id = ?::uuid", batch).keySet())
			.noneMatch(column -> column.contains("attempt") || column.contains("reviewed") || column.contains("idempotency"));
	}

	/** Controle: se a confirmação já leu V quando a edição grava V+1, o @Version a recusa e nada entra na rota. */
	@Test
	void editDuringTheTransactionMakesTheCommitFail() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		long version = version(batch);
		Gate gate = gates.arm(gates.afterRead, false);
		Future<Response> attempt = pool.submit(() -> commit(token, route, batch));
		gate.awaitArrival();
		assertThat(separate(batch, 3, version).status()).isEqualTo(200);
		gate.open();
		Response refused = attempt.get(20, TimeUnit.SECONDS);
		assertThat(List.of(refused.status(), refused.code())).containsExactly(409, "VERSION_CONFLICT");
		assertThat(read(token, batch).has("$.committedRouteId")).isFalse();
		assertThat(version(batch)).isEqualTo(version + 1);
		assertThat(parcels(route)).isZero();
	}

	// ---------- 3. controles do mesmo lote ----------

	/** Dois commits do mesmo lote em rotas diferentes, ambos com o lote lido como aberto: um só vale. */
	@Test
	void sameBatchNeverEntersTwoRoutes() throws Exception {
		String winner = newRoute(token);
		String loser = newRoute(token);
		String batch = newBatch(token, LIST);
		long version = version(batch);
		Gate first = gates.arm(gates.beforeCommit, false);
		Future<Response> a = pool.submit(() -> commit(token, winner, batch));
		first.awaitArrival();
		Gate second = gates.arm(gates.afterRead, false);
		Future<Response> b = pool.submit(() -> commit(token, loser, batch));
		second.awaitArrival();
		first.open();
		assertThat(a.get(20, TimeUnit.SECONDS).status()).isEqualTo(200);
		second.open();
		Response refused = b.get(20, TimeUnit.SECONDS);
		assertThat(List.of(refused.status(), refused.code())).containsExactly(409, "VERSION_CONFLICT");

		assertThat(read(token, batch).<String>at("$.committedRouteId")).isEqualTo(winner);
		assertThat(version(batch)).isEqualTo(version + 1);
		assertThat(List.of(stops(winner), parcels(winner), stops(loser), parcels(loser))).containsExactly(2, 4, 0, 0);
		assertThat(commit(token, winner, batch).code()).isEqualTo("IMPORT_ALREADY_COMMITTED");
	}

	/**
	 * Editar o MESMO lote na janela é seguro: a edição lê V, fica presa ao gravar o lote que a confirmação já gravou e,
	 * quando ela efetiva, perde pelo @Version. O risco é só o lote novo.
	 */
	@Test
	void editingTheSameBatchDuringTheWindowIsRefused() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		long version = version(batch);
		Gate gate = gates.arm(gates.beforeCommit, false);
		Future<Response> attempt = pool.submit(() -> commit(token, route, batch));
		gate.awaitArrival();
		CompletableFuture<Integer> editor = gates.nextEdit();
		Future<Response> edit = pool.submit(() -> separate(batch, 3, version));
		assertThat(awaitBlockedBy(editor.get(20, TimeUnit.SECONDS), gate.pid())).startsWith("update import_batch");
		assertThat(edit.isDone()).isFalse();
		gate.open();
		assertThat(attempt.get(20, TimeUnit.SECONDS).status()).isEqualTo(200);
		Response refused = edit.get(20, TimeUnit.SECONDS);
		assertThat(List.of(refused.status(), refused.code())).containsExactly(409, "VERSION_CONFLICT");
		assertThat(version(batch)).isEqualTo(version + 1);
		assertThat(List.of(stops(route), parcels(route))).containsExactly(2, 4);
		// Depois do fim da confirmação o caminho da recusa é outro: a regra do lote já usado.
		assertThat(separate(batch, 3, version + 1).code()).isEqualTo("IMPORT_ALREADY_COMMITTED");
	}

	/** Durante a janela, outra conta não vê nem usa o lote. */
	@Test
	void anotherUserSeesNothingDuringTheWindow() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		String intruder = TestUsers.newUserToken(mvc);
		String theirs = newRoute(intruder);
		Gate gate = gates.arm(gates.beforeCommit, false);
		Future<Response> attempt = pool.submit(() -> commit(token, route, batch));
		gate.awaitArrival();
		assertThat(read(intruder, batch).status()).isEqualTo(404);
		assertThat(commit(intruder, theirs, batch).status()).isEqualTo(404);
		gate.open();
		assertThat(attempt.get(20, TimeUnit.SECONDS).status()).isEqualTo(200);
		assertThat(parcels(route)).isEqualTo(4);
	}

	// ---------- 4. viabilidade da ADR-0011 (SQL só de teste, no lugar da operação de recuperação) ----------

	/** Travar a linha do lote espera a tentativa em curso e devolve o resultado já efetivado, nunca o intermediário. */
	@Test
	void lockingTheBatchRowWaitsForTheAttemptInProgress() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		long version = version(batch);
		Gate gate = gates.arm(gates.beforeCommit, false);
		Future<Response> attempt = pool.submit(() -> commit(token, route, batch));
		gate.awaitArrival();
		// Com limite de espera, a recuperação responde "ainda não sei" e não libera nada.
		assertRowLocked(() -> recover(batch, version, "200ms"));
		CompletableFuture<Integer> recoverer = new CompletableFuture<>();
		Future<Recovered> recovery = pool.submit(() -> recover(batch, version, "15s", recoverer));
		assertThat(awaitBlockedBy(recoverer.get(20, TimeUnit.SECONDS), gate.pid())).endsWith("for update");
		assertThat(recovery.isDone()).isFalse();
		gate.open();
		assertThat(attempt.get(20, TimeUnit.SECONDS).status()).isEqualTo(200);
		assertThat(recovery.get(20, TimeUnit.SECONDS))
			.isEqualTo(new Recovered(Outcome.COMMITTED, UUID.fromString(route), version + 1));
		assertThat(version(batch)).as("a recuperação não alterou o lote usado").isEqualTo(version + 1);
	}

	/** Avançar a versão derruba a tentativa que já leu o lote e ainda não gravou. */
	@Test
	void advancingTheVersionDefeatsAnAttemptThatAlreadyReadTheBatch() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		long version = version(batch);
		Gate gate = gates.arm(gates.afterRead, false);
		Future<Response> attempt = pool.submit(() -> commit(token, route, batch));
		gate.awaitArrival();
		assertThat(recover(batch, version, "15s")).isEqualTo(new Recovered(Outcome.NOT_APPLIED, null, version + 1));
		gate.open();
		assertThat(attempt.get(20, TimeUnit.SECONDS).code()).isEqualTo("VERSION_CONFLICT");
		assertThat(parcels(route)).isZero();
	}

	/**
	 * A resposta da recuperação se perdeu e ela é repetida com o mesmo V: V+1 é preservada, e uma confirmação que já leu
	 * V+1 não é derrubada pela repetição.
	 */
	@Test
	void repeatingTheRecoveryPreservesTheNewerVersion() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		long version = version(batch);
		Recovered notApplied = new Recovered(Outcome.NOT_APPLIED, null, version + 1);
		assertThat(recover(batch, version, "15s")).isEqualTo(notApplied);
		assertThat(recover(batch, version, "15s")).isEqualTo(notApplied);
		assertThat(version(batch)).isEqualTo(version + 1);

		Gate gate = gates.arm(gates.afterRead, false);
		Future<Response> reviewedAgain = pool.submit(() -> commit(token, route, batch));
		gate.awaitArrival();
		assertThat(recover(batch, version, "15s")).isEqualTo(notApplied);
		gate.open();
		assertThat(reviewedAgain.get(20, TimeUnit.SECONDS).status()).isEqualTo(200);
		assertThat(parcels(route)).isEqualTo(4);
		assertThat(recover(batch, version, "15s"))
			.isEqualTo(new Recovered(Outcome.COMMITTED, UUID.fromString(route), version + 2));
	}

	/** Versão que o lote ainda não teve: recusada, e nada muda no lote. */
	@Test
	void recoveryWithAFutureVersionIsRefusedWithoutMutation() throws Exception {
		String batch = newBatch(token, LIST);
		long version = version(batch);
		String before = read(token, batch).body();
		Map<String, Object> row = jdbc.queryForMap("select * from import_batch where id = ?::uuid", batch);
		assertThat(recover(batch, version + 1, "15s")).isEqualTo(new Recovered(Outcome.VERSION_CONFLICT, null, version));
		assertThat(jdbc.queryForMap("select * from import_batch where id = ?::uuid", batch)).isEqualTo(row);
		assertThat(read(token, batch).body()).isEqualTo(before);
	}

	/**
	 * MUDA COM A ADR-0011. Avançar a versão não basta hoje: a tentativa que ainda não chegou não diz que versão a pessoa
	 * revisou e é aceita. A revisão de linha, que já envia a versão, é recusada no mesmo cenário.
	 */
	@Test
	void advancingTheVersionDoesNotStopARequestWithoutTheReviewedVersion() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		long version = version(batch);
		assertThat(recover(batch, version, "15s").outcome()).isEqualTo(Outcome.NOT_APPLIED);
		assertThat(separate(batch, 3, version).code()).isEqualTo("VERSION_CONFLICT");
		assertThat(commit(token, route, batch).status()).isEqualTo(200);
		assertThat(parcels(route)).isEqualTo(4);
	}

	enum Outcome {

		COMMITTED, NOT_APPLIED, VERSION_CONFLICT

	}

	record Recovered(Outcome outcome, UUID committedRouteId, long version) {
	}

	private Recovered recover(String batch, long reviewed, String lockTimeout) {
		return recover(batch, reviewed, lockTimeout, new CompletableFuture<>());
	}

	/**
	 * Ensaio da recuperação em SQL (não é a operação da ADR-0011): trava o lote; se está numa rota, informa; se está
	 * aberto e ainda na versão revisada, avança a versão. {@code pid} recebe a conexão antes da disputa pela trava.
	 */
	private Recovered recover(String batch, long reviewed, String lockTimeout, CompletableFuture<Integer> pid) {
		return new TransactionTemplate(transactions).execute(tx -> {
			jdbc.queryForObject("select set_config('lock_timeout', ?, true)", String.class, lockTimeout);
			pid.complete(jdbc.queryForObject(PID, Integer.class));
			Map<String, Object> row = jdbc
				.queryForMap("select committed_route_id, version from import_batch where id = ?::uuid for update", batch);
			UUID route = (UUID) row.get("committed_route_id");
			long current = ((Number) row.get("version")).longValue();
			if (route != null) {
				return new Recovered(Outcome.COMMITTED, route, current);
			}
			if (reviewed > current) {
				return new Recovered(Outcome.VERSION_CONFLICT, null, current);
			}
			int advanced = jdbc.update("""
					update import_batch set version = version + 1
					where id = ?::uuid and committed_route_id is null and version = ?""", batch, reviewed);
			return new Recovered(Outcome.NOT_APPLIED, null, current + advanced);
		});
	}

	// ---------- apoio ----------

	/** {@code 55P03} (lock_not_available): outra transação segura a linha. */
	private static void assertRowLocked(org.assertj.core.api.ThrowableAssert.ThrowingCallable query) {
		assertThatThrownBy(query).rootCause()
			.isInstanceOfSatisfying(java.sql.SQLException.class, ex -> assertThat(ex.getSQLState()).isEqualTo("55P03"));
	}

	static final String PID = "select pg_backend_pid()";

	/**
	 * Espera o PostgreSQL informar que a conexão {@code waiting} está parada numa trava que {@code holder} segura e devolve
	 * o comando parado. É a prova de que as duas transações se encontraram; o prazo só limita a falha do teste.
	 */
	private String awaitBlockedBy(int waiting, int holder) {
		assertThat(waiting).as("conexões diferentes").isNotEqualTo(holder);
		long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(20);
		while (System.nanoTime() < deadline) {
			List<String> blocked = jdbc.queryForList("""
					select query from pg_stat_activity
					where pid = ? and wait_event_type = 'Lock' and ? = any(pg_blocking_pids(pid))""", String.class, waiting,
					holder);
			if (!blocked.isEmpty()) {
				return blocked.getFirst();
			}
			Thread.onSpinWait();
		}
		throw new AssertionError("a conexão " + waiting + " não chegou a esperar pela conexão " + holder);
	}

	/** Para uma requisição num ponto conhecido até o teste mandar seguir. */
	static final class Gate {

		private final CountDownLatch arrived = new CountDownLatch(1);

		private final CountDownLatch opened = new CountDownLatch(1);

		private final boolean fails;

		private volatile int pid;

		Gate(boolean fails) {
			this.fails = fails;
		}

		void awaitArrival() throws InterruptedException {
			assertThat(this.arrived.await(20, TimeUnit.SECONDS)).as("a requisição chegou ao portão").isTrue();
		}

		/** Conexão da transação parada no portão. */
		int pid() {
			return this.pid;
		}

		void open() {
			this.opened.countDown();
		}

		private void hold(int backend) {
			this.pid = backend;
			this.arrived.countDown();
			try {
				if (!this.opened.await(30, TimeUnit.SECONDS)) {
					throw new IllegalStateException("portão não foi aberto");
				}
			}
			catch (InterruptedException ex) {
				Thread.currentThread().interrupt();
				throw new IllegalStateException(ex);
			}
			if (this.fails) {
				throw new IllegalStateException("falha simulada no commit");
			}
		}

	}

	@TestConfiguration(proxyBeanMethods = false)
	static class Gates {

		final AtomicReference<Gate> afterRead = new AtomicReference<>();

		final AtomicReference<Gate> beforeCommit = new AtomicReference<>();

		private final AtomicReference<CompletableFuture<Integer>> edit = new AtomicReference<>();

		private final ObjectProvider<JdbcTemplate> jdbc;

		Gates(ObjectProvider<JdbcTemplate> jdbc) {
			this.jdbc = jdbc;
		}

		private final java.util.Queue<Gate> armed = new java.util.concurrent.ConcurrentLinkedQueue<>();

		/** Vale para a próxima confirmação que passar pelo ponto; as seguintes passam direto. */
		Gate arm(AtomicReference<Gate> point, boolean fails) {
			Gate gate = new Gate(fails);
			this.armed.add(gate);
			point.set(gate);
			return gate;
		}

		/** Conexão da próxima revisão de linha, conhecida assim que a transação dela começa. */
		CompletableFuture<Integer> nextEdit() {
			CompletableFuture<Integer> pid = new CompletableFuture<>();
			this.edit.set(pid);
			return pid;
		}

		/** Dentro de uma transação, o JdbcTemplate usa a conexão dela. */
		private int backendPid() {
			return this.jdbc.getObject().queryForObject(PID, Integer.class);
		}

		void pass(AtomicReference<Gate> point) {
			Gate gate = point.getAndSet(null);
			if (gate != null) {
				gate.hold(backendPid());
			}
		}

		void openAll() {
			this.afterRead.set(null);
			this.beforeCommit.set(null);
			this.edit.set(null);
			this.armed.forEach(Gate::open);
			this.armed.clear();
		}

		/** Depois do flush do serviço e antes do COMMIT no banco, só na transação da confirmação. */
		@Bean
		TransactionExecutionListener commitGate() {
			return new TransactionExecutionListener() {
				@Override
				public void afterBegin(TransactionExecution transaction, Throwable failure) {
					if (failure == null && transaction.getTransactionName().endsWith("ImportService.resolveLine")) {
						CompletableFuture<Integer> pid = Gates.this.edit.getAndSet(null);
						if (pid != null) {
							pid.complete(backendPid());
						}
					}
				}

				@Override
				public void beforeCommit(TransactionExecution transaction) {
					if (transaction.getTransactionName().endsWith("RouteService.commitImport")) {
						pass(Gates.this.beforeCommit);
					}
				}
			};
		}

	}

	record Response(int status, String body) {

		<T> T at(String path) {
			return JsonPath.read(this.body, path);
		}

		String code() {
			return at("$.code");
		}

		boolean has(String path) {
			Map<String, Object> root = JsonPath.read(this.body, "$");
			return root.get(path.substring(2)) != null;
		}

	}

	private Response perform(String accessToken, MockHttpServletRequestBuilder request) throws Exception {
		var response = this.mvc.perform(request.header("Authorization", bearer(accessToken))).andReturn().getResponse();
		return new Response(response.getStatus(), response.getContentAsString(java.nio.charset.StandardCharsets.UTF_8));
	}

	private Response send(String accessToken, MockHttpServletRequestBuilder request, Map<String, ?> body) throws Exception {
		return perform(accessToken, request.contentType(MediaType.APPLICATION_JSON).content(this.json.writeValueAsString(body)));
	}

	private String newRoute(String accessToken) throws Exception {
		return send(accessToken, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-24")).at("$.id");
	}

	private String newBatch(String accessToken, String text) throws Exception {
		Response created = send(accessToken, post("/api/v1/imports"), Map.of("source", "PASTE", "text", text));
		assertThat(created.<Boolean>at("$.readyToCommit")).isTrue();
		return created.at("$.id");
	}

	private Response read(String accessToken, String batch) throws Exception {
		return perform(accessToken, get("/api/v1/imports/" + batch));
	}

	private Response commit(String accessToken, String route, String batch) throws Exception {
		return perform(accessToken, post("/api/v1/routes/" + route + "/imports/" + batch + "/commit"));
	}

	private Response separate(String batch, int lineNo, long version) throws Exception {
		return send(this.token, put("/api/v1/imports/" + batch + "/lines/" + lineNo),
				Map.of("resolution", "PENDING", "standalone", true, "version", version));
	}

	private long version(String batch) {
		return this.jdbc.queryForObject("select version from import_batch where id = ?::uuid", Long.class, batch);
	}

	private int stops(String route) throws Exception {
		return perform(this.token, get("/api/v1/routes/" + route)).at("$.progress.stops");
	}

	private int parcels(String route) throws Exception {
		return perform(this.token, get("/api/v1/routes/" + route)).at("$.progress.parcels");
	}

}
