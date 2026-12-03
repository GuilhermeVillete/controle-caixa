export const PERMISSOES = [
  'ver_estoque',
  'ver_custo',
  'editar_produto',
  'excluir_produto',
  'alterar_preco',
  'entrada_mercadoria',
  'registrar_venda',
  'cancelar_venda',
  'abrir_caixa',
  'fechar_qualquer_caixa',
  'sangria',
  'ver_relatorios',
  'gerenciar_usuarios',
] as const;

export type Permissao = (typeof PERMISSOES)[number];

/** Cada permissão é sim/não; desconto_max é o % máximo de desconto. */
export type Permissoes = Partial<Record<Permissao, boolean>> & { desconto_max: number };

const todas = Object.fromEntries(PERMISSOES.map((p) => [p, true])) as Record<Permissao, boolean>;

export const PERFIS_PADRAO: Record<string, Permissoes> = {
  Adm: { ...todas, desconto_max: 100 },
  Gerente: { ...todas, excluir_produto: false, gerenciar_usuarios: false, desconto_max: 15 },
  Vendedor: { ver_estoque: true, registrar_venda: true, abrir_caixa: true, desconto_max: 5 },
};

/** Limpa o que veio do app: só aceita chaves conhecidas. */
export function normalizarPermissoes(entrada: Record<string, unknown>): Permissoes {
  const saida: Permissoes = { desconto_max: 0 };
  for (const p of PERMISSOES) saida[p] = entrada[p] === true;
  const d = Number(entrada.desconto_max ?? 0);
  saida.desconto_max = Number.isFinite(d) ? Math.min(100, Math.max(0, d)) : 0;
  return saida;
}
