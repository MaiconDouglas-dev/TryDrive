package br.dev.deliveryintelligence.platform.logging;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class LogMaskerTest {

	@ParameterizedTest
	@CsvSource(delimiter = '|', value = {
			"login de fulano.silva+teste@example.com.br falhou | login de [EMAIL] falhou",
			"Authorization: Bearer abc.DEF-123_xyz | Authorization: Bearer [REDACTED]",
			"token eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiIxMjMifQ.c2lnbmF0dXJl recebido | token [JWT] recebido",
			"password=hunter2 senha: segredo123 | password=[REDACTED] senha: [REDACTED]",
			"{\"refreshToken\":\"abc\"} | {\"refreshToken\":\"[REDACTED]\"}",
			"Detail: Key (email)=(a@b.com) already exists. | Detail: Key (email)=([REDACTED]) already exists.",
			"CEP 13010-000 e 01.310-100 | CEP [CEP] e [CEP]",
			"CPF 123.456.789-09 CNPJ 12.345.678/0001-90 | CPF [CPF] CNPJ [CNPJ]",
			"ligar (19) 99876-5432 ou 11 3456-7890 | ligar [PHONE] ou [PHONE]",
			"refresh Vh3xq0wJ0m8nW1pYk2e5aB9cD7fG4hJ6kL8mN0pQ2rS | refresh [TOKEN]" })
	void masksSecretsAndPersonalData(String input, String expected) {
		assertThat(LogMasker.mask(input)).isEqualTo(expected);
	}

	@ParameterizedTest
	@CsvSource(delimiter = '|', value = {
			"identity.login_succeeded userId=01a2707c-3583-7463-93b8-9a8afe3b42ef",
			"routes.parcel_transition parcelId=01a2707c-50de-7201-b7d5-fe683bd37b6f from=PENDING to=EN_ROUTE",
			"Started BackendApplication in 3.21 seconds (process running for 3.9)",
			"HikariPool-1 - Start completed. version 2026-12-13" })
	void leavesOperationalLogsIntact(String line) {
		assertThat(LogMasker.mask(line)).isEqualTo(line);
	}

}
