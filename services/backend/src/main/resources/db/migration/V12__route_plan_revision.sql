-- CTO REVIEW 006, Missão 1: mudanças no PLANO da rota (origem, destino, modo de encerramento, veículo, data,
-- arquivamento) também mudam a revisão usada contra propostas obsoletas. Antes só os filhos (V10) a mudavam.
-- Rótulos e nome não entram: não mudam o resultado da otimização.
CREATE FUNCTION bump_route_revision_on_plan_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (NEW.start_lat, NEW.start_lng, NEW.end_mode, NEW.end_lat, NEW.end_lng, NEW.vehicle_id, NEW.service_date,
        NEW.archived_at)
       IS DISTINCT FROM
       (OLD.start_lat, OLD.start_lng, OLD.end_mode, OLD.end_lat, OLD.end_lng, OLD.vehicle_id, OLD.service_date,
        OLD.archived_at) THEN
        NEW.revision := OLD.revision + 1;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER tr_route_plan_revision BEFORE UPDATE ON route
    FOR EACH ROW EXECUTE FUNCTION bump_route_revision_on_plan_change();
