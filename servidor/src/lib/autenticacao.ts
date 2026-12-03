import type { NextFunction, Request, Response } from 'express';
import jwt from 'jsonwebtoken';
import { config } from '../config.js';
import { pool } from '../db.js';
import { ErroHttp } from './erros.js';
import type { Permissao, Permissoes } from './permissoes.js';

export interface UsuarioLogado {
  id: number;
  nome: string;
  email: string;
  perfilId: number;
  perfilNome: string;
  permissoes: Permissoes;
}

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      usuario?: UsuarioLogado;
      /** true quando o usuário destravou o cadeado (senha de 4 dígitos) e tem permissão de ver custo */
      custoLiberado?: boolean;
    }
  }
}

export function gerarToken(usuarioId: number, versaoToken: number): string {
  return jwt.sign({ sub: String(usuarioId), tv: versaoToken }, config.jwtSegredo, {
    expiresIn: config.jwtValidade as jwt.SignOptions['expiresIn'],
  });
}

/** Valida o token e carrega o usuário com as permissões do perfil espelho. */
export async function usuarioDoToken(token: string | undefined): Promise<UsuarioLogado> {
  if (!token) throw new ErroHttp(401, 'SEM_LOGIN', 'Faça login.');
  let dados: { sub: string; tv: number };
  try {
    dados = jwt.verify(token, config.jwtSegredo) as unknown as { sub: string; tv: number };
  } catch {
    throw new ErroHttp(401, 'LOGIN_EXPIRADO', 'Sessão expirada. Entre de novo.');
  }
  const r = await pool.query(
    `SELECT u.id, u.nome, u.email, u.status, u.versao_token, p.id AS perfil_id, p.nome AS perfil_nome, p.permissoes
     FROM usuarios u JOIN perfis p ON p.id = u.perfil_id WHERE u.id = $1`,
    [Number(dados.sub)],
  );
  const u = r.rows[0];
  if (!u || u.status !== 'ativo' || u.versao_token !== dados.tv) {
    throw new ErroHttp(401, 'LOGIN_INVALIDO', 'Acesso encerrado. Entre de novo.');
  }
  return { id: u.id, nome: u.nome, email: u.email, perfilId: u.perfil_id, perfilNome: u.perfil_nome, permissoes: u.permissoes };
}

/** Token curto (30 min) que o app recebe ao acertar a senha do cadeado. */
export const VALIDADE_CADEADO_MIN = 30;
export function gerarTokenCusto(usuarioId: number): string {
  return jwt.sign({ sub: String(usuarioId), tipo: 'custo' }, config.jwtSegredo, {
    expiresIn: `${VALIDADE_CADEADO_MIN}m` as jwt.SignOptions['expiresIn'],
  });
}

function cadeadoAberto(token: string | undefined, u: UsuarioLogado): boolean {
  if (!token || u.permissoes?.ver_custo !== true) return false;
  try {
    const d = jwt.verify(token, config.jwtSegredo) as unknown as { sub: string; tipo: string };
    return d.tipo === 'custo' && Number(d.sub) === u.id;
  } catch {
    return false;
  }
}

export async function autenticar(req: Request, _res: Response, next: NextFunction) {
  const cabecalho = req.headers.authorization ?? '';
  const token = cabecalho.startsWith('Bearer ') ? cabecalho.slice(7) : undefined;
  req.usuario = await usuarioDoToken(token);
  const custo = req.headers['x-custo'];
  req.custoLiberado = cadeadoAberto(typeof custo === 'string' ? custo : undefined, req.usuario);
  next();
}

export const pode = (u: UsuarioLogado | undefined, p: Permissao) => u?.permissoes?.[p] === true;

/** Bloqueia a rota para quem não tem a permissão. */
export const requer = (p: Permissao) => (req: Request, _res: Response, next: NextFunction) => {
  if (!pode(req.usuario, p)) throw new ErroHttp(403, 'SEM_PERMISSAO', `Seu perfil não tem a permissão "${p}".`);
  next();
};

export function usuarioDe(req: Request): UsuarioLogado {
  if (!req.usuario) throw new ErroHttp(401, 'SEM_LOGIN', 'Faça login.');
  return req.usuario;
}
