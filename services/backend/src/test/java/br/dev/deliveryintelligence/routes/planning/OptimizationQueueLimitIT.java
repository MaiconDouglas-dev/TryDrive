package br.dev.deliveryintelligence.routes.planning;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;

import com.jayway.jsonpath.JsonPath;

import br.dev.deliveryintelligence.FakeRoutingConfiguration;
import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.geocoding.application.ImportGeocodingWorker;

/**
 * CTO REVIEW 006, Missão 4: o teto GLOBAL da fila vale com pedidos simultâneos de usuários diferentes (antes a
 * contagem só era serializada por usuário, e N usuários ao mesmo tempo passavam do teto).
 */
@SpringBootTest(properties = { "di.imports.location.required=true", "di.identity.rate-limit.requests-per-ip=100000",
		"di.optimization.max-queued-global=2" })
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, FakeRoutingConfiguration.class })
class OptimizationQueueLimitIT {

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	ImportGeocodingWorker geocoding;

	String routeWithStops(String tk) throws Exception {
		String route = JsonPath.read(mvc.perform(post("/api/v1/routes").header("Authorization", "Bearer " + tk)
			.contentType(MediaType.APPLICATION_JSON)
			.content("{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-22.905,\"lng\":-47.065},\"endMode\":\"OPEN\"}"))
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
		String text = "#PKG0001 " + OptimizationIT.STREET + ", 1, Centro, Campinas - SP, 13000-050\\n#PKG0002 "
				+ OptimizationIT.STREET + ", 2, Centro, Campinas - SP, 13000-050";
		String batch = JsonPath.read(mvc.perform(post("/api/v1/imports").header("Authorization", "Bearer " + tk)
			.contentType(MediaType.APPLICATION_JSON).content("{\"source\":\"PASTE\",\"text\":\"" + text + "\"}"))
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
		geocoding.drain();
		mvc.perform(post("/api/v1/routes/" + route + "/imports/" + batch + "/commit").header("Authorization",
				"Bearer " + tk)).andExpect(status().isOk());
		return route;
	}

	@Test
	void globalQueueCapHoldsUnderConcurrentRequestsFromDifferentUsers() throws Exception {
		jdbc.update("DELETE FROM optimization_run");
		OptimizationIT.loadStreet(jdbc, 5);
		int users = 8;
		List<String[]> routes = new ArrayList<>();
		for (int i = 0; i < users; i++) {
			String tk = TestUsers.newUserToken(mvc);
			routes.add(new String[] { tk, routeWithStops(tk) });
		}
		CountDownLatch go = new CountDownLatch(1);
		ExecutorService pool = Executors.newFixedThreadPool(users);
		List<Future<Integer>> codes = new ArrayList<>();
		for (String[] r : routes) {
			codes.add(pool.submit(() -> {
				go.await();
				return mvc.perform(post("/api/v1/routes/" + r[1] + "/optimizations").header("Authorization",
						"Bearer " + r[0]).contentType(MediaType.APPLICATION_JSON).content("{}"))
					.andReturn().getResponse().getStatus();
			}));
		}
		go.countDown();
		List<Integer> got = new ArrayList<>();
		for (Future<Integer> f : codes) {
			got.add(f.get());
		}
		pool.shutdown();
		assertThat(got.stream().filter(c -> c == 202).count()).as(got.toString()).isEqualTo(2);
		assertThat(got.stream().filter(c -> c == 503).count()).isEqualTo(users - 2);
		assertThat(jdbc.queryForObject("SELECT count(*) FROM optimization_run WHERE status = 'QUEUED'", Integer.class))
			.isEqualTo(2);
	}

}
