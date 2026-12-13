package br.dev.deliveryintelligence.platform.logging;

import java.util.List;
import java.util.regex.Pattern;

/**
 * Rede de segurança para logs (US-1002): troca por marcadores o que tiver forma de segredo ou dado pessoal. Não
 * substitui a regra de não logar PII (endereços em texto livre não têm forma reconhecível); cobre o que escapar,
 * como mensagens de exceção e erros do banco que ecoam valores.
 */
public final class LogMasker {

	private record Rule(Pattern pattern, String replacement) {
	}

	private static final List<Rule> RULES = List.of(
			// Detalhe de constraint do PostgreSQL: "Key (email)=(fulano@x.com) already exists"
			new Rule(Pattern.compile("(Key \\([^)]*\\)=\\()[^)]*(\\))"), "$1[REDACTED]$2"),
			new Rule(Pattern.compile("eyJ[A-Za-z0-9_-]{5,}\\.[A-Za-z0-9_-]{5,}\\.[A-Za-z0-9_-]*"), "[JWT]"),
			new Rule(Pattern.compile("(?i)\\b(bearer)\\s+[A-Za-z0-9._~+/-]+=*"), "$1 [REDACTED]"),
			new Rule(Pattern.compile(
					"(?i)\\b(password|senha|passwd|secret|token|refresh_?token|access_?token|authorization|private_?key)(\"?\\s*[:=]\\s*\"?)(?!bearer\\b|\\[)[^\\s\",;&}]+"),
					"$1$2[REDACTED]"),
			new Rule(Pattern.compile("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"), "[EMAIL]"),
			new Rule(Pattern.compile("\\b\\d{2}\\.\\d{3}\\.\\d{3}/\\d{4}-\\d{2}\\b"), "[CNPJ]"),
			new Rule(Pattern.compile("\\b\\d{3}\\.\\d{3}\\.\\d{3}-\\d{2}\\b"), "[CPF]"),
			new Rule(Pattern.compile("(\\(\\d{2}\\)\\s?|\\b\\d{2}\\s)9?\\d{4}-\\d{4}\\b"), "[PHONE]"),
			new Rule(Pattern.compile("\\b\\d{2}\\.?\\d{3}-\\d{3}\\b"), "[CEP]"),
			// Refresh token opaco (32 bytes em base64url = 43 caracteres)
			new Rule(Pattern.compile("(?<![A-Za-z0-9_-])[A-Za-z0-9_-]{43}(?![A-Za-z0-9_-])"), "[TOKEN]"));

	private LogMasker() {
	}

	public static String mask(String text) {
		if (text == null || text.isEmpty()) {
			return text;
		}
		String masked = text;
		for (Rule rule : RULES) {
			masked = rule.pattern().matcher(masked).replaceAll(rule.replacement());
		}
		return masked;
	}

}
