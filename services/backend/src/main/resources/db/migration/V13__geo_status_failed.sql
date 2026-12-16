-- CTO REVIEW 006, Missão 2: estado final FAILED para a linha cuja geocodificação esgotou as tentativas
-- (antes ela ficava PENDING para sempre). V10 não foi alterada.
ALTER TABLE import_line DROP CONSTRAINT import_line_geo_status_check;
ALTER TABLE import_line ADD CONSTRAINT import_line_geo_status_check
    CHECK (geo_status IN ('PENDING', 'PROCESSING', 'LOCATED', 'NEEDS_REVIEW', 'AMBIGUOUS', 'NOT_FOUND',
                          'OUT_OF_COVERAGE', 'FAILED', 'MANUAL', 'IGNORED'));
