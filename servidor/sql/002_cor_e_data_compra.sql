-- Cor do produto e data da compra (entrada de mercadoria)
ALTER TABLE produtos ADD COLUMN IF NOT EXISTS cor TEXT;
ALTER TABLE entradas ADD COLUMN IF NOT EXISTS data_compra DATE;
