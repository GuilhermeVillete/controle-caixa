/** ID do produto com 6 dígitos: 104 -> "000104" */
export const formatarId = (id: number) => String(id).padStart(6, '0');

/** Código do lote: "000104-L2" */
export const codigoLote = (produtoId: number, numero: number) => `${formatarId(produtoId)}-L${numero}`;

/** Valor sugerido = custo + margem%. Sem arredondar para ,90: fica no centavo exato. */
export const sugerido = (custoCentavos: number, margem: number) =>
  Math.round(custoCentavos * (1 + margem / 100));

/** "312,99" ou "312.99" -> 31299 */
export function paraCentavos(valor: string | number): number {
  const n = typeof valor === 'number' ? valor : Number(String(valor).replace(/\./g, '').replace(',', '.'));
  if (!Number.isFinite(n)) throw new Error(`Valor inválido: ${valor}`);
  return Math.round(n * 100);
}

export const reais = (centavos: number) =>
  'R$ ' + (centavos / 100).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
