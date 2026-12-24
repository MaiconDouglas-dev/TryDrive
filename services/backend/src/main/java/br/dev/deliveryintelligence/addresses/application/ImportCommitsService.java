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

	private final br.dev.deliveryintelligence.addresses.infra.ImportProperties properties;

	ImportCommitsService(ImportBatchRepository batches, Clock clock,
			br.dev.deliveryintelligence.addresses.infra.ImportProperties properties) {
		this.batches = batches;
		this.clock = clock;
		this.properties = properties;
	}

	@Override
	@Transactional
	public List<CommittedLine> commit(UUID userId, UUID batchId, CommitIntent intent) {
		var batch = batches.findByIdAndUserId(batchId, userId).orElseThrow(() -> new NotFoundException("Import"));
		boolean required = properties.location().required();
		var rules = properties.location().rules();
		java.util.Map<Integer, String> basisByGroup = new java.util.HashMap<>();
		batch.groups(rules, required).forEach(g -> basisByGroup.put(g.stopGroup(), g.basis().name()));
		return batch.commitTo(intent, clock.instant(), rules, required).stream().map(line -> {
			ParsedAddress a = line.address();
			String key = line.isStandalone() ? null : AddressCheck.stopKey(a);
			String basis = line.getStopGroup() == null ? "SINGLE"
					: basisByGroup.getOrDefault(line.getStopGroup(), "SINGLE");
			boolean located = line.getGeoStatus().resolved();
			return new CommittedLine(line.getLineNo(), key, a.street(), a.number(), a.complement(), a.district(),
					a.city(), a.state(), a.postalCode(), a.parcelId(), located ? line.getGeoLat() : null,
					located ? line.getGeoLng() : null, located ? line.getGeoPrecision() : null,
					located && line.getGeoSource() != null ? line.getGeoSource().name() : null, line.getGeoEntrance(),
					basis);
		}).toList();
	}

}
