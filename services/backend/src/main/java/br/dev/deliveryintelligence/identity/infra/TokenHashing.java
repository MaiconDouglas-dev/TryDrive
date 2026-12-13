package br.dev.deliveryintelligence.identity.infra;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.HexFormat;

/** Geração de segredos aleatórios e hash SHA-256 (tokens opacos e chaves de limitação). */
public final class TokenHashing {

	private static final SecureRandom RANDOM = new SecureRandom();

	/** 32 bytes aleatórios em base64url sem padding = 43 caracteres. */
	public static final int OPAQUE_TOKEN_LENGTH = 43;

	private TokenHashing() {
	}

	public static String newOpaqueToken() {
		byte[] bytes = new byte[32];
		RANDOM.nextBytes(bytes);
		return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
	}

	public static boolean looksLikeOpaqueToken(String value) {
		return value != null && value.length() == OPAQUE_TOKEN_LENGTH && value.matches("[A-Za-z0-9_-]+");
	}

	public static String sha256Hex(String value) {
		try {
			byte[] digest = MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
			return HexFormat.of().formatHex(digest);
		}
		catch (NoSuchAlgorithmException ex) {
			throw new IllegalStateException(ex);
		}
	}

}
