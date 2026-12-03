-- Senha de 4 dígitos do cadeado (liberar valores de compra na tela)
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS pin_hash TEXT;
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS pin_falhas INT NOT NULL DEFAULT 0;
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS pin_bloqueado_ate TIMESTAMPTZ;
