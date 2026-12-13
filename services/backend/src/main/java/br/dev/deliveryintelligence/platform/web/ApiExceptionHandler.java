package br.dev.deliveryintelligence.platform.web;

import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.orm.ObjectOptimisticLockingFailureException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.EntitlementExceededException;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.NotFoundException;

/** Erros comuns a todos os módulos, em RFC 9457 com {@code code} estável (docs/api/API_CONTRACTS.md). */
@RestControllerAdvice
@Order(Ordered.LOWEST_PRECEDENCE)
class ApiExceptionHandler {

	@ExceptionHandler(NotFoundException.class)
	ProblemDetail notFound() {
		return problem(HttpStatus.NOT_FOUND, "NOT_FOUND", "Recurso não encontrado.");
	}

	@ExceptionHandler(ConflictException.class)
	ProblemDetail conflict(ConflictException ex) {
		return problem(HttpStatus.CONFLICT, ex.code(), "O recurso mudou ou não permite esta operação.");
	}

	/** Duas gravações simultâneas no mesmo recurso: a segunda perde. */
	@ExceptionHandler(ObjectOptimisticLockingFailureException.class)
	ProblemDetail concurrentUpdate() {
		return problem(HttpStatus.CONFLICT, ConflictException.VERSION_CONFLICT, "O recurso mudou. Recarregue e tente de novo.");
	}

	@ExceptionHandler(EntitlementExceededException.class)
	ProblemDetail entitlementExceeded(EntitlementExceededException ex) {
		ProblemDetail problem = problem(HttpStatus.FORBIDDEN, "ENTITLEMENT_EXCEEDED",
				"Seu plano não permite esta operação.");
		problem.setProperty("entitlement", ex.entitlement());
		if (ex.limit() != null) {
			problem.setProperty("limit", ex.limit());
		}
		return problem;
	}

	@ExceptionHandler(InvalidInputException.class)
	ProblemDetail invalidInput(InvalidInputException ex) {
		ProblemDetail problem = problem(HttpStatus.BAD_REQUEST, "VALIDATION_FAILED", ex.getMessage());
		problem.setProperty("field", ex.field());
		return problem;
	}

	private static ProblemDetail problem(HttpStatus status, String code, String detail) {
		ProblemDetail problem = ProblemDetail.forStatusAndDetail(status, detail);
		problem.setProperty("code", code);
		return problem;
	}

}
