import type { Server as HttpServer } from 'node:http';
import { Server } from 'socket.io';
import { usuarioDoToken } from './autenticacao.js';

let io: Server | null = null;

interface Aparelho {
  socketId: string;
  usuario: string;
  perfil: string;
  dispositivo: string;
  conectadoEm: string;
}
const aparelhos = new Map<string, Aparelho>();

function avisarAparelhos() {
  io?.to('loja').emit('aparelhos', [...aparelhos.values()]);
}

/**
 * Todos os apps conectam aqui (Socket.IO) com o token de login.
 * Eventos que o app recebe:
 *  - "estoque_alterado" { produtoIds, motivo, em }  -> recarregar esses produtos
 *  - "movimento" { texto, em }                       -> linha do painel "Movimentações em tempo real"
 *  - "aparelhos" [...]                               -> quem está conectado agora
 */
export function iniciarTempoReal(http: HttpServer) {
  io = new Server(http, { cors: { origin: '*' } });
  io.use(async (socket, next) => {
    try {
      const u = await usuarioDoToken(socket.handshake.auth?.token as string | undefined);
      socket.data.usuario = u;
      aparelhos.set(socket.id, {
        socketId: socket.id,
        usuario: u.nome,
        perfil: u.perfilNome,
        dispositivo: String(socket.handshake.auth?.dispositivo ?? 'Aparelho'),
        conectadoEm: new Date().toISOString(),
      });
      next();
    } catch {
      next(new Error('nao_autorizado'));
    }
  });
  io.on('connection', (socket) => {
    socket.join('loja');
    avisarAparelhos();
    socket.on('disconnect', () => {
      aparelhos.delete(socket.id);
      avisarAparelhos();
    });
  });
}

export function avisarEstoque(produtoIds: number[], motivo: string, texto?: string) {
  const em = new Date().toISOString();
  io?.to('loja').emit('estoque_alterado', { produtoIds: [...new Set(produtoIds)], motivo, em });
  if (texto) io?.to('loja').emit('movimento', { texto, em });
}
