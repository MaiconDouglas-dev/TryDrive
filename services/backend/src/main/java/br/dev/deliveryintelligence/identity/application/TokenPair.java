package br.dev.deliveryintelligence.identity.application;

import java.time.Instant;

public record TokenPair(String accessToken, Instant accessTokenExpiresAt, String refreshToken,
		Instant refreshTokenExpiresAt) {

	@Override
	public String toString() {
		return "TokenPair[***]";
	}

}
