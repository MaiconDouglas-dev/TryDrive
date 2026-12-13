package br.dev.deliveryintelligence.routes.infra;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.Repository;
import org.springframework.data.repository.query.Param;

import br.dev.deliveryintelligence.routes.domain.Parcel;

public interface ParcelRepository extends Repository<Parcel, UUID> {

	/** Encomenda do usuário numa rota não arquivada. */
	@Query("""
			select p from Parcel p join fetch p.stop s join fetch s.route r
			where p.id = :id and p.userId = :userId and r.archivedAt is null""")
	Optional<Parcel> findOwnedInActiveRoute(@Param("id") UUID id, @Param("userId") UUID userId);

	Parcel saveAndFlush(Parcel parcel);

}
