package br.dev.deliveryintelligence.addresses;

import java.time.Duration;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

/**
 * API pública do módulo para a resolução geográfica das linhas importadas (CTO REVIEW 005, Missões 2 e 3). Quem
 * geocodifica é o módulo {@code geocoding}; aqui ficam o estado, os candidatos, a escolha do usuário e a memória
 * privada. Todas as operações de usuário recebem o dono (linha/lote alheio = 404).
 */
public interface ImportGeocoding {

	/**
	 * Reivindica até {@code max} linhas pendentes (de lotes ainda não usados) para geocodificar, atomicamente
	 * ({@code FOR UPDATE SKIP LOCKED}: duas instâncias nunca pegam a mesma). Linhas em processamento há mais de
	 * {@code staleAfter} (worker caiu) voltam a ser elegíveis. Uso interno do worker.
	 */
	List<PendingLine> claim(int max, Duration staleAfter, int maxAttempts);

	/** Grava o resultado. Ignorado (false) se o endereço mudou depois da reivindicação. Uso interno do worker. */
	boolean record(UUID lineId, String inputKey, Outcome outcome);

	/** Base indisponível: a linha volta à fila com o código do erro. Uso interno do worker. */
	boolean retryLater(UUID lineId, String inputKey, String errorCode);

	/** Ponto da memória privada do usuário para este endereço, se houver (e conta o uso). Uso interno do worker. */
	Optional<Remembered> remembered(UUID userId, String addressKey);

	/** Grava a localização vinda da memória. Ignorado (false) se o endereço mudou. Uso interno do worker. */
	boolean recordMemory(UUID lineId, String inputKey, Remembered memory);

	/** Garante que a linha existe e é do usuário (404 caso contrário), ANTES de qualquer outra validação. */
	void requireLine(UUID userId, UUID batchId, int lineNo);

	/** Candidato já apresentado ao usuário (para validar o acesso viário antes de escolher). */
	CandidatePoint candidate(UUID userId, UUID batchId, int lineNo, int rank);

	/** Escolha explícita de um candidato. {@code remember} grava na memória privada. */
	LineLocation selectCandidate(UUID userId, UUID batchId, int lineNo, int rank, Double snapM, boolean remember,
			Long expectedVersion);

	/** Pino manual já validado (cobertura e acesso viário). {@code remember} grava na memória privada. */
	LineLocation pin(UUID userId, UUID batchId, int lineNo, double lat, double lng, String entrance, Double snapM,
			boolean remember, Long expectedVersion);

	/** Linha reivindicada: endereço a geocodificar. Contém dado pessoal: nunca logar. */
	record PendingLine(UUID lineId, UUID userId, String inputKey, String addressKey, String street, String number,
			String complement, String district, String city, String state, String postalCode) {

		@Override
		public String toString() {
			return "PendingLine[" + lineId + "]";
		}
	}

	enum Status {

		LOCATED, NEEDS_REVIEW, AMBIGUOUS, NOT_FOUND, OUT_OF_COVERAGE

	}

	/** @param reasons motivos no nível da linha (ex.: {@code SNAP_FAR}) além dos de cada candidato */
	record Outcome(Status status, List<Candidate> candidates, String provider, String dataset, Double snapM,
			List<String> reasons) {
	}

	record Candidate(double lat, double lng, String precision, double confidence, String matchedStreet,
			Integer matchedNumber, String postalCode, String locality, List<String> reasons, String provider) {
	}

	record Remembered(double lat, double lng, String entrance) {

		@Override
		public String toString() {
			return "Remembered[***]";
		}
	}

	record CandidatePoint(double lat, double lng) {

		@Override
		public String toString() {
			return "CandidatePoint[***]";
		}
	}

	/** Estado geográfico da linha depois da operação. */
	record LineLocation(int lineNo, String geoStatus, String source, String precision, Double snapM,
			boolean remembered, Long batchVersion) {
	}

}
