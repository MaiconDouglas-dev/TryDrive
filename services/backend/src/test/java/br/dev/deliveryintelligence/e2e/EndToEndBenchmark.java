package br.dev.deliveryintelligence.e2e;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import java.lang.management.ManagementFactory;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import com.jayway.jsonpath.JsonPath;

import br.dev.deliveryintelligence.TestCommits;
import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.geocoding.application.ImportGeocodingWorker;
import br.dev.deliveryintelligence.routes.planning.OptimizationWorker;

/**
 * Ponta a ponta REAL (CTO REVIEW 005, Missão 10 / ciclo 2.5.6): PostgreSQL de desenvolvimento com o CNEFE de São Paulo +
 * Campinas carregado, OSRM local (recorte SP + Campinas) e OR-Tools. Fluxo completo pela API: importação → geocodificação
 * → revisão → agrupamento → commit → otimização (OSRM + OR-Tools + validador + geometria) → aplicação → execução de
 * parte das entregas → reotimização → aplicação.
 *
 * <p>Endereços: números REAIS da base pública do CNEFE (sem dado de destinatário), com ruído controlado: erros de digitação,
 * número inexistente, encomenda repetida no mesmo imóvel e uma linha fora da cobertura. A revisão "do usuário" é simulada
 * de forma determinística (escolhe o 1º candidato; ignora não encontrados/fora da cobertura; confirma grupos) e
 * CONTADA como revisão manual. Usuário de teste com plano PRO concedido por SQL (100/200 paradas), sem mexer no FREE.
 *
 * <p>Sob demanda: {@code ./mvnw test -Dtest=EndToEndBenchmark -De2e=true}. Grava target/end-to-end-benchmark.md.
 */
@EnabledIfSystemProperty(named = "e2e", matches = "true")
@SpringBootTest(properties = { "spring.datasource.url=jdbc:postgresql://127.0.0.1:5433/delivery_intelligence",
		"spring.datasource.username=di_app", "spring.datasource.password=change-me-local-only",
		"di.routing.osrm.base-url=http://127.0.0.1:5000", "di.imports.location.required=true",
		"di.identity.rate-limit.requests-per-ip=1000000", "di.imports.max-open-batches-per-user=1000" })
@AutoConfigureMockMvc
class EndToEndBenchmark {

	static final int[] SIZES = { 10, 20, 50, 100, 200 };

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	ImportGeocodingWorker geocoding;

	@Autowired
	OptimizationWorker optimizer;

	record Row(int n, int lines, int located, int review, int ignored, int stops, int parcelsIn, int parcelsKept,
			long importMs, long geocodeMs, long reviewMs, long commitMs, long queueMs, long matrixMs, long optimizeMs,
			long geometryMs, long optimizationTotalMs, long applyMs, long reoptTotalMs, long endToEndMs, String quality,
			String strategy, double km, double hours, Double savedKmPct, Double savedDurationPct, String reoptQuality,
			int completed, long rssMb, double cpuS) {
	}

	@Test
	void run() throws Exception {
		List<Row> rows = new ArrayList<>();
		for (int n : SIZES) {
			rows.add(scenario(n));
		}
		StringBuilder out = new StringBuilder("# Benchmark ponta a ponta — dados reais do CNEFE + OSRM real + OR-Tools\n\n")
			.append("Gerado em ").append(java.time.LocalDate.now()).append(". Máquina: ").append(System.getProperty("os.arch"))
			.append(", ").append(Runtime.getRuntime().availableProcessors()).append(" CPUs, Java ")
			.append(System.getProperty("java.version")).append(". Endereços: números reais da base pública do CNEFE ")
			.append("(Pinheiros, São Paulo) com ruído controlado. Durações do OSRM sem trânsito real.\n\n")
			.append("| Endereços | Linhas | Localizadas automático | Revisão manual | Ignoradas | Paradas | Encomendas (entrada → na rota) ")
			.append("| Importar (ms) | Geocodificar (ms) | Revisar (ms) | Commit (ms) | Fila (ms) | Matriz OSRM (ms) | OR-Tools (ms) ")
			.append("| Geometria (ms) | Otimização total (ms) | Aplicar (ms) | Reotimização total (ms) | Ponta a ponta (ms) ")
			.append("| Qualidade | Estratégia | km | h | Economia km × ordem da lista | Economia tempo × lista | Reotim. | Concluídas antes ")
			.append("| RSS (MB) | CPU (s) |\n")
			.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n");
		for (Row r : rows) {
			out.append(String.format(Locale.ROOT,
					"| %d | %d | %d | %d | %d | %d | %d → %d | %d | %d | %d | %d | %d | %d | %d | %d | %d | %d | %d | %d | %s | %s | %.1f | %.2f | %s | %s | %s | %d | %d | %.1f |%n",
					r.n(), r.lines(), r.located(), r.review(), r.ignored(), r.stops(), r.parcelsIn(), r.parcelsKept(),
					r.importMs(), r.geocodeMs(), r.reviewMs(), r.commitMs(), r.queueMs(), r.matrixMs(), r.optimizeMs(),
					r.geometryMs(), r.optimizationTotalMs(), r.applyMs(), r.reoptTotalMs(), r.endToEndMs(), r.quality(),
					r.strategy(), r.km(), r.hours(), pct(r.savedKmPct()), pct(r.savedDurationPct()), r.reoptQuality(),
					r.completed(), r.rssMb(), r.cpuS()));
		}
		Files.writeString(Path.of("target", "end-to-end-benchmark.md"), out.toString());
		System.out.print(out);
	}

	Row scenario(int n) throws Exception {
		var os = (com.sun.management.OperatingSystemMXBean) ManagementFactory.getOperatingSystemMXBean();
		long cpu0 = os.getProcessCpuTime();
		long t0 = System.nanoTime();
		String token = TestUsers.newUserToken(mvc);
		String userId = JsonPath.read(new String(Base64.getUrlDecoder().decode(token.split("\\.")[1]), StandardCharsets.UTF_8),
				"$.sub");
		jdbc.update("""
				INSERT INTO subscription (id, user_id, plan_code, status, starts_at, source, created_at, version)
				VALUES (gen_random_uuid(), CAST(? AS uuid), 'PRO', 'ACTIVE', now() - interval '1 day', 'MANUAL', now(), 0)""",
				userId);

		List<String> lines = addressLines(n);
		long s = System.nanoTime();
		String batch = JsonPath.read(body(call(token, "POST", "/api/v1/imports",
				"{\"source\":\"PASTE\",\"text\":\"" + String.join("\\n", lines).replace("\"", "") + "\"}")), "$.id");
		long importMs = ms(s);

		s = System.nanoTime();
		geocoding.drain();
		long geocodeMs = ms(s);
		String b = body(call(token, "GET", "/api/v1/imports/" + batch, null));
		int located = JsonPath.<List<?>>read(b, "$.lines[?(@.geo.status == 'LOCATED')]").size();

		// revisão simulada (determinística), contada como manual
		s = System.nanoTime();
		int review = 0;
		int ignored = 0;
		List<Map<String, Object>> ls = JsonPath.read(b, "$.lines[*]");
		for (Map<String, Object> l : ls) {
			int lineNo = (Integer) l.get("lineNo");
			@SuppressWarnings("unchecked")
			Map<String, Object> geo = (Map<String, Object>) l.get("geo");
			String st = (String) geo.get("status");
			if (st.equals("NEEDS_REVIEW") || st.equals("AMBIGUOUS")) {
				int code = call(token, "PUT", "/api/v1/imports/" + batch + "/lines/" + lineNo + "/location",
						"{\"candidateRank\":0}").andReturn().getResponse().getStatus();
				if (code == 200) {
					review++;
					continue;
				}
				st = "NOT_FOUND"; // candidato sem acesso viário: ignora
			}
			if (st.equals("NOT_FOUND") || st.equals("OUT_OF_COVERAGE")) {
				call(token, "PUT", "/api/v1/imports/" + batch + "/lines/" + lineNo, "{\"resolution\":\"IGNORED\"}");
				ignored++;
			}
		}
		b = body(call(token, "GET", "/api/v1/imports/" + batch, null));
		for (Integer lineNo : JsonPath.<List<Integer>>read(b, "$.lines[?(@.status == 'NEEDS_REVIEW')].lineNo")) {
			call(token, "PUT", "/api/v1/imports/" + batch + "/lines/" + lineNo, "{\"resolution\":\"ACCEPTED\"}");
		}
		b = body(call(token, "GET", "/api/v1/imports/" + batch, null));
		List<List<Integer>> toConfirm = JsonPath.read(b, "$.stopGroups[?(@.basis == 'NEEDS_CONFIRMATION')].lineNos");
		for (List<Integer> group : toConfirm) {
			for (Integer lineNo : group) {
				call(token, "PUT", "/api/v1/imports/" + batch + "/lines/" + lineNo,
						"{\"resolution\":\"ACCEPTED\",\"confirmGroup\":true}");
			}
		}
		long reviewMs = ms(s);
		b = body(call(token, "GET", "/api/v1/imports/" + batch, null));
		assertThat(JsonPath.<List<String>>read(b, "$.blockers")).as("bloqueios depois da revisão").isEmpty();
		int parcelsIn = lines.size() - ignored;

		s = System.nanoTime();
		String route = JsonPath.read(body(call(token, "POST", "/api/v1/routes",
				"{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-23.5650,\"lng\":-46.6950,\"label\":\"Base\"},\"endMode\":\"RETURN_TO_START\"}")),
				"$.id");
		String committed = body(TestCommits.commit(mvc, token, route, batch));
		long commitMs = ms(s);
		int stops = JsonPath.read(committed, "$.stopsCreated");
		int parcelsKept = JsonPath.read(committed, "$.parcelsCreated");

		// otimização
		s = System.nanoTime();
		String run = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations",
				"{\"objective\":\"DURATION\",\"departureTime\":\"08:00\"}")), "$.id");
		assertThat(optimizer.processNext()).isTrue();
		String done = body(call(token, "GET", "/api/v1/routes/" + route + "/optimizations/" + run, null));
		long optimizationTotalMs = ms(s);
		assertThat(JsonPath.<String>read(done, "$.status")).isEqualTo("SUCCEEDED");
		s = System.nanoTime();
		String applied = body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + run + "/apply", null));
		long applyMs = ms(s);
		assertThat(new HashSet<>(JsonPath.<List<String>>read(applied, "$.stops[*].id"))).hasSize(stops);

		// execução: conclui ~30% das paradas na ordem aplicada, depois reotimiza da última posição
		List<Map<String, Object>> appliedStops = JsonPath.read(applied, "$.stops[*]");
		int k = Math.max(1, stops * 3 / 10);
		Map<String, Object> last = null;
		for (int i = 0; i < k; i++) {
			Map<String, Object> st = appliedStops.get(i);
			@SuppressWarnings("unchecked")
			List<Map<String, Object>> parcels = (List<Map<String, Object>>) st.get("parcels");
			for (Map<String, Object> p : parcels) {
				for (String to : new String[] { "EN_ROUTE", "AT_STOP", "DELIVERED" }) {
					call(token, "POST", "/api/v1/parcels/" + p.get("id") + "/transitions", "{\"to\":\"" + to + "\"}");
				}
			}
			last = st;
		}
		@SuppressWarnings("unchecked")
		Map<String, Object> loc = (Map<String, Object>) last.get("location");
		s = System.nanoTime();
		String reRun = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations",
				"{\"kind\":\"REOPTIMIZE\",\"objective\":\"DURATION\",\"departureTime\":\"10:00\",\"currentPosition\":{\"lat\":"
						+ loc.get("lat") + ",\"lng\":" + loc.get("lng") + "}}")), "$.id");
		assertThat(optimizer.processNext()).isTrue();
		String reDone = body(call(token, "GET", "/api/v1/routes/" + route + "/optimizations/" + reRun, null));
		assertThat(JsonPath.<String>read(reDone, "$.status")).isEqualTo("SUCCEEDED");
		assertThat(JsonPath.<List<String>>read(reDone, "$.proposal.completedInOrder")).hasSize(k);
		String reApplied = body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + reRun + "/apply", null));
		long reoptTotalMs = ms(s);
		assertThat(JsonPath.<String>read(reApplied, "$.currentVersion.kind")).isEqualTo("REOPTIMIZED");
		assertThat(JsonPath.<Integer>read(reApplied, "$.progress.parcels")).isEqualTo(parcelsKept);

		long rss = rssMb();
		return new Row(n, lines.size(), located, review, ignored, stops, parcelsIn, parcelsKept, importMs, geocodeMs,
				reviewMs, commitMs, num(done, "$.proposal.timings.queueMs"), num(done, "$.proposal.timings.matrixMs"),
				num(done, "$.proposal.timings.optimizeMs"), num(done, "$.proposal.timings.geometryMs"),
				optimizationTotalMs, applyMs, reoptTotalMs, ms(t0), JsonPath.read(done, "$.proposal.quality"),
				JsonPath.read(done, "$.proposal.strategy"), num(done, "$.proposal.metrics.distanceM") / 1000.0,
				num(done, "$.proposal.metrics.durationS") / 3600.0,
				dbl(done, "$.proposal.explanation.physicalSavings.distancePct"),
				dbl(done, "$.proposal.explanation.physicalSavings.durationPct"), JsonPath.read(reDone, "$.proposal.quality"), k,
				rss, (os.getProcessCpuTime() - cpu0) / 1e9);
	}

	/** n linhas com números reais do CNEFE em Pinheiros + ruído controlado. */
	List<String> addressLines(int n) {
		List<Map<String, Object>> rows = jdbc.queryForList("""
				SELECT s.tipo, s.titulo, s.nome, b.numero, b.cep, b.localidade
				FROM geo.cnefe_building b JOIN geo.cnefe_street s ON s.id = b.street_id
				WHERE s.municipio = 3550308 AND b.nv_best = 1 AND b.cluster = 0 AND b.spread_m < 30
				  AND b.numero IS NOT NULL AND b.modificador = ''
				  AND ST_DWithin(b.geom, CAST(ST_SetSRID(ST_MakePoint(-46.695, -23.565), 4326) AS geography), 2500)
				ORDER BY md5(CAST(b.id AS text) || 'e2e-2026-12-15') LIMIT ?""", n);
		List<String> out = new ArrayList<>();
		for (int i = 0; i < rows.size(); i++) {
			Map<String, Object> r = rows.get(i);
			String street = title((r.get("tipo") + " " + r.get("titulo") + " " + r.get("nome")).trim().replaceAll(" +", " "));
			int number = (Integer) r.get("numero");
			if (i % 20 == 7) {
				street = typo(street); // erro de digitação
			}
			if (i % 25 == 11) {
				number += 70000; // número inexistente
			}
			String cep = (String) r.get("cep");
			out.add("#E2E%05d %s, %d, %s, São Paulo - SP, %s-%s".formatted(i + 1, street, number,
					title((String) r.get("localidade")), cep.substring(0, 5), cep.substring(5)));
		}
		// encomenda extra no mesmo imóvel da 1ª linha (vira a mesma parada)
		out.add(out.get(0).replaceFirst("#E2E00001", "#E2E99998"));
		// linha fora da cobertura
		out.add("#E2E99999 Rua Fora Da Cobertura, 100, Centro, Curitiba - PR, 80010-000");
		return out;
	}

	static String typo(String s) {
		String[] w = s.split(" ");
		for (int i = w.length - 1; i > 0; i--) {
			if (w[i].length() >= 5) {
				char[] c = w[i].toCharArray();
				char t = c[2];
				c[2] = c[3];
				c[3] = t;
				w[i] = new String(c);
				break;
			}
		}
		return String.join(" ", w);
	}

	static String title(String s) {
		StringBuilder b = new StringBuilder();
		for (String w : s.toLowerCase(Locale.ROOT).split(" ")) {
			if (!w.isEmpty()) {
				b.append(b.isEmpty() ? "" : " ").append(Character.toUpperCase(w.charAt(0))).append(w.substring(1));
			}
		}
		return b.toString();
	}

	ResultActions call(String tk, String method, String path, String body) throws Exception {
		var req = switch (method) {
			case "POST" -> post(path);
			case "PUT" -> put(path);
			default -> get(path);
		};
		req.header("Authorization", "Bearer " + tk);
		if (body != null) {
			req.contentType(MediaType.APPLICATION_JSON).content(body);
		}
		return mvc.perform(req);
	}

	static String body(ResultActions r) throws Exception {
		return r.andReturn().getResponse().getContentAsString();
	}

	static long num(String json, String path) {
		Number v = JsonPath.read(json, path);
		return v == null ? 0 : v.longValue();
	}

	static Double dbl(String json, String path) {
		Number v = JsonPath.read(json, path);
		return v == null ? null : v.doubleValue();
	}

	static String pct(Double v) {
		return v == null ? "—" : String.format(Locale.ROOT, "%.1f%%", v);
	}

	static long ms(long startNanos) {
		return (System.nanoTime() - startNanos) / 1_000_000;
	}

	static long rssMb() {
		try {
			Process p = new ProcessBuilder("ps", "-o", "rss=", "-p", Long.toString(ProcessHandle.current().pid())).start();
			String line = new String(p.getInputStream().readAllBytes()).trim();
			return Long.parseLong(line) / 1024;
		}
		catch (Exception e) {
			return -1;
		}
	}

}
