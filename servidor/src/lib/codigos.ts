import { createHash, randomInt } from 'node:crypto';
import type { Cliente } from '../db.js';
import { ErroHttp } from './erros.js';

export type TipoCodigo = 'verificar_email' | 'novo_dispositivo' | 'recuperar_senha';

const MAX_TENTATIVAS = 5;
const ESPERA_REENVIO_SEG = 60;

const hash = (usuarioId: number, codigo: string) =>
  createHash('sha256').update(`${usuarioId}:${codigo}`).digest('hex');

/** Gera um código de 6 dígitos novo (invalida os anteriores do mesmo tipo). */
export async function criarCodigo(
  c: Cliente,
  usuarioId: number,
  tipo: TipoCodigo,
  opcoes: { dispositivoId?: string; minutos?: number } = {},
): Promise<string> {
  const ultimo = await c.query<{ seg: number }>(
    `SELECT EXTRACT(EPOCH FROM (now() - criado_em))::int AS seg FROM codigos
     WHERE usuario_id = $1 AND tipo = $2 ORDER BY criado_em DESC LIMIT 1`,
    [usuarioId, tipo],
  );
  if (ultimo.rows[0] && ultimo.rows[0].seg < ESPERA_REENVIO_SEG) {
    throw new ErroHttp(429, 'AGUARDE_REENVIO', `Aguarde ${ESPERA_REENVIO_SEG - ultimo.rows[0].seg}s para pedir outro código.`);
  }
  await c.query(`UPDATE codigos SET usado = TRUE WHERE usuario_id = $1 AND tipo = $2 AND usado = FALSE`, [usuarioId, tipo]);
  const codigo = String(randomInt(0, 1_000_000)).padStart(6, '0');
  await c.query(
    `INSERT INTO codigos (usuario_id, tipo, codigo_hash, dispositivo_id, expira_em)
     VALUES ($1, $2, $3, $4, now() + ($5 || ' minutes')::interval)`,
    [usuarioId, tipo, hash(usuarioId, codigo), opcoes.dispositivoId ?? null, String(opcoes.minutos ?? 10)],
  );
  return codigo;
}

/** Confere o código. Errou 5 vezes: o código morre e precisa pedir outro. */
export async function validarCodigo(
  c: Cliente,
  usuarioId: number,
  tipo: TipoCodigo,
  codigo: string,
  dispositivoId?: string,
): Promise<void> {
  const r = await c.query<{ id: number; codigo_hash: string; tentativas: number; dispositivo_id: string | null }>(
    `SELECT id, codigo_hash, tentativas, dispositivo_id FROM codigos
     WHERE usuario_id = $1 AND tipo = $2 AND usado = FALSE AND expira_em > now()
     ORDER BY criado_em DESC LIMIT 1 FOR UPDATE`,
    [usuarioId, tipo],
  );
  const linha = r.rows[0];
  if (!linha) throw new ErroHttp(400, 'CODIGO_EXPIRADO', 'Código expirado ou inexistente. Peça um novo.');
  if (linha.tentativas >= MAX_TENTATIVAS) {
    await c.query(`UPDATE codigos SET usado = TRUE WHERE id = $1`, [linha.id]);
    throw new ErroHttp(429, 'MUITAS_TENTATIVAS', 'Muitas tentativas erradas. Peça um novo código.');
  }
  const confere =
    linha.codigo_hash === hash(usuarioId, codigo.replace(/\D/g, '')) &&
    (!linha.dispositivo_id || linha.dispositivo_id === dispositivoId);
  if (!confere) {
    await c.query(`UPDATE codigos SET tentativas = tentativas + 1 WHERE id = $1`, [linha.id]);
    throw new ErroHttp(400, 'CODIGO_INVALIDO', `Código incorreto. Restam ${MAX_TENTATIVAS - linha.tentativas - 1} tentativas.`);
  }
  await c.query(`UPDATE codigos SET usado = TRUE WHERE id = $1`, [linha.id]);
}
