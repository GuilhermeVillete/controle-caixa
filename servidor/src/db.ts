import pg from 'pg';
import { config } from './config.js';

// BIGINT (centavos, contagens) chega como número. Cabe com folga até R$ 90 trilhões.
pg.types.setTypeParser(20, (v) => Number(v));
// NUMERIC (margem) também como número
pg.types.setTypeParser(1700, (v) => Number(v));

export const pool = new pg.Pool({ connectionString: config.databaseUrl });
export type Cliente = pg.PoolClient;

/** Roda tudo dentro de uma transação: ou grava tudo, ou nada. */
export async function transacao<T>(fn: (c: Cliente) => Promise<T>): Promise<T> {
  const c = await pool.connect();
  try {
    await c.query('BEGIN');
    const resultado = await fn(c);
    await c.query('COMMIT');
    return resultado;
  } catch (e) {
    await c.query('ROLLBACK');
    throw e;
  } finally {
    c.release();
  }
}

/** Função de consulta genérica: serve tanto para o pool quanto para uma transação aberta. */
export type Consulta = (texto: string, params?: unknown[]) => Promise<pg.QueryResult<any>>;
export const consultaPool: Consulta = (t, p) => pool.query(t, p);
export const consultaDe = (c: Cliente): Consulta => (t, p) => c.query(t, p);
