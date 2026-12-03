-- Controle de Caixa — estrutura do banco (PostgreSQL)
-- Pode rodar mais de uma vez: só cria o que ainda não existe.
-- Dinheiro sempre em CENTAVOS (inteiro). Ex.: R$ 312,99 = 31299.

-- Perfis espelho (Adm, Gerente, Vendedor...). Mudou o perfil, muda para todos que usam ele.
CREATE TABLE IF NOT EXISTS perfis (
  id          SERIAL PRIMARY KEY,
  nome        TEXT NOT NULL UNIQUE,
  permissoes  JSONB NOT NULL,
  sistema     BOOLEAN NOT NULL DEFAULT FALSE,   -- perfis padrão; o Adm não pode perder permissões
  criado_em   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS usuarios (
  id               SERIAL PRIMARY KEY,
  nome             TEXT NOT NULL,
  email            TEXT NOT NULL UNIQUE,          -- sempre minúsculo
  senha_hash       TEXT,                          -- nulo enquanto o convite não for aceito
  perfil_id        INT REFERENCES perfis(id),
  status           TEXT NOT NULL DEFAULT 'pendente' CHECK (status IN ('pendente','ativo','bloqueado')),
  email_verificado BOOLEAN NOT NULL DEFAULT FALSE,
  versao_token     INT NOT NULL DEFAULT 0,        -- sobe ao trocar senha/bloquear: derruba todos os logins
  criado_em        TIMESTAMPTZ NOT NULL DEFAULT now(),
  ultimo_acesso    TIMESTAMPTZ
);

-- Aparelhos já confirmados por código de e-mail
CREATE TABLE IF NOT EXISTS dispositivos (
  id             SERIAL PRIMARY KEY,
  usuario_id     INT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
  dispositivo_id TEXT NOT NULL,
  nome           TEXT NOT NULL,
  criado_em      TIMESTAMPTZ NOT NULL DEFAULT now(),
  ultimo_uso     TIMESTAMPTZ,
  UNIQUE (usuario_id, dispositivo_id)
);

-- Códigos de 6 dígitos enviados pelo carteiro
CREATE TABLE IF NOT EXISTS codigos (
  id             SERIAL PRIMARY KEY,
  usuario_id     INT NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
  tipo           TEXT NOT NULL CHECK (tipo IN ('verificar_email','novo_dispositivo','recuperar_senha')),
  codigo_hash    TEXT NOT NULL,
  dispositivo_id TEXT,
  tentativas     INT NOT NULL DEFAULT 0,
  usado          BOOLEAN NOT NULL DEFAULT FALSE,
  expira_em      TIMESTAMPTZ NOT NULL,
  criado_em      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS codigos_busca ON codigos (usuario_id, tipo, usado);

-- Produto: o ID (000104) é o número desta tabela com zeros à esquerda
CREATE TABLE IF NOT EXISTS produtos (
  id              SERIAL PRIMARY KEY,
  nome            TEXT NOT NULL,
  barras          TEXT UNIQUE,
  categoria       TEXT,
  unidade         TEXT NOT NULL DEFAULT 'un',
  estoque_minimo  INT NOT NULL DEFAULT 0 CHECK (estoque_minimo >= 0),
  margem_padrao   NUMERIC(7,2) NOT NULL DEFAULT 20,
  ativo           BOOLEAN NOT NULL DEFAULT TRUE,
  criado_em       TIMESTAMPTZ NOT NULL DEFAULT now(),
  criado_por      INT REFERENCES usuarios(id)
);

CREATE TABLE IF NOT EXISTS entradas (
  id                SERIAL PRIMARY KEY,
  tipo              TEXT NOT NULL CHECK (tipo IN ('manual','xml')),
  fornecedor_nome   TEXT,
  fornecedor_cnpj   TEXT,
  nf_numero         TEXT,
  nf_serie          TEXT,
  nf_chave          TEXT UNIQUE,                  -- impede importar a mesma nota duas vezes
  total_centavos    BIGINT NOT NULL DEFAULT 0,
  usuario_id        INT NOT NULL REFERENCES usuarios(id),
  criado_em         TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Lote: cada entrada de um produto gera um lote com custo e preço de venda próprios
CREATE TABLE IF NOT EXISTS lotes (
  id                  SERIAL PRIMARY KEY,
  produto_id          INT NOT NULL REFERENCES produtos(id) ON DELETE CASCADE,
  numero              INT NOT NULL,                -- L1, L2, L3... por produto
  quantidade_inicial  INT NOT NULL CHECK (quantidade_inicial > 0),
  quantidade          INT NOT NULL CHECK (quantidade >= 0),
  custo_centavos      BIGINT NOT NULL CHECK (custo_centavos >= 0),
  venda_centavos      BIGINT NOT NULL CHECK (venda_centavos > 0),
  entrada_id          INT REFERENCES entradas(id),
  criado_em           TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (produto_id, numero)
);
CREATE INDEX IF NOT EXISTS lotes_fifo ON lotes (produto_id, numero) WHERE quantidade > 0;

-- Lembra qual código do fornecedor corresponde a qual produto (próximo XML já vem ligado)
CREATE TABLE IF NOT EXISTS vinculos_fornecedor (
  fornecedor_cnpj    TEXT NOT NULL,
  codigo_fornecedor  TEXT NOT NULL,
  produto_id         INT NOT NULL REFERENCES produtos(id) ON DELETE CASCADE,
  PRIMARY KEY (fornecedor_cnpj, codigo_fornecedor)
);

-- Caixa: uma sessão por abertura (Caixa 1, Caixa 2, Android do Lucas...)
CREATE TABLE IF NOT EXISTS sessoes_caixa (
  id                      SERIAL PRIMARY KEY,
  caixa_nome              TEXT NOT NULL,
  usuario_id              INT NOT NULL REFERENCES usuarios(id),
  troco_inicial_centavos  BIGINT NOT NULL DEFAULT 0,
  aberto_em               TIMESTAMPTZ NOT NULL DEFAULT now(),
  fechado_em              TIMESTAMPTZ,
  fechado_por             INT REFERENCES usuarios(id),
  esperado_centavos       BIGINT,
  contado_centavos        BIGINT
);
CREATE UNIQUE INDEX IF NOT EXISTS um_caixa_aberto_por_nome ON sessoes_caixa (caixa_nome) WHERE fechado_em IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS um_caixa_aberto_por_usuario ON sessoes_caixa (usuario_id) WHERE fechado_em IS NULL;

CREATE TABLE IF NOT EXISTS movimentos_caixa (
  id              SERIAL PRIMARY KEY,
  sessao_id       INT NOT NULL REFERENCES sessoes_caixa(id),
  tipo            TEXT NOT NULL CHECK (tipo IN ('sangria','suprimento')),
  valor_centavos  BIGINT NOT NULL CHECK (valor_centavos > 0),
  motivo          TEXT NOT NULL,
  usuario_id      INT NOT NULL REFERENCES usuarios(id),
  criado_em       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS vendas (
  id                   SERIAL PRIMARY KEY,
  cliente_uuid         UUID NOT NULL UNIQUE,      -- gerado no aparelho: reenviar não duplica a venda
  sessao_id            INT REFERENCES sessoes_caixa(id),
  usuario_id           INT NOT NULL REFERENCES usuarios(id),
  dispositivo          TEXT,
  subtotal_centavos    BIGINT NOT NULL,
  desconto_centavos    BIGINT NOT NULL DEFAULT 0,
  total_centavos       BIGINT NOT NULL,
  forma_pagamento      TEXT NOT NULL CHECK (forma_pagamento IN ('dinheiro','pix','debito','credito')),
  status               TEXT NOT NULL DEFAULT 'concluida' CHECK (status IN ('concluida','cancelada')),
  criado_em            TIMESTAMPTZ NOT NULL DEFAULT now(),
  cancelada_em         TIMESTAMPTZ,
  cancelada_por        INT REFERENCES usuarios(id),
  motivo_cancelamento  TEXT
);

CREATE TABLE IF NOT EXISTS venda_itens (
  id                    SERIAL PRIMARY KEY,
  venda_id              INT NOT NULL REFERENCES vendas(id) ON DELETE CASCADE,
  produto_id            INT NOT NULL REFERENCES produtos(id),
  lote_id               INT NOT NULL REFERENCES lotes(id),
  quantidade            INT NOT NULL CHECK (quantidade > 0),
  preco_unit_centavos   BIGINT NOT NULL,
  custo_unit_centavos   BIGINT NOT NULL
);

-- Histórico: só aceita inserir. Ninguém edita nem apaga, nem o Adm.
CREATE TABLE IF NOT EXISTS eventos (
  id          BIGSERIAL PRIMARY KEY,
  produto_id  INT,                               -- sem chave estrangeira: o histórico sobrevive ao produto
  tipo        TEXT NOT NULL,
  dados       JSONB NOT NULL DEFAULT '{}',
  usuario_id  INT REFERENCES usuarios(id),
  criado_em   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS eventos_produto ON eventos (produto_id, criado_em DESC);
CREATE INDEX IF NOT EXISTS eventos_recentes ON eventos (criado_em DESC);

CREATE OR REPLACE FUNCTION eventos_somente_inserir() RETURNS trigger AS $$
BEGIN
  RAISE EXCEPTION 'O histórico não pode ser alterado nem apagado';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS eventos_imutaveis ON eventos;
CREATE TRIGGER eventos_imutaveis BEFORE UPDATE OR DELETE ON eventos
  FOR EACH ROW EXECUTE FUNCTION eventos_somente_inserir();
