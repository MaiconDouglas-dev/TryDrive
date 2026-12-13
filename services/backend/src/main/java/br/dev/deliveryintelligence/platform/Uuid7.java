package br.dev.deliveryintelligence.platform;

import java.nio.ByteBuffer;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.UUID;

/**
 * Gera UUID versão 7 (RFC 9562): 48 bits de timestamp em milissegundos + 74 bits aleatórios.
 * Ordenável por tempo, o que mantém índices de chave primária compactos (docs/architecture/DATA_MODEL.md).
 */
public final class Uuid7 {

	private static final SecureRandom RANDOM = new SecureRandom();

	private Uuid7() {
	}

	public static UUID next(Instant now) {
		long millis = now.toEpochMilli();
		byte[] bytes = new byte[16];
		RANDOM.nextBytes(bytes);
		for (int i = 0; i < 6; i++) {
			bytes[i] = (byte) (millis >>> (40 - 8 * i));
		}
		bytes[6] = (byte) ((bytes[6] & 0x0F) | 0x70); // versão 7
		bytes[8] = (byte) ((bytes[8] & 0x3F) | 0x80); // variante RFC
		ByteBuffer buffer = ByteBuffer.wrap(bytes);
		return new UUID(buffer.getLong(), buffer.getLong());
	}

}
