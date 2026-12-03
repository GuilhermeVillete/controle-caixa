import { Router } from 'express';
import { z } from 'zod';
import { pool, transacao } from '../db.js';
import { autenticar, pode, requer, usuarioDe } from '../lib/autenticacao.js';
import { codigoLote, formatarId, reais } from '../lib/dinheiro.js';
import { ErroHttp, naoEncontrado } from '../lib/erros.js';
import { registrar } from '../lib/historico.js';
import { avisarEstoque } from '../lib/tempoReal.js';

export const rotasVendas = Router();

const idParam = z.coerce.number().int().positive();

/**
 * Registrar venda.
 * - Baixa SEMPRE do lote mais antigo (L1 antes do L2), cobrando o preço de cada lote.
 * - Trava as linhas no banco: dois aparelhos não conseguem vender a mesma última unidade.
 * - clienteUuid é gerado no aparelho: se a internet cair e o app reenviar, a venda não duplica.
 */
rotasVendas.post('/vendas', autenticar, requer('registrar_venda'), async (req, res) => {
  const d = z
    .object({
      clienteUuid: z.string().uuid(),
      itens: z.array(z.object({ produtoId: z.number().int().positive(), quantidade: z.number().int().positive() })).min(1),
      descontoCentavos: z.number().int().min(0).default(0),
      formaPagamento: z.enum(['dinheiro', 'pix', 'debito', 'credito']),
      dispositivo: z.string().trim().max(80).optional(),
      feitaEm: z.string().datetime().optional(), // venda feita sem internet: horário real dela
    })
    .parse(req.body);
  const u = usuarioDe(req);

  const ja = await pool.query(`SELECT id FROM vendas WHERE cliente_uuid = $1`, [d.clienteUuid]);
  if (ja.rowCount) {
    res.json(await carregarVenda(ja.rows[0].id, true));
    return;
  }

  // Junta itens repetidos e ordena por produto (ordem fixa evita travamento entre duas vendas)
  const porProduto = new Map<number, number>();
  for (const i of d.itens) porProduto.set(i.produtoId, (porProduto.get(i.produtoId) ?? 0) + i.quantidade);
  const pedidos = [...porProduto.entries()].sort((a, b) => a[0] - b[0]);

  const r = await transacao(async (c) => {
    const sessao = await c.query(`SELECT id FROM sessoes_caixa WHERE usuario_id = $1 AND fechado_em IS NULL`, [u.id]);
    if (!sessao.rowCount) throw new ErroHttp(409, 'CAIXA_FECHADO', 'Abra o caixa antes de vender.');

    const itens: { produtoId: number; nome: string; loteId: number; lote: number; quantidade: number; preco: number; custo: number }[] = [];
    const faltas: { produtoId: number; codigo: string; nome: string; pedido: number; disponivel: number }[] = [];

    for (const [produtoId, quantidade] of pedidos) {
      const p = await c.query(`SELECT nome, ativo FROM produtos WHERE id = $1`, [produtoId]);
      if (!p.rowCount || !p.rows[0].ativo) {
        throw new ErroHttp(409, 'PRODUTO_INATIVO', `Produto ${formatarId(produtoId)} não está disponível para venda.`);
      }
      const lotes = await c.query<{ id: number; numero: number; quantidade: number; venda_centavos: number; custo_centavos: number }>(
        `SELECT id, numero, quantidade, venda_centavos, custo_centavos FROM lotes
         WHERE produto_id = $1 AND quantidade > 0 ORDER BY numero FOR UPDATE`,
        [produtoId],
      );
      const disponivel = lotes.rows.reduce((s, l) => s + l.quantidade, 0);
      if (disponivel < quantidade) {
        faltas.push({ produtoId, codigo: formatarId(produtoId), nome: p.rows[0].nome, pedido: quantidade, disponivel });
        continue;
      }
      let resta = quantidade;
      for (const l of lotes.rows) {
        if (resta === 0) break;
        const tira = Math.min(resta, l.quantidade);
        itens.push({ produtoId, nome: p.rows[0].nome, loteId: l.id, lote: l.numero, quantidade: tira,
          preco: l.venda_centavos, custo: l.custo_centavos });
        resta -= tira;
      }
    }
    if (faltas.length) {
      throw new ErroHttp(409, 'ESTOQUE_INSUFICIENTE', 'Estoque insuficiente para um ou mais produtos.', faltas);
    }

    const subtotal = itens.reduce((s, i) => s + i.preco * i.quantidade, 0);
    const maxDesconto = Math.floor((subtotal * (u.permissoes.desconto_max ?? 0)) / 100);
    if (d.descontoCentavos > maxDesconto) {
      throw new ErroHttp(403, 'DESCONTO_ACIMA',
        `Seu perfil permite até ${u.permissoes.desconto_max}% de desconto (${reais(maxDesconto)}).`);
    }
    const total = subtotal - d.descontoCentavos;
    const feitaEm = d.feitaEm && new Date(d.feitaEm) <= new Date() ? d.feitaEm : null;

    const v = await c.query<{ id: number }>(
      `INSERT INTO vendas (cliente_uuid, sessao_id, usuario_id, dispositivo, subtotal_centavos, desconto_centavos,
                           total_centavos, forma_pagamento, criado_em)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, COALESCE($9::timestamptz, now())) RETURNING id`,
      [d.clienteUuid, sessao.rows[0].id, u.id, d.dispositivo ?? null, subtotal, d.descontoCentavos, total,
        d.formaPagamento, feitaEm],
    );
    const vendaId = v.rows[0].id;
    for (const i of itens) {
      await c.query(`UPDATE lotes SET quantidade = quantidade - $2 WHERE id = $1`, [i.loteId, i.quantidade]);
      await c.query(
        `INSERT INTO venda_itens (venda_id, produto_id, lote_id, quantidade, preco_unit_centavos, custo_unit_centavos)
         VALUES ($1, $2, $3, $4, $5, $6)`,
        [vendaId, i.produtoId, i.loteId, i.quantidade, i.preco, i.custo],
      );
    }
    for (const [produtoId] of pedidos) {
      const doProduto = itens.filter((i) => i.produtoId === produtoId);
      await registrar(c, 'venda', u.id, produtoId, {
        vendaId,
        lotes: doProduto.map((i) => ({ lote: i.lote, quantidade: i.quantidade, precoCentavos: i.preco })),
        dispositivo: d.dispositivo ?? null,
      });
    }
    return { vendaId, itens, total };
  });

  const resumo = r.itens.map((i) => `−${i.quantidade} ${codigoLote(i.produtoId, i.lote)}`).join(', ');
  avisarEstoque(pedidos.map(([id]) => id), 'venda', `venda #${r.vendaId} ${resumo} · ${d.dispositivo ?? u.nome}`);
  res.status(201).json(await carregarVenda(r.vendaId, false));
});

async function carregarVenda(id: number, repetida: boolean) {
  const v = await pool.query(
    `SELECT v.*, u.nome AS vendedor FROM vendas v JOIN usuarios u ON u.id = v.usuario_id WHERE v.id = $1`,
    [id],
  );
  if (!v.rowCount) throw naoEncontrado('Venda');
  const itens = await pool.query(
    `SELECT vi.produto_id, p.nome, l.numero AS lote, vi.quantidade, vi.preco_unit_centavos
     FROM venda_itens vi JOIN produtos p ON p.id = vi.produto_id JOIN lotes l ON l.id = vi.lote_id
     WHERE vi.venda_id = $1 ORDER BY vi.id`,
    [id],
  );
  const x = v.rows[0];
  return {
    id: x.id,
    repetida, // true = o app reenviou uma venda que já tinha chegado
    status: x.status,
    vendedor: x.vendedor,
    formaPagamento: x.forma_pagamento,
    subtotalCentavos: x.subtotal_centavos,
    descontoCentavos: x.desconto_centavos,
    totalCentavos: x.total_centavos,
    criadoEm: x.criado_em,
    itens: itens.rows.map((i) => ({
      produtoId: i.produto_id,
      codigo: codigoLote(i.produto_id, i.lote),
      nome: i.nome,
      quantidade: i.quantidade,
      precoUnitCentavos: i.preco_unit_centavos,
    })),
  };
}

/** Cancelar venda: devolve as unidades para os mesmos lotes de onde saíram. */
rotasVendas.post('/vendas/:id/cancelar', autenticar, requer('cancelar_venda'), async (req, res) => {
  const id = idParam.parse(req.params.id);
  const d = z.object({ motivo: z.string().trim().min(3, 'Informe o motivo') }).parse(req.body);
  const u = usuarioDe(req);
  const produtos = await transacao(async (c) => {
    const v = await c.query(`SELECT status FROM vendas WHERE id = $1 FOR UPDATE`, [id]);
    if (!v.rowCount) throw naoEncontrado('Venda');
    if (v.rows[0].status === 'cancelada') throw new ErroHttp(409, 'JA_CANCELADA', 'Esta venda já foi cancelada.');
    const itens = await c.query<{ produto_id: number; lote_id: number; quantidade: number }>(
      `SELECT produto_id, lote_id, quantidade FROM venda_itens WHERE venda_id = $1 ORDER BY lote_id`,
      [id],
    );
    for (const i of itens.rows) {
      await c.query(`UPDATE lotes SET quantidade = quantidade + $2 WHERE id = $1`, [i.lote_id, i.quantidade]);
    }
    await c.query(
      `UPDATE vendas SET status = 'cancelada', cancelada_em = now(), cancelada_por = $2, motivo_cancelamento = $3 WHERE id = $1`,
      [id, u.id, d.motivo],
    );
    const ids = [...new Set(itens.rows.map((i) => i.produto_id))];
    for (const pid of ids) await registrar(c, 'venda_cancelada', u.id, pid, { vendaId: id, motivo: d.motivo });
    return ids;
  });
  avisarEstoque(produtos, 'venda_cancelada', `venda #${id} cancelada · ${u.nome}`);
  res.json({ ok: true });
});

/** Lista de vendas. Quem não vê relatórios só enxerga as próprias. ?de=2026-12-01&ate=2026-12-02 */
rotasVendas.get('/vendas', autenticar, async (req, res) => {
  const u = usuarioDe(req);
  const de = typeof req.query.de === 'string' ? req.query.de : null;
  const ate = typeof req.query.ate === 'string' ? req.query.ate : null;
  const todas = pode(u, 'ver_relatorios');
  const r = await pool.query(
    `SELECT v.id, v.status, v.total_centavos, v.forma_pagamento, v.criado_em, v.dispositivo, us.nome AS vendedor
     FROM vendas v JOIN usuarios us ON us.id = v.usuario_id
     WHERE ($1::boolean OR v.usuario_id = $2)
       AND ($3::date IS NULL OR v.criado_em >= $3::date)
       AND ($4::date IS NULL OR v.criado_em < $4::date + 1)
     ORDER BY v.criado_em DESC LIMIT 500`,
    [todas, u.id, de, ate],
  );
  res.json(r.rows);
});

/** Resumo do dia (painel "Caixa de hoje"). Só para quem vê relatórios, pois mostra custo e lucro. */
rotasVendas.get('/relatorios/hoje', autenticar, requer('ver_relatorios'), async (_req, res) => {
  const r = await pool.query(
    `SELECT COUNT(DISTINCT v.id)::int AS vendas,
            COALESCE(SUM(vi.quantidade * vi.preco_unit_centavos), 0) AS bruto_centavos,
            COALESCE(SUM(vi.quantidade * vi.custo_unit_centavos), 0) AS custo_centavos
     FROM vendas v JOIN venda_itens vi ON vi.venda_id = v.id
     WHERE v.status = 'concluida' AND v.criado_em >= date_trunc('day', now())`,
  );
  const descontos = await pool.query(
    `SELECT COALESCE(SUM(desconto_centavos), 0) AS d FROM vendas
     WHERE status = 'concluida' AND criado_em >= date_trunc('day', now())`,
  );
  const x = r.rows[0];
  const vendido = x.bruto_centavos - descontos.rows[0].d;
  res.json({
    vendas: x.vendas,
    vendidoCentavos: vendido,
    custoCentavos: x.custo_centavos,
    lucroBrutoCentavos: vendido - x.custo_centavos,
  });
});
