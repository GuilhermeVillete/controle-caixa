import cors from 'cors';
import express, { type NextFunction, type Request, type Response } from 'express';
import { createServer } from 'node:http';
import { networkInterfaces } from 'node:os';
import { ZodError } from 'zod';
import { config } from './config.js';
import { pool } from './db.js';
import { testarCarteiro } from './lib/carteiro.js';
import { aplicarMigracoes } from './lib/migracoes.js';
import { ErroHttp } from './lib/erros.js';
import { iniciarTempoReal } from './lib/tempoReal.js';
import { rotasAuth } from './rotas/auth.js';
import { rotasCaixa } from './rotas/caixa.js';
import { rotasCategorias } from './rotas/categorias.js';
import { rotasEntradas } from './rotas/entradas.js';
import { rotasProdutos } from './rotas/produtos.js';
import { rotasUsuarios } from './rotas/usuarios.js';
import { rotasVendas } from './rotas/vendas.js';

const app = express();
app.use(cors());
app.use(express.json({ limit: '2mb' }));
app.use(express.text({ type: ['text/xml', 'application/xml'], limit: '5mb' }));

app.get('/saude', async (_req, res) => {
  await pool.query('SELECT 1');
  res.json({ ok: true, servidor: 'Controle de Caixa', hora: new Date().toISOString() });
});

app.use('/auth', rotasAuth);
app.use(rotasUsuarios);
app.use(rotasProdutos);
app.use(rotasEntradas);
app.use(rotasVendas);
app.use(rotasCaixa);
app.use(rotasCategorias);

app.use((_req: Request, res: Response) => {
  res.status(404).json({ erro: 'NAO_ENCONTRADO', mensagem: 'Rota não existe.' });
});

// Todo erro vira uma resposta clara em português para o app mostrar
app.use((e: unknown, _req: Request, res: Response, _next: NextFunction) => {
  if (e instanceof ZodError) {
    res.status(400).json({
      erro: 'DADOS_INVALIDOS',
      mensagem: e.issues[0]?.message ?? 'Dados inválidos.',
      detalhes: e.issues.map((i) => ({ campo: i.path.join('.'), mensagem: i.message })),
    });
    return;
  }
  if (e instanceof ErroHttp) {
    res.status(e.status).json({ erro: e.codigo, mensagem: e.message, detalhes: e.detalhes });
    return;
  }
  const pgErro = e as { code?: string; detail?: string };
  if (pgErro?.code === '23505') {
    res.status(409).json({ erro: 'DUPLICADO', mensagem: 'Já existe um registro com esse valor.', detalhes: pgErro.detail });
    return;
  }
  console.error(e);
  res.status(500).json({ erro: 'ERRO_INTERNO', mensagem: 'Erro no servidor. Veja o terminal.' });
});

const http = createServer(app);
iniciarTempoReal(http);

http.listen(config.porta, '0.0.0.0', async () => {
  const ips = Object.values(networkInterfaces())
    .flat()
    .filter((i) => i && i.family === 'IPv4' && !i.internal)
    .map((i) => `http://${i!.address}:${config.porta}`);
  console.log(`\nControle de Caixa rodando`);
  console.log(`  Neste PC:        http://localhost:${config.porta}`);
  for (const ip of ips) console.log(`  Celular (Wi-Fi): ${ip}`);
  try {
    await aplicarMigracoes();
    console.log('  Banco:           ok');
  } catch (e) {
    console.log(`  Banco:           ERRO — ${(e as Error).message}`);
  }
  try {
    console.log(`  Carteiro:        ${await testarCarteiro()}`);
  } catch (e) {
    console.log(`  Carteiro:        ERRO — ${(e as Error).message}`);
  }
  console.log('');
});
