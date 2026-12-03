/**
 * Coloca os produtos de exemplo do esboço no banco (com lotes L1/L2), para testar.
 * Rode com:  npm run exemplo   (precisa ter rodado "npm run setup" antes)
 */
import { pool, transacao } from '../db.js';
import { registrar } from '../lib/historico.js';

// [nome, mínimo, [[quantidade, custo, venda], ...lotes]]  valores em reais
const produtos: [string, number, [number, number, number][]][] = [
  ['Cabo HDMI 2.0 2m', 10, [[20, 12.0, 19.9], [14, 12.49, 20.9]]],
  ['Pasta térmica 4g', 15, [[52, 8.5, 15.0]]],
  ['SSD SATA 480GB', 5, [[7, 135.0, 189.9]]],
  ['Controle DualSense PS5', 4, [[1, 300.0, 449.0], [1, 325.0, 469.9]]],
  ['Fonte ATX 500W', 3, [[5, 189.0, 259.9]]],
  ['Memória DDR4 8GB 3200', 6, [[12, 98.0, 139.9]]],
  ['Analógico PS5 (par)', 20, [[18, 9.0, 25.0]]],
  ['Bateria controle Xbox', 5, [[3, 22.0, 39.9]]],
];
const c = (r: number) => Math.round(r * 100);

async function main() {
  const adm = await pool.query(
    `SELECT u.id FROM usuarios u JOIN perfis p ON p.id = u.perfil_id WHERE p.nome = 'Adm' ORDER BY u.id LIMIT 1`,
  );
  if (!adm.rowCount) throw new Error('Rode "npm run setup" primeiro.');
  const uid = adm.rows[0].id as number;
  const ja = await pool.query(`SELECT COUNT(*)::int AS n FROM produtos`);
  if (ja.rows[0].n > 0) {
    console.log('Já existem produtos no banco. Não vou duplicar.');
    return;
  }
  await transacao(async (t) => {
    const e = await t.query<{ id: number }>(
      `INSERT INTO entradas (tipo, fornecedor_nome, usuario_id) VALUES ('manual', 'Exemplo', $1) RETURNING id`,
      [uid],
    );
    for (const [nome, minimo, lotes] of produtos) {
      const p = await t.query<{ id: number }>(
        `INSERT INTO produtos (nome, estoque_minimo, criado_por) VALUES ($1, $2, $3) RETURNING id`,
        [nome, minimo, uid],
      );
      await registrar(t, 'cadastro', uid, p.rows[0].id, { nome, exemplo: true });
      let n = 0;
      for (const [qtd, custo, venda] of lotes) {
        n++;
        await t.query(
          `INSERT INTO lotes (produto_id, numero, quantidade_inicial, quantidade, custo_centavos, venda_centavos, entrada_id)
           VALUES ($1, $2, $3, $3, $4, $5, $6)`,
          [p.rows[0].id, n, qtd, c(custo), c(venda), e.rows[0].id],
        );
        await registrar(t, 'entrada', uid, p.rows[0].id, {
          lote: n, quantidade: qtd, custoCentavos: c(custo), vendaCentavos: c(venda), origem: 'manual', exemplo: true,
        });
      }
    }
  });
  console.log(`${produtos.length} produtos de exemplo criados.`);
}

main()
  .catch((e) => {
    console.error('Falhou:', e.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
