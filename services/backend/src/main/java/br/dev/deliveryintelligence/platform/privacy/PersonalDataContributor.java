package br.dev.deliveryintelligence.platform.privacy;

import java.util.Map;
import java.util.UUID;

/**
 * Cada módulo exporta os dados do titular que ele guarda (CTO REVIEW 010, M9), sem o módulo identity conhecer as
 * tabelas dos outros. Regras para quem implementa:
 * <ul>
 * <li>só dados do próprio titular ({@code userId}); nada de outros usuários;</li>
 * <li>nunca senhas, hashes, tokens, segredos ou credenciais de provedores;</li>
 * <li>dados pessoais de terceiros (destinatários: endereços, nomes, complementos, posições na casa deles) entram
 * só como contagem em {@link Section#thirdPartyCounts()} — decisão de produto/jurídica pendente para ir além.</li>
 * </ul>
 */
public interface PersonalDataContributor {

	Section export(UUID userId);

	/**
	 * @param name nome estável da seção no arquivo (ex.: {@code vehicles})
	 * @param data dados do titular (serializados como JSON)
	 * @param thirdPartyCounts quantidades de registros com dados de terceiros que ficaram de fora
	 */
	record Section(String name, Object data, Map<String, Long> thirdPartyCounts) {

		public static Section of(String name, Object data) {
			return new Section(name, data, Map.of());
		}

	}

}
