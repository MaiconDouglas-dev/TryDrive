package br.dev.deliveryintelligence.addresses.application;

import java.time.Clock;
import java.util.List;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.addresses.ImportCommits;
import br.dev.deliveryintelligence.addresses.domain.AddressCheck;
import br.dev.deliveryintelligence.addresses.domain.ParsedAddress;
import br.dev.deliveryintelligence.addresses.infra.ImportBatchRepository;
import br.dev.deliveryintelligence.platform.NotFoundException;

@Service
class ImportCommitsService implements ImportCommits {

	private final ImportBatchRepository batches;

	private final Clock clock;

	ImportCommitsService(ImportBatchRepository batches, Clock clock) {
		this.batches = batches;
		this.clock = clock;
	}

	@Override
	@Transactional
	public List<CommittedLine> commit(UUID userId, UUID batchId, UUID routeId) {
		var batch = batches.findByIdAndUserId(batchId, userId).orElseThrow(() -> new NotFoundException("Import"));
		return batch.commitTo(routeId, clock.instant()).stream().map(line -> {
			ParsedAddress a = line.address();
			return new CommittedLine(line.getLineNo(), line.isStandalone() ? null : AddressCheck.stopKey(a), a.street(), a.number(), a.complement(),
					a.district(), a.city(), a.state(), a.postalCode(), a.parcelId());
		}).toList();
	}

}
