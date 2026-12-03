import { readdirSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pool } from '../db.js';

/** Roda todos os arquivos sql/*.sql em ordem. Todos podem rodar mais de uma vez sem estragar nada. */
export async function aplicarMigracoes() {
  const pasta = resolve(process.cwd(), 'sql');
  const arquivos = readdirSync(pasta).filter((f) => f.endsWith('.sql')).sort();
  for (const f of arquivos) {
    await pool.query(readFileSync(resolve(pasta, f), 'utf8'));
  }
  return arquivos.length;
}
