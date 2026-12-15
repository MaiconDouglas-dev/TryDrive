package br.dev.deliveryintelligence.platform.web;

import java.util.List;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.TypeMismatchException;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.orm.ObjectOptimisticLockingFailureException;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.ErrorResponse;
import org.springframework.web.context.request.WebRequest;
import org.springframework.web.servlet.mvc.method.annotation.ResponseEntityExceptionHandler;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.EntitlementExceededException;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.NotFoundException;

/**
 * Todos os erros da API em RFC 9457 com {@code code} estável (docs/api/API_CONTRACTS.md). Estende o handler padrão do
 * Spring MVC para também padronizar erros de framework (JSON inválido, Bean Validation, tipo de parâmetro, 404/405).
 * Respostas nunca ecoam o valor enviado pelo cliente nem detalhes internos.
 */
@RestControllerAdvice
@Order(Ordered.LOWEST_PRECEDENCE)
class ApiExceptionHandler extends ResponseEntityExceptionHandler {

	private static final Logger log = LoggerFactory.getLogger(ApiExceptionHandler.class);

	private static final Map<Integer, String> CODE_BY_STATUS = Map.of(400, "BAD_REQUEST", 404, "NOT_FOUND", 405,
			"METHOD_NOT_ALLOWED", 406, "NOT_ACCEPTABLE", 409, "CONFLICT", 413, "PAYLOAD_TOO_LARGE", 415,
			"UNSUPPORTED_MEDIA_TYPE", 500, "INTERNAL_ERROR", 503, "SERVICE_UNAVAILABLE");

	// ---------- erros do domínio ----------

	@ExceptionHandler(NotFoundException.class)
	ProblemDetail notFound() {
		return problem(HttpStatus.NOT_FOUND, "NOT_FOUND", "Recurso não encontrado.");
	}

	@ExceptionHandler(ConflictException.class)
	ProblemDetail conflict(ConflictException ex) {
		ProblemDetail problem = problem(HttpStatus.CONFLICT, ex.code(), "O recurso mudou ou não permite esta operação.");
		ex.details().forEach(problem::setProperty);
		return problem;
	}

	/** Duas gravações simultâneas no mesmo recurso: a segunda perde. */
	@ExceptionHandler(ObjectOptimisticLockingFailureException.class)
	ProblemDetail concurrentUpdate() {
		return problem(HttpStatus.CONFLICT, ConflictException.VERSION_CONFLICT, "O recurso mudou. Recarregue e tente de novo.");
	}

	@ExceptionHandler(EntitlementExceededException.class)
	ProblemDetail entitlementExceeded(EntitlementExceededException ex) {
		ProblemDetail problem = problem(HttpStatus.FORBIDDEN, "ENTITLEMENT_EXCEEDED", "Seu plano não permite esta operação.");
		problem.setProperty("entitlement", ex.entitlement());
		if (ex.limit() != null) {
			problem.setProperty("limit", ex.limit());
		}
		return problem;
	}

	@ExceptionHandler(br.dev.deliveryintelligence.platform.UnprocessableException.class)
	ProblemDetail unprocessable(br.dev.deliveryintelligence.platform.UnprocessableException ex) {
		ProblemDetail problem = problem(HttpStatus.UNPROCESSABLE_CONTENT, ex.code(), "Pedido recusado pelo conteúdo.");
		ex.details().forEach(problem::setProperty);
		return problem;
	}

	@ExceptionHandler(br.dev.deliveryintelligence.platform.ServiceUnavailableException.class)
	org.springframework.http.ResponseEntity<ProblemDetail> unavailable(
			br.dev.deliveryintelligence.platform.ServiceUnavailableException ex) {
		return org.springframework.http.ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
			.header("Retry-After", "30")
			.body(problem(HttpStatus.SERVICE_UNAVAILABLE, ex.code(), "Serviço temporariamente indisponível."));
	}

	@ExceptionHandler(br.dev.deliveryintelligence.platform.TooManyRequestsException.class)
	org.springframework.http.ResponseEntity<ProblemDetail> tooMany(
			br.dev.deliveryintelligence.platform.TooManyRequestsException ex) {
		ProblemDetail problem = problem(HttpStatus.TOO_MANY_REQUESTS, ex.code(), "Limite de uso atingido.");
		ex.details().forEach(problem::setProperty);
		return org.springframework.http.ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS)
			.header("Retry-After", "60")
			.body(problem);
	}

	@ExceptionHandler(InvalidInputException.class)
	ProblemDetail invalidInput(InvalidInputException ex) {
		ProblemDetail problem = problem(HttpStatus.BAD_REQUEST, "VALIDATION_FAILED", ex.getMessage());
		problem.setProperty("field", ex.field());
		return problem;
	}

	/** Falha inesperada: 500 genérico para o cliente, detalhes só no log (que passa pela máscara de PII). */
	@ExceptionHandler(Exception.class)
	ProblemDetail unexpected(Exception ex) throws Exception {
		if (ex instanceof AuthenticationException || ex instanceof AccessDeniedException) {
			throw ex; // Spring Security responde 401/403
		}
		log.error("api.unexpected_error type={}", ex.getClass().getName(), ex);
		return problem(HttpStatus.INTERNAL_SERVER_ERROR, "INTERNAL_ERROR", "Erro inesperado. Tente de novo.");
	}

	// ---------- erros do framework ----------

	@Override
	protected ResponseEntity<Object> handleMethodArgumentNotValid(MethodArgumentNotValidException ex, HttpHeaders headers,
			HttpStatusCode status, WebRequest request) {
		List<Map<String, String>> errors = ex.getBindingResult().getFieldErrors().stream()
			.map(e -> Map.of("field", e.getField(), "message", e.getDefaultMessage() == null ? "inválido" : e.getDefaultMessage()))
			.toList();
		ProblemDetail problem = problem(HttpStatus.BAD_REQUEST, "VALIDATION_FAILED", "Dados inválidos.");
		if (!errors.isEmpty()) {
			problem.setProperty("field", errors.get(0).get("field"));
		}
		problem.setProperty("errors", errors);
		return handleExceptionInternal(ex, problem, headers, status, request);
	}

	/** JSON malformado, tipo errado ou enum desconhecido. A mensagem do Jackson (que cita o valor) não é exposta. */
	@Override
	protected ResponseEntity<Object> handleHttpMessageNotReadable(HttpMessageNotReadableException ex, HttpHeaders headers,
			HttpStatusCode status, WebRequest request) {
		return handleExceptionInternal(ex,
				problem(HttpStatus.BAD_REQUEST, "MALFORMED_REQUEST", "Corpo da requisição inválido."), headers, status, request);
	}

	/** Parâmetro de caminho/consulta com tipo errado (ex.: id que não é UUID). */
	@Override
	protected ResponseEntity<Object> handleTypeMismatch(TypeMismatchException ex, HttpHeaders headers,
			HttpStatusCode status, WebRequest request) {
		ProblemDetail problem = problem(HttpStatus.BAD_REQUEST, "INVALID_PARAMETER", "Parâmetro inválido.");
		if (ex.getPropertyName() != null) {
			problem.setProperty("field", ex.getPropertyName());
		}
		return handleExceptionInternal(ex, problem, headers, status, request);
	}

	/** Demais erros do framework: garante {@code code} pelo status. */
	@Override
	protected ResponseEntity<Object> handleExceptionInternal(Exception ex, Object body, HttpHeaders headers,
			HttpStatusCode statusCode, WebRequest request) {
		// Vários handlers do Spring passam body null e o ProblemDetail vem da própria exceção (ErrorResponse).
		Object resolved = body == null && ex instanceof ErrorResponse errorResponse ? errorResponse.getBody() : body;
		if (resolved instanceof ProblemDetail problem
				&& (problem.getProperties() == null || !problem.getProperties().containsKey("code"))) {
			problem.setProperty("code", CODE_BY_STATUS.getOrDefault(statusCode.value(),
					statusCode.is4xxClientError() ? "BAD_REQUEST" : "INTERNAL_ERROR"));
		}
		return super.handleExceptionInternal(ex, resolved, headers, statusCode, request);
	}

	private static ProblemDetail problem(HttpStatus status, String code, String detail) {
		ProblemDetail problem = ProblemDetail.forStatusAndDetail(status, detail);
		problem.setProperty("code", code);
		return problem;
	}

}
