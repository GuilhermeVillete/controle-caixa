/**
 * Apaga TODOS os dados de estoque e vendas (produtos, lotes, entradas, vendas, caixas e histórico).
 * Mantém os usuários e os perfis. Use para começar do zero depois dos testes.
 * Rode com:  npm run limpar
 */
import { createInterface } from 'node:readline/promises';
import { pool } from '../db.js';
import { aplicarMigracoes } from '../lib/migracoes.js';

async function main() {
  await aplicarMigracoes();
  const n = await pool.query(
    `SELECT (SELECT COUNT(*) FROM produtos)::int AS produtos, (SELECT COUNT(*) FROM vendas)::int AS vendas`,
  );
  console.log(`\nIsto vai APAGAR ${n.rows[0].produtos} produto(s), ${n.rows[0].vendas} venda(s), todos os lotes,`);
  console.log('entradas, caixas e o histórico. Usuários e perfis continuam.\n');
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  const r = (await rl.question('Para confirmar, digite LIMPAR: ')).trim();
  rl.close();
  if (r !== 'LIMPAR') {
    console.log('Cancelado. Nada foi apagado.');
    return;
  }
  // TRUNCATE não passa pela trava do histórico (que bloqueia apagar linha por linha)
  await pool.query(`TRUNCATE venda_itens, vendas, movimentos_caixa, sessoes_caixa, lotes, vinculos_fornecedor,
                    entradas, produtos, eventos RESTART IDENTITY CASCADE`);
  console.log('\nPronto: estoque zerado. O próximo produto cadastrado será o 000001.');
}

main()
  .catch((e) => {
    console.error('Falhou:', e.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
