package br.dev.deliveryintelligence.identity.infra;

import java.time.Duration;
import java.util.List;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Login com Google e Apple (prefixo {@code di.identity.federated}). Um provedor só fica ativo com pelo menos um
 * client ID (audiência) configurado; sem isso o endpoint responde 503 e o app esconde o botão. Emissor e endereço das
 * chaves públicas (JWKS) são fixos no código — não há configuração que faça o servidor aceitar outro emissor.
 *
 * @param google audiências aceitas: o client ID "Web" do Google usado como {@code serverClientId} no app
 * @param apple audiências aceitas: o bundle ID do app iOS (e o Services ID, se houver fluxo web)
 * @param nonceTtl validade do nonce emitido pelo servidor
 */
@ConfigurationProperties("di.identity.federated")
public record FederatedProperties(@DefaultValue Provider google, @DefaultValue Provider apple,
		@DefaultValue("10m") Duration nonceTtl) {

	public record Provider(@DefaultValue List<String> audiences) {

		public boolean enabled() {
			return audiences != null && audiences.stream().anyMatch(a -> a != null && !a.isBlank());
		}

	}

}
