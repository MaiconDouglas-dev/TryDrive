package br.dev.deliveryintelligence.addresses;

import java.time.Duration;
import java.time.Instant;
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

	/**
	 * Grava o resultado. Ignorado (false) se o endereço mudou depois da reivindicação ou se a reivindicação
	 * {@code claimedAt} não é mais a atual (fencing contra tentativas antigas). Uso interno do worker.
	 */
	boolean record(UUID lineId, String inputKey, Instant claimedAt, Outcome outcome);

	/**
	 * Base indisponível: a linha volta à fila com o código do erro, ou vai para {@code FAILED} ao atingir
	 * {@code maxAttempts}. Uso interno do worker.
	 */
	boolean retryLater(UUID lineId, String inputKey, Instant claimedAt, String errorCode, int maxAttempts);

	/**
	 * Linhas que já passaram do limite de tentativas e não estão em processamento ativo (ex.: limite reduzido na
	 * configuração) vão para {@code FAILED}. Uso interno do worker. Devolve quantas.
	 */
	int failExhausted(int maxAttempts, Duration staleAfter);

	/** Nova tentativa pedida pelo usuário para as linhas do lote que falharam ou esperam. */
	void retryFailed(UUID userId, UUID batchId);

	/**
	 * Ponto da memória privada do usuário para este endereço, se houver (e conta o uso). {@link Remembered#doubts()}
	 * vazio = pode ser aplicado sozinho; senão é só sugestão para o usuário confirmar. Uso interno do worker.
	 */
	Optional<Remembered> remembered(UUID userId, String addressKey, String complement, boolean hasPostalCode);

	/** Grava a localização vinda da memória. Ignorado (false) se o endereço ou a reivindicação mudaram. */
	boolean recordMemory(UUID lineId, String inputKey, Instant claimedAt, Remembered memory);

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
	record PendingLine(UUID lineId, UUID userId, Instant claimedAt, String inputKey, String addressKey, String street,
			String number, String complement, String district, String city, String state, String postalCode) {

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

	/** @param doubts por que pode ser outro lugar ({@code NO_POSTAL_CODE}, {@code COMPLEMENT_DIFFERS}) */
	record Remembered(double lat, double lng, String entrance, List<String> doubts) {

		public boolean confirmed() {
			return doubts.isEmpty();
		}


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
