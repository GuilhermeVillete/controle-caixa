import { Router } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { pool, transacao } from '../db.js';
import { autenticar, pode, requer, usuarioDe } from '../lib/autenticacao.js';
import { codigoLote, formatarId, reais, sugerido } from '../lib/dinheiro.js';
import { ErroHttp, naoEncontrado } from '../lib/erros.js';
import { registrar } from '../lib/historico.js';
import { avisarEstoque } from '../lib/tempoReal.js';

export const rotasProdutos = Router();

const idParam = z.coerce.number().int().positive();

interface LoteBruto {
  id: number;
  numero: number;
  quantidade: number;
  quantidadeInicial: number;
  custoCentavos: number;
  vendaCentavos: number;
  criadoEm: string;
  dataCompra: string | null;
  fornecedor: string | null;
}

/**
 * Monta o produto como o app espera.
 * - custo: só com o cadeado aberto (senha de 4 dígitos);
 * - sugerido: para quem tem a permissão de valor de compra, mesmo com o cadeado fechado.
 */
function montar(p: Record<string, any>, verCusto: boolean, verSugerido: boolean) {
  const lotes = (p.lotes as LoteBruto[]).map((l) => ({
    id: l.id,
    numero: l.numero,
    codigo: codigoLote(p.id, l.numero),
    quantidade: l.quantidade,
    vendaCentavos: l.vendaCentavos,
    criadoEm: l.criadoEm,
    dataCompra: l.dataCompra,
    fornecedor: l.fornecedor,
    ...(verCusto ? { quantidadeInicial: l.quantidadeInicial, custoCentavos: l.custoCentavos } : {}),
    ...(verSugerido ? { sugeridoCentavos: sugerido(l.custoCentavos, p.margem_padrao) } : {}),
  }));
  const total = lotes.reduce((s, l) => s + l.quantidade, 0);
  return {
    id: p.id,
    codigo: formatarId(p.id),
    nome: p.nome,
    barras: p.barras,
    categoria: p.categoria,
    cor: p.cor,
    unidade: p.unidade,
    estoqueMinimo: p.estoque_minimo,
    margemPadrao: p.margem_padrao,
    ativo: p.ativo,
    quantidadeTotal: total,
    status: total === 0 ? 'esgotado' : total < p.estoque_minimo ? 'repor' : 'ok',
    precoAtualCentavos: lotes[0]?.vendaCentavos ?? null, // lote mais antigo = o que sai primeiro
    lotes,
  };
}

const SELECT_PRODUTOS = `
  SELECT p.*,
    COALESCE(json_agg(json_build_object(
      'id', l.id, 'numero', l.numero, 'quantidade', l.quantidade, 'quantidadeInicial', l.quantidade_inicial,
      'custoCentavos', l.custo_centavos, 'vendaCentavos', l.venda_centavos, 'criadoEm', l.criado_em,
      'dataCompra', en.data_compra, 'fornecedor', en.fornecedor_nome
    ) ORDER BY l.numero) FILTER (WHERE l.id IS NOT NULL), '[]') AS lotes
  FROM produtos p
  LEFT JOIN lotes l ON l.produto_id = p.id AND l.quantidade > 0
  LEFT JOIN entradas en ON en.id = l.entrada_id`;

/** Lista do estoque. ?busca= aceita ID (104 ou 000104), código de barras ou parte do nome. */
rotasProdutos.get('/produtos', autenticar, requer('ver_estoque'), async (req, res) => {
  const busca = typeof req.query.busca === 'string' && req.query.busca.trim() ? req.query.busca.trim() : null;
  const inativos = req.query.inativos === '1';
  const r = await pool.query(
    `${SELECT_PRODUTOS}
     WHERE ($2::boolean OR p.ativo)
       AND ($1::text IS NULL OR p.nome ILIKE '%' || $1 || '%' OR p.barras = $1
            OR (p.id::text = ltrim($1, '0') AND $1 ~ '^[0-9]+$'))
     GROUP BY p.id ORDER BY p.id`,
    [busca, inativos],
  );
  res.json(r.rows.map((p) => montar(p, req.custoLiberado === true, pode(usuarioDe(req), 'ver_custo'))));
});

rotasProdutos.get('/produtos/:id', autenticar, requer('ver_estoque'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const r = await pool.query(`${SELECT_PRODUTOS} WHERE p.id = $1 GROUP BY p.id`, [id]);
  if (!r.rowCount) throw naoEncontrado('Produto');
  res.json(montar(r.rows[0], req.custoLiberado === true, pode(usuarioDe(req), 'ver_custo')));
});

const camposProduto = z.object({
  nome: z.string().trim().min(2),
  barras: z.string().trim().min(1).nullable().optional(),
  categoria: z.string().trim().nullable().optional(),
  cor: z.string().trim().nullable().optional(),
  unidade: z.string().trim().min(1).optional(),
  estoqueMinimo: z.number().int().min(0).optional(),
  margemPadrao: z.number().min(0).max(1000).optional(),
});

rotasProdutos.post('/produtos', autenticar, requer('editar_produto'), async (req, res) => {
  const d = camposProduto.parse(req.body);
  const u = usuarioDe(req);
  const id = await transacao(async (c) => {
    const r = await c.query<{ id: number }>(
      `INSERT INTO produtos (nome, barras, categoria, unidade, estoque_minimo, margem_padrao, criado_por, cor)
       VALUES ($1, $2, $3, COALESCE($4, 'un'), COALESCE($5::int, 0), COALESCE($6::numeric, $7::numeric), $8, $9) RETURNING id`,
      [d.nome, d.barras ?? null, d.categoria ?? null, d.unidade ?? null, d.estoqueMinimo ?? null, d.margemPadrao ?? null,
        config.margemPadrao, u.id, d.cor ?? null],
    );
    await registrar(c, 'cadastro', u.id, r.rows[0].id, { nome: d.nome, estoqueMinimo: d.estoqueMinimo ?? 0 });
    return r.rows[0].id;
  });
  avisarEstoque([id], 'cadastro', `${formatarId(id)} cadastrado · ${u.nome}`);
  res.status(201).json({ id, codigo: formatarId(id) });
});

rotasProdutos.patch('/produtos/:id', autenticar, requer('editar_produto'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const d = camposProduto.partial().parse(req.body);
  const u = usuarioDe(req);
  await transacao(async (c) => {
    const antes = await c.query(`SELECT * FROM produtos WHERE id = $1 FOR UPDATE`, [id]);
    if (!antes.rowCount) throw naoEncontrado('Produto');
    const a = antes.rows[0];
    await c.query(
      `UPDATE produtos SET
         nome = COALESCE($2, nome),
         barras = CASE WHEN $3::boolean THEN $4 ELSE barras END,
         categoria = CASE WHEN $5::boolean THEN $6 ELSE categoria END,
         unidade = COALESCE($7, unidade),
         estoque_minimo = COALESCE($8, estoque_minimo),
         margem_padrao = COALESCE($9, margem_padrao),
         cor = CASE WHEN $10::boolean THEN $11 ELSE cor END
       WHERE id = $1`,
      [id, d.nome ?? null, d.barras !== undefined, d.barras ?? null, d.categoria !== undefined, d.categoria ?? null,
        d.unidade ?? null, d.estoqueMinimo ?? null, d.margemPadrao ?? null, d.cor !== undefined, d.cor ?? null],
    );
    const mudancas: Record<string, { de: unknown; para: unknown }> = {};
    const mapa: Record<string, string> = {
      nome: 'nome', barras: 'barras', categoria: 'categoria', cor: 'cor', unidade: 'unidade',
      estoqueMinimo: 'estoque_minimo', margemPadrao: 'margem_padrao',
    };
    for (const [campo, coluna] of Object.entries(mapa)) {
      const novo = (d as Record<string, unknown>)[campo];
      if (novo !== undefined && novo !== a[coluna]) mudancas[campo] = { de: a[coluna], para: novo };
    }
    if (Object.keys(mudancas).length) await registrar(c, 'produto_editado', u.id, id, { mudancas });
  });
  avisarEstoque([id], 'produto_editado');
  res.json({ ok: true });
});

rotasProdutos.post('/produtos/:id/desativar', autenticar, requer('editar_produto'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const u = usuarioDe(req);
  await transacao(async (c) => {
    const r = await c.query(`UPDATE produtos SET ativo = FALSE WHERE id = $1 AND ativo RETURNING id`, [id]);
    if (r.rowCount) await registrar(c, 'produto_desativado', u.id, id);
  });
  avisarEstoque([id], 'produto_desativado');
  res.json({ ok: true });
});

rotasProdutos.post('/produtos/:id/reativar', autenticar, requer('editar_produto'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const u = usuarioDe(req);
  await transacao(async (c) => {
    const r = await c.query(`UPDATE produtos SET ativo = TRUE WHERE id = $1 AND NOT ativo RETURNING id`, [id]);
    if (r.rowCount) await registrar(c, 'produto_reativado', u.id, id);
  });
  avisarEstoque([id], 'produto_reativado');
  res.json({ ok: true });
});

/** Excluir de vez: só sem vendas. Produto que já vendeu é desativado, para não quebrar relatórios. */
rotasProdutos.delete('/produtos/:id', autenticar, requer('excluir_produto'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const u = usuarioDe(req);
  await transacao(async (c) => {
    const p = await c.query(`SELECT nome FROM produtos WHERE id = $1 FOR UPDATE`, [id]);
    if (!p.rowCount) throw naoEncontrado('Produto');
    const vendeu = await c.query(`SELECT 1 FROM venda_itens WHERE produto_id = $1 LIMIT 1`, [id]);
    if (vendeu.rowCount) {
      throw new ErroHttp(409, 'TEM_VENDAS', 'Este produto já teve vendas. Use "Desativar" em vez de excluir.');
    }
    await c.query(`DELETE FROM produtos WHERE id = $1`, [id]);
    await registrar(c, 'produto_excluido', u.id, id, { nome: p.rows[0].nome });
  });
  avisarEstoque([id], 'produto_excluido');
  res.json({ ok: true });
});

/** Alterar preço de venda de um lote. Motivo obrigatório; o preço antigo fica no histórico. */
rotasProdutos.patch('/lotes/:id/preco', autenticar, requer('alterar_preco'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const d = z
    .object({ vendaCentavos: z.number().int().positive(), motivo: z.string().trim().min(3, 'Informe o motivo') })
    .parse(req.body);
  const u = usuarioDe(req);
  const r = await transacao(async (c) => {
    const l = await c.query(`SELECT produto_id, numero, venda_centavos FROM lotes WHERE id = $1 FOR UPDATE`, [id]);
    if (!l.rowCount) throw naoEncontrado('Lote');
    const { produto_id, numero, venda_centavos } = l.rows[0];
    if (venda_centavos === d.vendaCentavos) return { produto_id, numero, mudou: false };
    await c.query(`UPDATE lotes SET venda_centavos = $2 WHERE id = $1`, [id, d.vendaCentavos]);
    await registrar(c, 'preco_alterado', u.id, produto_id, {
      loteId: id, lote: numero, deCentavos: venda_centavos, paraCentavos: d.vendaCentavos, motivo: d.motivo,
    });
    return { produto_id, numero, mudou: true, de: venda_centavos };
  });
  if (r.mudou) {
    avisarEstoque([r.produto_id], 'preco_alterado',
      `preço ${codigoLote(r.produto_id, r.numero)} ${reais(r.de!)} → ${reais(d.vendaCentavos)} · ${u.nome}`);
  }
  res.json({ ok: true });
});

/** Excluir um lote lançado errado. Só se nenhuma unidade dele foi vendida. */
rotasProdutos.delete('/lotes/:id', autenticar, requer('excluir_produto'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const u = usuarioDe(req);
  const r = await transacao(async (c) => {
    const l = await c.query(
      `SELECT produto_id, numero, quantidade_inicial, custo_centavos FROM lotes WHERE id = $1 FOR UPDATE`,
      [id],
    );
    if (!l.rowCount) throw naoEncontrado('Lote');
    const vendeu = await c.query(`SELECT 1 FROM venda_itens WHERE lote_id = $1 LIMIT 1`, [id]);
    if (vendeu.rowCount) {
      throw new ErroHttp(409, 'LOTE_COM_VENDAS', 'Este lote já teve vendas. Use "Ajustar quantidade" em vez de excluir.');
    }
    const { produto_id, numero, quantidade_inicial, custo_centavos } = l.rows[0];
    await c.query(`DELETE FROM lotes WHERE id = $1`, [id]);
    await registrar(c, 'lote_excluido', u.id, produto_id, {
      lote: numero, quantidade: quantidade_inicial, custoCentavos: custo_centavos,
    });
    return { produto_id, numero };
  });
  avisarEstoque([r.produto_id], 'lote_excluido', `lote ${codigoLote(r.produto_id, r.numero)} excluído · ${u.nome}`);
  res.json({ ok: true });
});

/** Ajuste de inventário (contagem física diferente do sistema). */
rotasProdutos.post('/lotes/:id/ajuste', autenticar, requer('editar_produto'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const d = z
    .object({ quantidade: z.number().int().min(0), motivo: z.string().trim().min(3, 'Informe o motivo') })
    .parse(req.body);
  const u = usuarioDe(req);
  const r = await transacao(async (c) => {
    const l = await c.query(`SELECT produto_id, numero, quantidade FROM lotes WHERE id = $1 FOR UPDATE`, [id]);
    if (!l.rowCount) throw naoEncontrado('Lote');
    const { produto_id, numero, quantidade } = l.rows[0];
    await c.query(`UPDATE lotes SET quantidade = $2 WHERE id = $1`, [id, d.quantidade]);
    await registrar(c, 'ajuste_estoque', u.id, produto_id, {
      loteId: id, lote: numero, de: quantidade, para: d.quantidade, motivo: d.motivo,
    });
    return { produto_id, numero, de: quantidade };
  });
  avisarEstoque([r.produto_id], 'ajuste_estoque',
    `ajuste ${codigoLote(r.produto_id, r.numero)} ${r.de} → ${d.quantidade} · ${u.nome}`);
  res.json({ ok: true });
});

/** Histórico completo do produto por ID: entradas, preços, vendas, ajustes, edições. */
rotasProdutos.get('/produtos/:id/historico', autenticar, requer('ver_estoque'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const verCusto = req.custoLiberado === true;
  const produto = await pool.query(`SELECT id, nome, cor, criado_em, ativo FROM produtos WHERE id = $1`, [id]);
  const eventos = await pool.query(
    `SELECT e.id, e.tipo, e.dados, e.criado_em, us.nome AS usuario, pe.nome AS perfil
     FROM eventos e LEFT JOIN usuarios us ON us.id = e.usuario_id LEFT JOIN perfis pe ON pe.id = us.perfil_id
     WHERE e.produto_id = $1 ORDER BY e.criado_em DESC, e.id DESC LIMIT 500`,
    [id],
  );
  if (!produto.rowCount && !eventos.rowCount) throw naoEncontrado('Produto');
  const lotes = await pool.query(
    `SELECT l.id, l.numero, l.quantidade_inicial, l.quantidade, l.custo_centavos, l.venda_centavos, l.criado_em,
            COALESCE((SELECT SUM(vi.quantidade) FROM venda_itens vi JOIN vendas v ON v.id = vi.venda_id
                      WHERE vi.lote_id = l.id AND v.status = 'concluida'), 0)::int AS vendidos,
            e.tipo AS origem, e.nf_numero, e.fornecedor_nome, e.data_compra
     FROM lotes l LEFT JOIN entradas e ON e.id = l.entrada_id
     WHERE l.produto_id = $1 ORDER BY l.numero`,
    [id],
  );
  const esconder = ['custoCentavos', 'deCusto', 'paraCusto'];
  res.json({
    produto: produto.rows[0] ? { ...produto.rows[0], codigo: formatarId(id) } : { id, codigo: formatarId(id), excluido: true },
    lotes: lotes.rows.map((l) => ({
      id: l.id,
      numero: l.numero,
      codigo: codigoLote(id, l.numero),
      entrou: l.quantidade_inicial,
      resta: l.quantidade,
      vendidos: l.vendidos,
      vendaCentavos: l.venda_centavos,
      origem: l.origem === 'xml' ? `NF ${l.nf_numero ?? ''}`.trim() : 'manual',
      fornecedor: l.fornecedor_nome,
      dataCompra: l.data_compra,
      criadoEm: l.criado_em,
      ...(verCusto ? { custoCentavos: l.custo_centavos, lucroUnitCentavos: l.venda_centavos - l.custo_centavos } : {}),
    })),
    eventos: eventos.rows.map((e) => {
      const dados = { ...e.dados };
      if (!verCusto) for (const k of esconder) delete dados[k];
      return { id: e.id, tipo: e.tipo, dados, quando: e.criado_em, usuario: e.usuario, perfil: e.perfil };
    }),
  });
});

/** Últimas movimentações da loja (painel do Estoque). */
rotasProdutos.get('/movimentacoes', autenticar, requer('ver_estoque'), async (req, res) => {
  const limite = Math.min(200, Number(req.query.limite ?? 50) || 50);
  const r = await pool.query(
    `SELECT e.id, e.tipo, e.produto_id, e.dados, e.criado_em, us.nome AS usuario
     FROM eventos e LEFT JOIN usuarios us ON us.id = e.usuario_id
     ORDER BY e.criado_em DESC, e.id DESC LIMIT $1`,
    [limite],
  );
  const verCusto = req.custoLiberado === true;
  res.json(
    r.rows.map((e) => {
      const dados = { ...e.dados };
      if (!verCusto) delete dados.custoCentavos;
      return { ...e, dados, codigo: e.produto_id ? formatarId(e.produto_id) : null };
    }),
  );
});
