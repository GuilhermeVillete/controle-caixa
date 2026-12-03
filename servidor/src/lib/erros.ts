export class ErroHttp extends Error {
  constructor(
    public status: number,
    public codigo: string,
    mensagem: string,
    public detalhes?: unknown,
  ) {
    super(mensagem);
  }
}

export const naoEncontrado = (o: string) => new ErroHttp(404, 'NAO_ENCONTRADO', `${o} não encontrado.`);
