import { Router } from 'express';
import fxp from 'fast-xml-parser';
import { z } from 'zod';
import { config } from '../config.js';
import { pool, transacao, type Cliente } from '../db.js';
import { autenticar, requer, usuarioDe } from '../lib/autenticacao.js';
import { codigoLote, formatarId, paraCentavos, reais, sugerido } from '../lib/dinheiro.js';
import { ErroHttp } from '../lib/erros.js';
import { registrar } from '../lib/historico.js';
import { avisarEstoque } from '../lib/tempoReal.js';

export const rotasEntradas = Router();

const parser = new fxp.XMLParser({
  ignoreAttributes: false,
  attributeNamePrefix: '@_',
  parseTagValue: false, // mantém tudo como texto (código de barras não perde zero à esquerda)
  removeNSPrefix: true,
});

const comoLista = <T>(v: T | T[] | undefined): T[] => (v === undefined ? [] : Array.isArray(v) ? v : [v]);
const texto = (v: unknown) => (v === undefined || v === null ? '' : String(v).trim());

/** Lê o XML da NF-e e devolve os itens já ligados aos produtos quando possível. Não grava nada. */
rotasEntradas.post('/entradas/ler-xml', autenticar, requer('entrada_mercadoria'), async (req, res) => {
  const xml = typeof req.body === 'string' ? req.body : texto((req.body as { xml?: string })?.xml);
  if (!xml.includes('<')) throw new ErroHttp(400, 'XML_VAZIO', 'Envie o conteúdo do arquivo XML da nota.');

  let doc: any;
  try {
    doc = parser.parse(xml);
  } catch {
    throw new ErroHttp(400, 'XML_INVALIDO', 'Não consegui ler este arquivo. Ele é o XML da NF-e?');
  }
  const inf = doc?.nfeProc?.NFe?.infNFe ?? doc?.NFe?.infNFe;
  if (!inf) throw new ErroHttp(400, 'XML_INVALIDO', 'Este XML não parece ser uma NF-e.');

  const chave = texto(inf['@_Id']).replace(/^NFe/, '') || null;
  const cnpj = texto(inf.emit?.CNPJ || inf.emit?.CPF);
  const jaImportada = chave
    ? Boolean((await pool.query(`SELECT 1 FROM entradas WHERE nf_chave = $1`, [chave])).rowCount)
    : false;

  const itens = [];
  for (const det of comoLista(inf.det)) {
    const prod = (det as any).prod ?? {};
    const codigoFornecedor = texto(prod.cProd);
    const ean = texto(prod.cEAN);
    const eanValido = /^\d{8,14}$/.test(ean) ? ean : null;
    const qtd = Number(texto(prod.qCom));
    const custo = paraCentavos(Number(texto(prod.vUnCom)));

    // 1º: vínculo já salvo com este fornecedor; 2º: código de barras
    let produto: { id: number; nome: string; margem_padrao: number } | undefined;
    if (cnpj && codigoFornecedor) {
      const v = await pool.query(
        `SELECT p.id, p.nome, p.margem_padrao FROM vinculos_fornecedor vf JOIN produtos p ON p.id = vf.produto_id
         WHERE vf.fornecedor_cnpj = $1 AND vf.codigo_fornecedor = $2`,
        [cnpj, codigoFornecedor],
      );
      produto = v.rows[0];
    }
    if (!produto && eanValido) {
      const v = await pool.query(`SELECT id, nome, margem_padrao FROM produtos WHERE barras = $1`, [eanValido]);
      produto = v.rows[0];
    }
    itens.push({
      codigoFornecedor,
      ean: eanValido,
      descricao: texto(prod.xProd),
      unidade: texto(prod.uCom),
      quantidade: Math.round(qtd),
      quantidadeFracionada: !Number.isInteger(qtd),
      custoCentavos: custo,
      produtoId: produto?.id ?? null,
      produtoNome: produto?.nome ?? null,
      sugeridoCentavos: sugerido(custo, produto?.margem_padrao ?? config.margemPadrao),
    });
  }

  res.json({
    chave,
    numero: texto(inf.ide?.nNF),
    serie: texto(inf.ide?.serie),
    emissao: texto(inf.ide?.dhEmi || inf.ide?.dEmi),
    fornecedor: { cnpj: cnpj || null, nome: texto(inf.emit?.xNome) || null },
    jaImportada,
    semVinculo: itens.filter((i) => !i.produtoId).length,
    itens,
  });
});

const itemEntrada = z
  .object({
    produtoId: z.number().int().positive().optional(),
    novoProduto: z
      .object({
        nome: z.string().trim().min(2),
        barras: z.string().trim().min(1).nullable().optional(),
        categoria: z.string().trim().nullable().optional(),
        cor: z.string().trim().nullable().optional(),
        estoqueMinimo: z.number().int().min(0).optional(),
      })
      .optional(),
    quantidade: z.number().int().positive(),
    custoCentavos: z.number().int().min(0),
    vendaCentavos: z.number().int().positive().optional(), // sem informar = sugerido (custo + margem)
    codigoFornecedor: z.string().trim().optional(),
  })
  .refine((i) => Boolean(i.produtoId) !== Boolean(i.novoProduto), {
    message: 'Cada item precisa de produtoId OU novoProduto',
  });

/** Confirma a entrada: cada item vira um lote novo (L1, L2, L3...) com custo e preço próprios. */
rotasEntradas.post('/entradas', autenticar, requer('entrada_mercadoria'), async (req, res) => {
  const d = z
    .object({
      tipo: z.enum(['manual', 'xml']),
      fornecedorNome: z.string().trim().optional(),
      fornecedorCnpj: z.string().trim().optional(),
      nfNumero: z.string().trim().optional(),
      nfSerie: z.string().trim().optional(),
      nfChave: z.string().trim().optional(),
      dataCompra: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Data da compra inválida').optional(),
      itens: z.array(itemEntrada).min(1),
    })
    .parse(req.body);
  const u = usuarioDe(req);
  const margemPadrao = config.margemPadrao;

  const resultado = await transacao(async (c) => {
    if (d.nfChave) {
      const ja = await c.query(`SELECT id FROM entradas WHERE nf_chave = $1`, [d.nfChave]);
      if (ja.rowCount) throw new ErroHttp(409, 'NOTA_JA_IMPORTADA', 'Esta nota fiscal já foi lançada.');
    }
    const total = d.itens.reduce((s, i) => s + i.custoCentavos * i.quantidade, 0);
    const ent = await c.query<{ id: number }>(
      `INSERT INTO entradas (tipo, fornecedor_nome, fornecedor_cnpj, nf_numero, nf_serie, nf_chave, total_centavos, usuario_id, data_compra)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, COALESCE($9::date, CURRENT_DATE)) RETURNING id`,
      [d.tipo, d.fornecedorNome ?? null, d.fornecedorCnpj ?? null, d.nfNumero ?? null, d.nfSerie ?? null,
        d.nfChave ?? null, total, u.id, d.dataCompra ?? null],
    );
    const entradaId = ent.rows[0].id;
    const origem = d.nfNumero ? `NF ${d.nfNumero}` : 'manual';
    const lotesCriados = [];

    for (const item of d.itens) {
      const produtoId = item.produtoId ?? (await criarProduto(c, item.novoProduto!, u.id, margemPadrao));
      // Trava o produto para numerar o lote sem conflito com outra entrada ao mesmo tempo
      const p = await c.query(`SELECT margem_padrao FROM produtos WHERE id = $1 FOR UPDATE`, [produtoId]);
      if (!p.rowCount) throw new ErroHttp(404, 'NAO_ENCONTRADO', `Produto ${formatarId(produtoId)} não encontrado.`);
      const prox = await c.query<{ n: number }>(
        `SELECT COALESCE(MAX(numero), 0) + 1 AS n FROM lotes WHERE produto_id = $1`,
        [produtoId],
      );
      const numero = prox.rows[0].n;
      const venda = item.vendaCentavos ?? sugerido(item.custoCentavos, p.rows[0].margem_padrao);
      const lote = await c.query<{ id: number }>(
        `INSERT INTO lotes (produto_id, numero, quantidade_inicial, quantidade, custo_centavos, venda_centavos, entrada_id)
         VALUES ($1, $2, $3, $3, $4, $5, $6) RETURNING id`,
        [produtoId, numero, item.quantidade, item.custoCentavos, venda, entradaId],
      );
      if (d.fornecedorCnpj && item.codigoFornecedor) {
        await c.query(
          `INSERT INTO vinculos_fornecedor (fornecedor_cnpj, codigo_fornecedor, produto_id) VALUES ($1, $2, $3)
           ON CONFLICT (fornecedor_cnpj, codigo_fornecedor) DO UPDATE SET produto_id = EXCLUDED.produto_id`,
          [d.fornecedorCnpj, item.codigoFornecedor, produtoId],
        );
      }
      await registrar(c, 'entrada', u.id, produtoId, {
        entradaId, loteId: lote.rows[0].id, lote: numero, quantidade: item.quantidade,
        custoCentavos: item.custoCentavos, vendaCentavos: venda, origem, fornecedor: d.fornecedorNome ?? null,
        dataCompra: d.dataCompra ?? null,
      });
      lotesCriados.push({ produtoId, codigo: codigoLote(produtoId, numero), quantidade: item.quantidade, vendaCentavos: venda });
    }
    return { entradaId, total, lotesCriados };
  });

  avisarEstoque(
    resultado.lotesCriados.map((l) => l.produtoId),
    'entrada',
    `entrada ${origemTexto(d.nfNumero)} · ${resultado.lotesCriados.length} lote(s) · ${reais(resultado.total)} · ${u.nome}`,
  );
  res.status(201).json(resultado);
});

const origemTexto = (nf?: string) => (nf ? `NF ${nf}` : 'manual');

async function criarProduto(
  c: Cliente,
  p: { nome: string; barras?: string | null; categoria?: string | null; cor?: string | null; estoqueMinimo?: number },
  usuarioId: number,
  margem: number,
): Promise<number> {
  const r = await c.query<{ id: number }>(
    `INSERT INTO produtos (nome, barras, categoria, estoque_minimo, margem_padrao, criado_por, cor)
     VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id`,
    [p.nome, p.barras ?? null, p.categoria ?? null, p.estoqueMinimo ?? 0, margem, usuarioId, p.cor ?? null],
  );
  await registrar(c, 'cadastro', usuarioId, r.rows[0].id, { nome: p.nome, viaEntrada: true });
  return r.rows[0].id;
}

rotasEntradas.get('/entradas', autenticar, requer('entrada_mercadoria'), async (_req, res) => {
  const r = await pool.query(
    `SELECT e.id, e.tipo, e.fornecedor_nome, e.nf_numero, e.total_centavos, e.criado_em, u.nome AS usuario,
            (SELECT COUNT(*) FROM lotes l WHERE l.entrada_id = e.id)::int AS lotes
     FROM entradas e JOIN usuarios u ON u.id = e.usuario_id ORDER BY e.criado_em DESC LIMIT 100`,
  );
  res.json(r.rows);
});
