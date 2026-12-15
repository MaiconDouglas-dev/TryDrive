-- V9 (ciclo 2.5, CTO REVIEW 005 Missão 1): um mesmo número pode ter pontos geograficamente dispersos (entradas
-- diferentes, imóveis distintos com o mesmo número em vilas/condomínios, erros). A carga agora agrupa os pontos de cada
-- número por proximidade (DBSCAN, 40 m) ANTES de calcular o centroide: cada grupo vira uma linha (cluster 0, 1, …), e a
-- dispersão dentro do grupo fica registrada. Recarregar o CNEFE preenche estas colunas.
ALTER TABLE geo.cnefe_building
    ADD COLUMN cluster  smallint NOT NULL DEFAULT 0,
    ADD COLUMN spread_m real     NOT NULL DEFAULT 0;   -- maior distância de um ponto do grupo ao centroide (m)
