package br.dev.deliveryintelligence.users;

import java.util.UUID;

/** API pública: preferências do perfil que outros módulos usam (ex.: tempo padrão de atendimento no otimizador). */
public interface UserDefaults {

	/** Tempo padrão por parada, em segundos (padrão do perfil quando o usuário ainda não salvou). */
	int defaultServiceTimeS(UUID userId);

}
