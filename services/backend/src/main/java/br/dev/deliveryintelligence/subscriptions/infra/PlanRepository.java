package br.dev.deliveryintelligence.subscriptions.infra;

import java.util.List;
import java.util.Optional;

import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.subscriptions.domain.Plan;

public interface PlanRepository extends Repository<Plan, String> {

	Optional<Plan> findByCode(String code);

	List<Plan> findAllByActiveTrueOrderBySortOrder();

}
