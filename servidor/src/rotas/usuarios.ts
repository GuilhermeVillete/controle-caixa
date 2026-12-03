import { Router } from 'express';
import { z } from 'zod';
import { pool, transacao } from '../db.js';
import { autenticar, requer, usuarioDe } from '../lib/autenticacao.js';
import { enviarCodigo } from '../lib/carteiro.js';
import { criarCodigo } from '../lib/codigos.js';
import { ErroHttp, naoEncontrado } from '../lib/erros.js';
import { normalizarPermissoes } from '../lib/permissoes.js';

export const rotasUsuarios = Router();
// Toda esta área é só para quem gerencia usuários
const guarda = [autenticar, requer('gerenciar_usuarios')];

const idParam = z.coerce.number().int().positive();

rotasUsuarios.get('/usuarios', guarda, async (_req, res) => {
  const r = await pool.query(
    `SELECT u.id, u.nome, u.email, u.status, u.email_verificado, u.ultimo_acesso, u.criado_em,
            (u.pin_hash IS NOT NULL) AS tem_senha_cadeado,
            p.id AS perfil_id, p.nome AS perfil
     FROM usuarios u LEFT JOIN perfis p ON p.id = u.perfil_id ORDER BY u.status = 'pendente' DESC, u.nome`,
  );
  res.json(r.rows);
});

/** Novo usuário copiando as permissões de um perfil espelho. Recebe convite por e-mail para criar a senha. */
rotasUsuarios.post('/usuarios', guarda, async (req, res) => {
  const d = z
    .object({
      nome: z.string().trim().min(2),
      email: z.string().trim().toLowerCase().email(),
      perfilId: z.number().int().positive(),
      enviarConvite: z.boolean().default(true),
    })
    .parse(req.body);
  const r = await transacao(async (c) => {
    const perfil = await c.query(`SELECT 1 FROM perfis WHERE id = $1`, [d.perfilId]);
    if (!perfil.rowCount) throw naoEncontrado('Perfil');
    const u = await c.query<{ id: number }>(
      `INSERT INTO usuarios (nome, email, perfil_id, status) VALUES ($1, $2, $3, 'ativo') RETURNING id`,
      [d.nome, d.email, d.perfilId],
    );
    const id = u.rows[0].id;
    const codigo = d.enviarConvite ? await criarCodigo(c, id, 'recuperar_senha', { minutos: 48 * 60 }) : null;
    return { id, codigo };
  });
  if (r.codigo) await enviarCodigo(d.email, d.nome, 'convite', r.codigo, '48 horas');
  res.status(201).json({ id: r.id, convite: Boolean(r.codigo) });
});

/** Trocar perfil, liberar conta pendente, bloquear. */
rotasUsuarios.patch('/usuarios/:id', guarda, async (req, res) => {
  const id = idParam.parse(req.params.id);
  const eu = usuarioDe(req);
  const d = z
    .object({
      nome: z.string().trim().min(2).optional(),
      perfilId: z.number().int().positive().optional(),
      status: z.enum(['ativo', 'bloqueado']).optional(),
      zerarSenhaCadeado: z.boolean().optional(),
    })
    .parse(req.body);
  if (id === eu.id && (d.perfilId !== undefined || d.status !== undefined)) {
    throw new ErroHttp(400, 'PROPRIO_USUARIO', 'Você não pode mudar o próprio perfil ou status.');
  }
  await transacao(async (c) => {
    const atual = await c.query(`SELECT perfil_id FROM usuarios WHERE id = $1 FOR UPDATE`, [id]);
    if (!atual.rowCount) throw naoEncontrado('Usuário');
    const perfilFinal = d.perfilId ?? atual.rows[0].perfil_id;
    if (d.status === 'ativo' && !perfilFinal) {
      throw new ErroHttp(400, 'SEM_PERFIL', 'Escolha um perfil antes de liberar o acesso.');
    }
    await c.query(
      `UPDATE usuarios SET
         nome = COALESCE($2, nome),
         perfil_id = COALESCE($3, perfil_id),
         status = COALESCE($4, status),
         versao_token = versao_token + CASE WHEN $4 = 'bloqueado' THEN 1 ELSE 0 END
       WHERE id = $1`,
      [id, d.nome ?? null, d.perfilId ?? null, d.status ?? null],
    );
    if (d.zerarSenhaCadeado) {
      await c.query(`UPDATE usuarios SET pin_hash = NULL, pin_falhas = 0, pin_bloqueado_ate = NULL WHERE id = $1`, [id]);
    }
  });
  res.json({ ok: true });
});

rotasUsuarios.get('/perfis', guarda, async (_req, res) => {
  const r = await pool.query(
    `SELECT p.id, p.nome, p.permissoes, p.sistema, COUNT(u.id)::int AS usuarios
     FROM perfis p LEFT JOIN usuarios u ON u.perfil_id = p.id GROUP BY p.id ORDER BY p.id`,
  );
  res.json(r.rows);
});

/** "Duplicar perfil": cria um espelho novo a partir de outro. */
rotasUsuarios.post('/perfis', guarda, async (req, res) => {
  const d = z.object({ nome: z.string().trim().min(2), copiarDe: z.number().int().positive() }).parse(req.body);
  const origem = await pool.query(`SELECT permissoes FROM perfis WHERE id = $1`, [d.copiarDe]);
  if (!origem.rowCount) throw naoEncontrado('Perfil de origem');
  const r = await pool.query(`INSERT INTO perfis (nome, permissoes) VALUES ($1, $2) RETURNING id`, [
    d.nome,
    JSON.stringify(origem.rows[0].permissoes),
  ]);
  res.status(201).json({ id: r.rows[0].id });
});

/** Mudou o espelho, muda para todos que usam ele. */
rotasUsuarios.patch('/perfis/:id', guarda, async (req, res) => {
  const id = idParam.parse(req.params.id);
  const d = z
    .object({ nome: z.string().trim().min(2).optional(), permissoes: z.record(z.unknown()).optional() })
    .parse(req.body);
  const p = await pool.query(`SELECT nome, sistema FROM perfis WHERE id = $1`, [id]);
  if (!p.rowCount) throw naoEncontrado('Perfil');
  if (p.rows[0].sistema && p.rows[0].nome === 'Adm') {
    throw new ErroHttp(400, 'PERFIL_PROTEGIDO', 'O perfil Adm não pode ser alterado (evita a loja ficar sem administrador).');
  }
  await pool.query(`UPDATE perfis SET nome = COALESCE($2, nome), permissoes = COALESCE($3, permissoes) WHERE id = $1`, [
    id,
    d.nome ?? null,
    d.permissoes ? JSON.stringify(normalizarPermissoes(d.permissoes)) : null,
  ]);
  res.json({ ok: true });
});
