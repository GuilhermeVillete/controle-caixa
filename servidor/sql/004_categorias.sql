-- Tags de categoria dos produtos (lista pronta + as que o usuário criar)
CREATE TABLE IF NOT EXISTS categorias (
  id         SERIAL PRIMARY KEY,
  nome       TEXT NOT NULL UNIQUE,
  criado_em  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Guarda ajustes que só devem acontecer uma vez
CREATE TABLE IF NOT EXISTS configuracoes (
  chave  TEXT PRIMARY KEY,
  valor  TEXT
);

-- A lista pronta entra só na primeira vez: se você apagar uma tag, ela não volta sozinha.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM configuracoes WHERE chave = 'categorias_iniciais') THEN
    INSERT INTO categorias (nome) VALUES
      ('Peça PC'),
      ('Peça Computador'),
      ('Peça Playstation'),
      ('Peça Xbox'),
      ('Peça Nintendo'),
      ('Jogo PS1'),
      ('Jogo PS2'),
      ('Jogo PS3'),
      ('Jogo PS4'),
      ('Jogo PS5'),
      ('Jogo PSP'),
      ('Jogo PS Vita'),
      ('Jogo Xbox'),
      ('Jogo Xbox 360'),
      ('Jogo Xbox One'),
      ('Jogo Xbox Series X'),
      ('Jogo Nintendo 64'),
      ('Jogo Super Nintendo'),
      ('Jogo GameCube'),
      ('Jogo Wii'),
      ('Jogo Wii U'),
      ('Jogo Nintendo Switch'),
      ('Jogo Nintendo Switch 2'),
      ('Jogo Game Boy'),
      ('Jogo Nintendo DS'),
      ('Jogo Nintendo 3DS'),
      ('Jogo Mega Drive'),
      ('Jogo Dreamcast'),
      ('Controle P2'),
      ('Controle PS1'),
      ('Controle PS3'),
      ('Controle PS4'),
      ('Controle PS5'),
      ('Controle Xbox'),
      ('Controle Xbox 360'),
      ('Controle Xbox One'),
      ('Controle Xbox Series'),
      ('Controle Nintendo Switch Pro'),
      ('Joy-Con'),
      ('Controle Wii'),
      ('Controle GameCube'),
      ('Controle PC'),
      ('Console'),
      ('Acessório'),
      ('Cabo')
    ON CONFLICT (nome) DO NOTHING;
    -- categorias que já estavam escritas nos produtos viram tags também
    INSERT INTO categorias (nome)
      SELECT DISTINCT trim(categoria) FROM produtos WHERE categoria IS NOT NULL AND trim(categoria) <> ''
    ON CONFLICT (nome) DO NOTHING;
    INSERT INTO configuracoes (chave, valor) VALUES ('categorias_iniciais', 'ok');
  END IF;
END
$$;
