package br.dev.deliveryintelligence.platform.logging;

import ch.qos.logback.classic.spi.IThrowableProxy;

import org.springframework.boot.logging.logback.ExtendedWhitespaceThrowableProxyConverter;

/** {@code %maskedEx}: stack trace do Spring Boot (%wEx) com as mensagens das exceções mascaradas. */
public class MaskingThrowableConverter extends ExtendedWhitespaceThrowableProxyConverter {

	@Override
	protected String throwableProxyToString(IThrowableProxy tp) {
		return LogMasker.mask(super.throwableProxyToString(tp));
	}

}
