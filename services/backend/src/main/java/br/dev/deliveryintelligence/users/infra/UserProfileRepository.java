package br.dev.deliveryintelligence.users.infra;

import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

import br.dev.deliveryintelligence.users.domain.UserProfile;

/** A chave é o próprio user_id: só se busca o perfil do usuário autenticado. */
public interface UserProfileRepository extends JpaRepository<UserProfile, UUID> {

}
