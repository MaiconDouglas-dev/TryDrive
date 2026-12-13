package br.dev.deliveryintelligence.platform.logging;

import ch.qos.logback.classic.pattern.MessageConverter;
import ch.qos.logback.classic.spi.ILoggingEvent;

/** {@code %maskedMsg}: a mensagem do log já com {@link LogMasker}. Registrado em logback-spring.xml. */
public class MaskingMessageConverter extends MessageConverter {

	@Override
	public String convert(ILoggingEvent event) {
		return LogMasker.mask(super.convert(event));
	}

}
