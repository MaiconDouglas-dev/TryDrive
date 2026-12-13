package br.dev.deliveryintelligence.platform;

import java.util.UUID;

/**
 * Usuário autenticado da requisição, resolvido a partir do access token. Declare como parâmetro de um método de
 * controller. Toda consulta a dados do usuário deve filtrar por {@link #id()} (anti-BOLA, docs/security/THREAT_MODEL.md).
 */
public record CurrentUser(UUID id) {
}
