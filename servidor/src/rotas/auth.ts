import bcrypt from 'bcryptjs';
import { Router } from 'express';
import { z } from 'zod';
import { pool, transacao } from '../db.js';
import { autenticar, gerarToken, gerarTokenCusto, requer, usuarioDe, VALIDADE_CADEADO_MIN } from '../lib/autenticacao.js';
import { enviarCodigo } from '../lib/carteiro.js';
import { criarCodigo, validarCodigo } from '../lib/codigos.js';
import { ErroHttp } from '../lib/erros.js';

export const rotasAuth = Router();

const email = z.string().trim().toLowerCase().email('E-mail inválido');
const senha = z.string().min(8, 'A senha precisa ter pelo menos 8 caracteres');
const codigo = z.string().trim().min(6).max(7);

// Trava simples contra tentativa de adivinhar senha: 10 erros em 15 min por e-mail
const falhas = new Map<string, { n: number; desde: number }>();
function conferirTrava(e: string) {
  const f = falhas.get(e);
  if (f && Date.now() - f.desde < 15 * 60_000 && f.n >= 10) {
    throw new ErroHttp(429, 'MUITAS_TENTATIVAS', 'Muitas tentativas. Tente de novo em 15 minutos.');
  }
}
function anotarFalha(e: string) {
  const f = falhas.get(e);
  if (!f || Date.now() - f.desde > 15 * 60_000) falhas.set(e, { n: 1, desde: Date.now() });
  else f.n++;
}

async function buscarPorEmail(e: string) {
  const r = await pool.query(
    `SELECT u.*, p.nome AS perfil_nome, p.permissoes FROM usuarios u
     LEFT JOIN perfis p ON p.id = u.perfil_id WHERE u.email = $1`,
    [e],
  );
  return r.rows[0];
}

function publico(u: { id: number; nome: string; email: string; perfil_nome?: string; permissoes?: unknown }) {
  return { id: u.id, nome: u.nome, email: u.email, perfil: u.perfil_nome ?? null, permissoes: u.permissoes ?? null };
}

/** Criar conta: nasce pendente; um Adm escolhe o perfil antes do primeiro acesso. */
rotasAuth.post('/registrar', async (req, res) => {
  const d = z.object({ nome: z.string().trim().min(2), email, senha }).parse(req.body);
  const r = await transacao(async (c) => {
    const existe = await c.query(`SELECT 1 FROM usuarios WHERE email = $1`, [d.email]);
    if (existe.rowCount) throw new ErroHttp(409, 'EMAIL_EM_USO', 'Este e-mail já tem conta.');
    const hash = await bcrypt.hash(d.senha, 10);
    const u = await c.query<{ id: number }>(
      `INSERT INTO usuarios (nome, email, senha_hash, status) VALUES ($1, $2, $3, 'pendente') RETURNING id`,
      [d.nome, d.email, hash],
    );
    return { codigo: await criarCodigo(c, u.rows[0].id, 'verificar_email') };
  });
  await enviarCodigo(d.email, d.nome, 'verificar_email', r.codigo);
  res.status(201).json({ ok: true, mensagem: 'Conta criada. Enviamos um código para o seu e-mail.' });
});

rotasAuth.post('/verificar-email', async (req, res) => {
  const d = z.object({ email, codigo }).parse(req.body);
  const u = await buscarPorEmail(d.email);
  if (!u) throw new ErroHttp(400, 'CODIGO_INVALIDO', 'Código incorreto.');
  await transacao(async (c) => {
    await validarCodigo(c, u.id, 'verificar_email', d.codigo);
    await c.query(`UPDATE usuarios SET email_verificado = TRUE WHERE id = $1`, [u.id]);
  });
  res.json({
    ok: true,
    mensagem: u.status === 'pendente' ? 'E-mail confirmado. Aguarde um Adm liberar seu acesso.' : 'E-mail confirmado.',
  });
});

/** Reenviar código de verificação de e-mail ou de nova senha. */
rotasAuth.post('/reenviar-codigo', async (req, res) => {
  const d = z.object({ email, tipo: z.enum(['verificar_email', 'recuperar_senha']) }).parse(req.body);
  const u = await buscarPorEmail(d.email);
  if (u) {
    const cod = await transacao((c) => criarCodigo(c, u.id, d.tipo));
    await enviarCodigo(u.email, u.nome, d.tipo, cod);
  }
  res.json({ ok: true, mensagem: 'Se o e-mail existir, enviamos um novo código.' });
});

/**
 * Login. Em aparelho novo responde { precisaCodigo: true } e manda código por e-mail;
 * o app então chama /confirmar-dispositivo.
 */
rotasAuth.post('/entrar', async (req, res) => {
  const d = z
    .object({
      email,
      senha: z.string().min(1),
      dispositivoId: z.string().min(8, 'dispositivoId inválido'),
      dispositivoNome: z.string().trim().max(80).default('Aparelho'),
    })
    .parse(req.body);
  conferirTrava(d.email);
  const u = await buscarPorEmail(d.email);
  const senhaOk = u?.senha_hash ? await bcrypt.compare(d.senha, u.senha_hash) : false;
  if (!u || !senhaOk) {
    anotarFalha(d.email);
    throw new ErroHttp(401, 'CREDENCIAIS', 'E-mail ou senha incorretos.');
  }
  falhas.delete(d.email);
  if (!u.email_verificado) throw new ErroHttp(403, 'EMAIL_NAO_VERIFICADO', 'Confirme seu e-mail antes de entrar.');
  if (u.status === 'pendente' || !u.perfil_id) {
    throw new ErroHttp(403, 'AGUARDANDO_APROVACAO', 'Sua conta ainda não foi liberada por um Adm.');
  }
  if (u.status === 'bloqueado') throw new ErroHttp(403, 'BLOQUEADO', 'Seu acesso está bloqueado. Fale com o Adm.');

  const conhecido = await pool.query(`SELECT 1 FROM dispositivos WHERE usuario_id = $1 AND dispositivo_id = $2`, [
    u.id,
    d.dispositivoId,
  ]);
  if (!conhecido.rowCount) {
    const cod = await transacao((c) => criarCodigo(c, u.id, 'novo_dispositivo', { dispositivoId: d.dispositivoId }));
    await enviarCodigo(u.email, u.nome, 'novo_dispositivo', cod);
    res.json({ precisaCodigo: true, mensagem: 'Aparelho novo: enviamos um código de 6 dígitos para o seu e-mail.' });
    return;
  }
  await pool.query(`UPDATE usuarios SET ultimo_acesso = now() WHERE id = $1`, [u.id]);
  await pool.query(`UPDATE dispositivos SET ultimo_uso = now() WHERE usuario_id = $1 AND dispositivo_id = $2`, [
    u.id,
    d.dispositivoId,
  ]);
  res.json({ token: gerarToken(u.id, u.versao_token), usuario: publico(u) });
});

rotasAuth.post('/confirmar-dispositivo', async (req, res) => {
  const d = z
    .object({
      email,
      codigo,
      dispositivoId: z.string().min(8),
      dispositivoNome: z.string().trim().max(80).default('Aparelho'),
    })
    .parse(req.body);
  const u = await buscarPorEmail(d.email);
  if (!u || u.status !== 'ativo') throw new ErroHttp(400, 'CODIGO_INVALIDO', 'Código incorreto.');
  await transacao(async (c) => {
    await validarCodigo(c, u.id, 'novo_dispositivo', d.codigo, d.dispositivoId);
    await c.query(
      `INSERT INTO dispositivos (usuario_id, dispositivo_id, nome, ultimo_uso) VALUES ($1, $2, $3, now())
       ON CONFLICT (usuario_id, dispositivo_id) DO UPDATE SET nome = EXCLUDED.nome, ultimo_uso = now()`,
      [u.id, d.dispositivoId, d.dispositivoNome],
    );
    await c.query(`UPDATE usuarios SET ultimo_acesso = now() WHERE id = $1`, [u.id]);
  });
  res.json({ token: gerarToken(u.id, u.versao_token), usuario: publico(u) });
});

/** Esqueci a senha: sempre responde ok (não revela se o e-mail existe). */
rotasAuth.post('/esqueci-senha', async (req, res) => {
  const d = z.object({ email }).parse(req.body);
  const u = await buscarPorEmail(d.email);
  if (u && u.status !== 'bloqueado') {
    try {
      const cod = await transacao((c) => criarCodigo(c, u.id, 'recuperar_senha'));
      await enviarCodigo(u.email, u.nome, 'recuperar_senha', cod);
    } catch (e) {
      if (!(e instanceof ErroHttp)) throw e;
    }
  }
  res.json({ ok: true, mensagem: 'Se o e-mail existir, enviamos um código para criar uma nova senha.' });
});

/** Nova senha com o código. Derruba o login em todos os aparelhos. Também serve para aceitar convite. */
rotasAuth.post('/nova-senha', async (req, res) => {
  const d = z.object({ email, codigo, novaSenha: senha }).parse(req.body);
  const u = await buscarPorEmail(d.email);
  if (!u) throw new ErroHttp(400, 'CODIGO_INVALIDO', 'Código incorreto.');
  await transacao(async (c) => {
    await validarCodigo(c, u.id, 'recuperar_senha', d.codigo);
    const hash = await bcrypt.hash(d.novaSenha, 10);
    await c.query(
      `UPDATE usuarios SET senha_hash = $2, email_verificado = TRUE, versao_token = versao_token + 1 WHERE id = $1`,
      [u.id, hash],
    );
  });
  res.json({ ok: true, mensagem: 'Senha alterada. Entre de novo em todos os aparelhos.' });
});

/** Quem sou eu + permissões (o app usa para esconder botões). */
rotasAuth.get('/eu', autenticar, (req, res) => {
  res.json(usuarioDe(req));
});

// ---------- Cadeado dos valores de compra (senha de 4 dígitos) ----------

const pin = z.string().regex(/^\d{4}$/, 'A senha do cadeado tem 4 números.');
const respostaCadeado = (usuarioId: number) => ({
  custoToken: gerarTokenCusto(usuarioId),
  validadeMinutos: VALIDADE_CADEADO_MIN,
});

/** O usuário já criou a senha do cadeado? */
rotasAuth.get('/pin', autenticar, requer('ver_custo'), async (req, res) => {
  const r = await pool.query(`SELECT pin_hash IS NOT NULL AS tem FROM usuarios WHERE id = $1`, [usuarioDe(req).id]);
  res.json({ temPin: r.rows[0]?.tem === true });
});

/** Primeira vez: cria a senha (só uma vez; para trocar, o Adm zera). */
rotasAuth.post('/pin', autenticar, requer('ver_custo'), async (req, res) => {
  const d = z.object({ pin }).parse(req.body);
  const u = usuarioDe(req);
  const r = await pool.query(
    `UPDATE usuarios SET pin_hash = $2, pin_falhas = 0, pin_bloqueado_ate = NULL WHERE id = $1 AND pin_hash IS NULL RETURNING id`,
    [u.id, await bcrypt.hash(d.pin, 10)],
  );
  if (!r.rowCount) throw new ErroHttp(409, 'PIN_JA_EXISTE', 'Você já tem senha do cadeado. Digite ela para liberar.');
  res.status(201).json(respostaCadeado(u.id));
});

/** Abre o cadeado. 5 erros seguidos travam por 5 minutos. */
rotasAuth.post('/pin/verificar', autenticar, requer('ver_custo'), async (req, res) => {
  const d = z.object({ pin }).parse(req.body);
  const u = usuarioDe(req);
  const r = await pool.query(
    `SELECT pin_hash, pin_falhas, CEIL(EXTRACT(EPOCH FROM (pin_bloqueado_ate - now())) / 60)::int AS min_bloqueio
     FROM usuarios WHERE id = $1`,
    [u.id],
  );
  const x = r.rows[0];
  if (!x?.pin_hash) throw new ErroHttp(400, 'SEM_PIN', 'Crie a senha do cadeado primeiro.');
  if (x.min_bloqueio > 0) {
    throw new ErroHttp(429, 'PIN_BLOQUEADO', `Muitas tentativas. Tente de novo em ${x.min_bloqueio} min.`);
  }
  if (!(await bcrypt.compare(d.pin, x.pin_hash))) {
    const falhas = x.pin_falhas + 1;
    if (falhas >= 5) {
      await pool.query(`UPDATE usuarios SET pin_falhas = 0, pin_bloqueado_ate = now() + interval '5 minutes' WHERE id = $1`, [u.id]);
      throw new ErroHttp(429, 'PIN_BLOQUEADO', 'Senha errada 5 vezes. Cadeado travado por 5 minutos.');
    }
    await pool.query(`UPDATE usuarios SET pin_falhas = $2 WHERE id = $1`, [u.id, falhas]);
    throw new ErroHttp(400, 'PIN_INVALIDO', `Senha incorreta. Restam ${5 - falhas} tentativa(s).`);
  }
  await pool.query(`UPDATE usuarios SET pin_falhas = 0, pin_bloqueado_ate = NULL WHERE id = $1`, [u.id]);
  res.json(respostaCadeado(u.id));
});
