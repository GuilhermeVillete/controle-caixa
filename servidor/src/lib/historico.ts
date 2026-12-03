import type { Cliente } from '../db.js';

export type TipoEvento =
  | 'cadastro'
  | 'produto_editado'
  | 'produto_desativado'
  | 'produto_reativado'
  | 'produto_excluido'
  | 'entrada'
  | 'preco_alterado'
  | 'ajuste_estoque'
  | 'lote_excluido'
  | 'venda'
  | 'venda_cancelada';

/** Grava no histórico (que não pode ser editado nem apagado). */
export async function registrar(
  c: Cliente,
  tipo: TipoEvento,
  usuarioId: number,
  produtoId: number | null,
  dados: Record<string, unknown> = {},
) {
  await c.query(`INSERT INTO eventos (produto_id, tipo, dados, usuario_id) VALUES ($1, $2, $3, $4)`, [
    produtoId,
    tipo,
    JSON.stringify(dados),
    usuarioId,
  ]);
}
