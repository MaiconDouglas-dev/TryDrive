-- CTO REVIEW 006, Missão 3: a memória guarda o complemento normalizado de quando foi lembrada. Com outro
-- complemento (outra entrada/bloco do mesmo imóvel) ela é só sugerida, nunca aplicada sozinha.
-- A chave (address_key) passou a incluir bairro e UF: memórias gravadas no formato antigo deixam de ser
-- encontradas automaticamente (continuam listáveis e apagáveis); ambiente sem usuários reais.
ALTER TABLE address_memory ADD COLUMN complement_key varchar(200) NOT NULL DEFAULT '';
