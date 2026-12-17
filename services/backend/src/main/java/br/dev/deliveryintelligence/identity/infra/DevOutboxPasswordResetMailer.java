package br.dev.deliveryintelligence.identity.infra;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.UUID;

import br.dev.deliveryintelligence.identity.application.PasswordResetMailer;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;

/**
 * SOMENTE desenvolvimento: em vez de enviar e-mail, grava a mensagem como arquivo de texto numa pasta local
 * ({@code di.identity.password-reset.dev-outbox-dir}, fora do Git). Nenhum e-mail sai da máquina. Ativado por
 * {@code di.identity.password-reset.mail-adapter=dev-outbox}; o perfil prod usa {@code none}.
 */
@Component
@ConditionalOnProperty(name = "di.identity.password-reset.mail-adapter", havingValue = "dev-outbox")
class DevOutboxPasswordResetMailer implements PasswordResetMailer {

	private final Path outbox;

	DevOutboxPasswordResetMailer(IdentityProperties properties) {
		this.outbox = Path.of(properties.passwordReset().devOutboxDir());
	}

	@Override
	public void send(PasswordResetMail mail) {
		String body = """
				Para: %s
				Assunto: Redefinir sua senha

				Recebemos um pedido para redefinir a senha da sua conta.
				Abra o link no celular com o app instalado (vale até %s):
				%s

				Ou cole este código no app, em "Redefinir senha":
				%s

				Se não foi você, ignore este e-mail: sua senha continua a mesma.
				""".formatted(mail.to(), mail.expiresAt(), mail.link(), mail.token());
		try {
			Files.createDirectories(outbox);
			Files.writeString(outbox.resolve(System.currentTimeMillis() + "-" + UUID.randomUUID() + ".txt"), body,
					StandardCharsets.UTF_8);
		}
		catch (IOException ex) {
			throw new UncheckedIOException(ex);
		}
	}

}
