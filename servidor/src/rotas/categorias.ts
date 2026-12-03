import { Router } from 'express';
import { z } from 'zod';
import { pool } from '../db.js';
import { autenticar, requer } from '../lib/autenticacao.js';
import { naoEncontrado } from '../lib/erros.js';

/** Tags de categoria ("Peça PC", "Jogo PS4", "Controle P2"...). */
export const rotasCategorias = Router();

const idParam = z.coerce.number().int().positive();

rotasCategorias.get('/categorias', autenticar, async (_req, res) => {
  const r = await pool.query(
    `SELECT c.id, c.nome, COUNT(p.id)::int AS produtos
     FROM categorias c LEFT JOIN produtos p ON p.categoria = c.nome
     GROUP BY c.id ORDER BY c.nome`,
  );
  res.json(r.rows);
});

rotasCategorias.post('/categorias', autenticar, requer('editar_produto'), async (req, res) => {
  const d = z.object({ nome: z.string().trim().min(2, 'Nome da tag muito curto').max(60) }).parse(req.body);
  const r = await pool.query(
    `INSERT INTO categorias (nome) VALUES ($1) ON CONFLICT (nome) DO UPDATE SET nome = EXCLUDED.nome RETURNING id, nome`,
    [d.nome],
  );
  res.status(201).json(r.rows[0]);
});

/** Apaga a tag da lista. Produtos que já usam continuam com o nome escrito. */
rotasCategorias.delete('/categorias/:id', autenticar, requer('editar_produto'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const r = await pool.query(`DELETE FROM categorias WHERE id = $1 RETURNING id`, [id]);
  if (!r.rowCount) throw naoEncontrado('Tag');
  res.json({ ok: true });
});
