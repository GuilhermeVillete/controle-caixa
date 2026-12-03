import { Router } from 'express';
import { z } from 'zod';
import { consultaDe, consultaPool, pool, transacao, type Consulta } from '../db.js';
import { autenticar, pode, requer, usuarioDe, type UsuarioLogado } from '../lib/autenticacao.js';
import { reais } from '../lib/dinheiro.js';
import { ErroHttp, naoEncontrado } from '../lib/erros.js';
import { avisarEstoque } from '../lib/tempoReal.js';

export const rotasCaixa = Router();

/** Quanto deveria ter na gaveta: troco + vendas em dinheiro + suprimentos − sangrias. */
async function resumo(q: Consulta, sessaoId: number) {
  const s = await q(
    `SELECT s.*, u.nome AS operador FROM sessoes_caixa s JOIN usuarios u ON u.id = s.usuario_id WHERE s.id = $1`,
    [sessaoId],
  );
  if (!s.rowCount) throw naoEncontrado('Caixa');
  const formas = await q(
    `SELECT forma_pagamento, COUNT(*)::int AS vendas, COALESCE(SUM(total_centavos), 0) AS total
     FROM vendas WHERE sessao_id = $1 AND status = 'concluida' GROUP BY forma_pagamento`,
    [sessaoId],
  );
  const mov = await q(
    `SELECT tipo, COALESCE(SUM(valor_centavos), 0) AS total FROM movimentos_caixa WHERE sessao_id = $1 GROUP BY tipo`,
    [sessaoId],
  );
  const porForma: Record<string, { vendas: number; totalCentavos: number }> = {};
  for (const f of formas.rows) porForma[f.forma_pagamento] = { vendas: f.vendas, totalCentavos: f.total };
  const sangrias = mov.rows.find((m) => m.tipo === 'sangria')?.total ?? 0;
  const suprimentos = mov.rows.find((m) => m.tipo === 'suprimento')?.total ?? 0;
  const x = s.rows[0];
  const dinheiroEsperado = x.troco_inicial_centavos + (porForma.dinheiro?.totalCentavos ?? 0) + suprimentos - sangrias;
  return {
    id: x.id,
    caixa: x.caixa_nome,
    operador: x.operador,
    usuarioId: x.usuario_id,
    abertoEm: x.aberto_em,
    fechadoEm: x.fechado_em,
    trocoInicialCentavos: x.troco_inicial_centavos,
    porForma,
    sangriasCentavos: sangrias,
    suprimentosCentavos: suprimentos,
    dinheiroEsperadoCentavos: dinheiroEsperado,
    contadoCentavos: x.contado_centavos,
    diferencaCentavos: x.contado_centavos === null ? null : x.contado_centavos - dinheiroEsperado,
  };
}

/** Escolhe a sessão: a informada (precisa de permissão se for de outra pessoa) ou a do próprio usuário. */
async function sessaoAlvo(u: UsuarioLogado, sessaoId: number | undefined, permissaoOutros: 'fechar_qualquer_caixa' | 'sangria') {
  if (sessaoId) {
    const s = await pool.query(`SELECT usuario_id, fechado_em FROM sessoes_caixa WHERE id = $1`, [sessaoId]);
    if (!s.rowCount) throw naoEncontrado('Caixa');
    if (s.rows[0].fechado_em) throw new ErroHttp(409, 'CAIXA_JA_FECHADO', 'Este caixa já foi fechado.');
    if (s.rows[0].usuario_id !== u.id && !pode(u, permissaoOutros)) {
      throw new ErroHttp(403, 'SEM_PERMISSAO', 'Você só pode mexer no seu próprio caixa.');
    }
    return sessaoId;
  }
  const s = await pool.query(`SELECT id FROM sessoes_caixa WHERE usuario_id = $1 AND fechado_em IS NULL`, [u.id]);
  if (!s.rowCount) throw new ErroHttp(409, 'CAIXA_FECHADO', 'Você não tem caixa aberto.');
  return s.rows[0].id as number;
}

rotasCaixa.get('/caixa/atual', autenticar, async (req, res) => {
  const u = usuarioDe(req);
  const s = await pool.query(`SELECT id FROM sessoes_caixa WHERE usuario_id = $1 AND fechado_em IS NULL`, [u.id]);
  res.json(s.rowCount ? await resumo(consultaPool, s.rows[0].id) : null);
});

/** Caixas abertos agora (para gerente acompanhar / fechar). */
rotasCaixa.get('/caixa/abertos', autenticar, requer('fechar_qualquer_caixa'), async (_req, res) => {
  const s = await pool.query(`SELECT id FROM sessoes_caixa WHERE fechado_em IS NULL ORDER BY aberto_em`);
  res.json(await Promise.all(s.rows.map((x) => resumo(consultaPool, x.id))));
});

rotasCaixa.post('/caixa/abrir', autenticar, requer('abrir_caixa'), async (req, res) => {
  const d = z
    .object({ caixa: z.string().trim().min(1).max(40), trocoInicialCentavos: z.number().int().min(0) })
    .parse(req.body);
  const u = usuarioDe(req);
  const id = await transacao(async (c) => {
    const meu = await c.query(`SELECT caixa_nome FROM sessoes_caixa WHERE usuario_id = $1 AND fechado_em IS NULL`, [u.id]);
    if (meu.rowCount) throw new ErroHttp(409, 'JA_TEM_CAIXA', `Você já está com o ${meu.rows[0].caixa_nome} aberto.`);
    const ocupado = await c.query(
      `SELECT u.nome FROM sessoes_caixa s JOIN usuarios u ON u.id = s.usuario_id WHERE s.caixa_nome = $1 AND s.fechado_em IS NULL`,
      [d.caixa],
    );
    if (ocupado.rowCount) throw new ErroHttp(409, 'CAIXA_EM_USO', `${d.caixa} já está aberto com ${ocupado.rows[0].nome}.`);
    const r = await c.query<{ id: number }>(
      `INSERT INTO sessoes_caixa (caixa_nome, usuario_id, troco_inicial_centavos) VALUES ($1, $2, $3) RETURNING id`,
      [d.caixa, u.id, d.trocoInicialCentavos],
    );
    return r.rows[0].id;
  });
  avisarEstoque([], 'caixa', `${d.caixa} aberto · troco ${reais(d.trocoInicialCentavos)} · ${u.nome}`);
  res.status(201).json(await resumo(consultaPool, id));
});

/** Sangria (tirar dinheiro da gaveta) ou suprimento (colocar troco). */
rotasCaixa.post('/caixa/movimento', autenticar, requer('sangria'), async (req, res) => {
  const d = z
    .object({
      sessaoId: z.number().int().positive().optional(),
      tipo: z.enum(['sangria', 'suprimento']),
      valorCentavos: z.number().int().positive(),
      motivo: z.string().trim().min(3, 'Informe o motivo'),
    })
    .parse(req.body);
  const u = usuarioDe(req);
  const sessaoId = await sessaoAlvo(u, d.sessaoId, 'sangria');
  await pool.query(
    `INSERT INTO movimentos_caixa (sessao_id, tipo, valor_centavos, motivo, usuario_id) VALUES ($1, $2, $3, $4, $5)`,
    [sessaoId, d.tipo, d.valorCentavos, d.motivo, u.id],
  );
  avisarEstoque([], 'caixa', `${d.tipo} ${reais(d.valorCentavos)} · ${u.nome}`);
  res.status(201).json(await resumo(consultaPool, sessaoId));
});

/** Fechar o caixa com o valor contado na gaveta. Mostra a diferença (sobra/falta). */
rotasCaixa.post('/caixa/fechar', autenticar, async (req, res) => {
  const d = z
    .object({ sessaoId: z.number().int().positive().optional(), contadoCentavos: z.number().int().min(0) })
    .parse(req.body);
  const u = usuarioDe(req);
  const sessaoId = await sessaoAlvo(u, d.sessaoId, 'fechar_qualquer_caixa');
  const r = await transacao(async (c) => {
    await c.query(`SELECT 1 FROM sessoes_caixa WHERE id = $1 FOR UPDATE`, [sessaoId]);
    const antes = await resumo(consultaDe(c), sessaoId);
    await c.query(
      `UPDATE sessoes_caixa SET fechado_em = now(), fechado_por = $2, esperado_centavos = $3, contado_centavos = $4
       WHERE id = $1 AND fechado_em IS NULL`,
      [sessaoId, u.id, antes.dinheiroEsperadoCentavos, d.contadoCentavos],
    );
    return resumo(consultaDe(c), sessaoId);
  });
  const dif = r.diferencaCentavos ?? 0;
  avisarEstoque([], 'caixa',
    `${r.caixa} fechado · ${dif === 0 ? 'sem diferença' : dif > 0 ? `sobra ${reais(dif)}` : `falta ${reais(-dif)}`} · ${u.nome}`);
  res.json(r);
});
