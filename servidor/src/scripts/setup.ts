/**
 * Prepara o banco: cria as tabelas, os perfis espelho (Adm, Gerente, Vendedor) e o primeiro Adm.
 * Rode com:  npm run setup
 */
import bcrypt from 'bcryptjs';
import { createInterface } from 'node:readline/promises';
import { pool } from '../db.js';
import { aplicarMigracoes } from '../lib/migracoes.js';
import { PERFIS_PADRAO } from '../lib/permissoes.js';

async function main() {
  const n = await aplicarMigracoes();
  console.log(`Tabelas: ok (${n} arquivo(s) SQL)`);

  for (const [nome, permissoes] of Object.entries(PERFIS_PADRAO)) {
    await pool.query(
      `INSERT INTO perfis (nome, permissoes, sistema) VALUES ($1, $2, TRUE) ON CONFLICT (nome) DO NOTHING`,
      [nome, JSON.stringify(permissoes)],
    );
  }
  console.log('Perfis espelho Adm, Gerente e Vendedor: ok');

  const adm = await pool.query(
    `SELECT u.email FROM usuarios u JOIN perfis p ON p.id = u.perfil_id WHERE p.nome = 'Adm' AND u.status = 'ativo' LIMIT 1`,
  );
  if (adm.rowCount) {
    console.log(`Já existe Adm (${adm.rows[0].email}). Nada mais a fazer.`);
    return;
  }

  console.log('\nVamos criar o primeiro Adm (dono da loja).');
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  const nome = (await rl.question('Nome: ')).trim();
  const email = (await rl.question('E-mail: ')).trim().toLowerCase();
  let senha = '';
  while (senha.length < 8) senha = await rl.question('Senha (mín. 8 caracteres): ');
  rl.close();

  const perfil = await pool.query(`SELECT id FROM perfis WHERE nome = 'Adm'`);
  await pool.query(
    `INSERT INTO usuarios (nome, email, senha_hash, perfil_id, status, email_verificado)
     VALUES ($1, $2, $3, $4, 'ativo', TRUE)
     ON CONFLICT (email) DO UPDATE SET perfil_id = EXCLUDED.perfil_id, status = 'ativo', email_verificado = TRUE,
       senha_hash = EXCLUDED.senha_hash`,
    [nome, email, await bcrypt.hash(senha, 10), perfil.rows[0].id],
  );
  console.log(`\nAdm criado: ${email}. No primeiro login em cada aparelho chega um código no e-mail.`);
}

main()
  .catch((e) => {
    console.error('\nFalhou:', e.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
