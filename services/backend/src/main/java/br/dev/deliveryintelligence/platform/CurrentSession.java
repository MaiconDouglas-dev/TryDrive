package br.dev.deliveryintelligence.platform;

import java.util.UUID;

/**
 * Usuário e sessão (aparelho) da requisição, a partir do access token ({@code sub} e {@code sid}). Para operações
 * que agem sobre a sessão atual (listar aparelhos, encerrar os demais, autenticação recente).
 */
public record CurrentSession(UUID userId, UUID sessionId) {
}
