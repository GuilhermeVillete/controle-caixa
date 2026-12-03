import nodemailer from 'nodemailer';
import { config } from '../config.js';

const transporte = config.emailDesligado || config.emailProvedor === 'brevo'
  ? null
  : nodemailer.createTransport({
      host: config.smtp.host,
      port: config.smtp.porta,
      secure: config.smtp.porta === 465,
      auth: { user: config.smtp.usuario, pass: config.smtp.senha },
    });

export type TipoEmail = 'verificar_email' | 'novo_dispositivo' | 'recuperar_senha' | 'convite';

const modelos: Record<TipoEmail, { assunto: string; texto: (nome: string) => string }> = {
  verificar_email: {
    assunto: 'Seu código de verificação',
    texto: (nome) => `Olá, ${nome}. Use o código abaixo para confirmar seu e-mail:`,
  },
  novo_dispositivo: {
    assunto: 'Código para entrar em um aparelho novo',
    texto: (nome) => `Olá, ${nome}. Alguém está entrando na sua conta em um aparelho novo. Se foi você, use o código:`,
  },
  recuperar_senha: {
    assunto: 'Código para criar uma nova senha',
    texto: (nome) => `Olá, ${nome}. Use o código abaixo para criar uma nova senha:`,
  },
  convite: {
    assunto: 'Você foi convidado para o Controle de Caixa',
    texto: (nome) =>
      `Olá, ${nome}. Você recebeu acesso ao Controle de Caixa. No app, toque em "Esqueci minha senha", informe este e-mail e use o código abaixo para criar sua senha:`,
  },
};

function html(texto: string, codigo: string, validade: string) {
  const c = `${codigo.slice(0, 3)} ${codigo.slice(3)}`;
  return `<!doctype html><html><body style="font-family:Arial,sans-serif;color:#14181F;background:#F4F5F7;padding:24px">
<div style="max-width:480px;margin:auto;background:#fff;border-radius:10px;padding:24px">
<h2 style="margin:0 0 12px">Controle de Caixa</h2>
<p>${texto}</p>
<div style="font:600 30px monospace;letter-spacing:6px;color:#0B6E51;background:#E7F3EE;text-align:center;padding:12px;border-radius:8px">${c}</div>
<p style="color:#56606A;font-size:13px">Vale por ${validade}. Não foi você? Ignore este e-mail. Nunca pedimos sua senha.</p>
</div></body></html>`;
}

export async function enviarCodigo(para: string, nome: string, tipo: TipoEmail, codigo: string, validade = '10 minutos') {
  const m = modelos[tipo];
  const texto = `${m.texto(nome)}\n\n${codigo}\n\nVale por ${validade}. Não foi você? Ignore este e-mail.`;
  if (config.emailDesligado) {
    console.log(`\n[carteiro desligado] Para: ${para} | ${m.assunto} | CÓDIGO: ${codigo}\n`);
    return;
  }
  if (config.emailProvedor === 'brevo') {
    const r = await fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: { 'api-key': config.brevo.chave, 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify({
        sender: { name: config.brevo.nome, email: config.brevo.remetente },
        to: [{ email: para, name: nome }],
        subject: m.assunto,
        textContent: texto,
        htmlContent: html(m.texto(nome), codigo, validade),
      }),
    });
    if (!r.ok) throw new Error(`Brevo recusou o e-mail (${r.status}): ${await r.text()}`);
    return;
  }
  if (!transporte) return;
  await transporte.sendMail({
    from: config.smtp.remetente,
    to: para,
    subject: m.assunto,
    text: texto,
    html: html(m.texto(nome), codigo, validade),
  });
}

/** Testa a conexão com o Gmail na hora que o servidor sobe. */
export async function testarCarteiro() {
  if (config.emailDesligado) return 'desligado (códigos aparecem no terminal)';
  if (config.emailProvedor === 'brevo') {
    const r = await fetch('https://api.brevo.com/v3/account', { headers: { 'api-key': config.brevo.chave, accept: 'application/json' } });
    if (!r.ok) throw new Error(`chave do Brevo recusada (${r.status})`);
    return `ok (Brevo, remetente ${config.brevo.remetente})`;
  }
  if (!transporte) return 'desligado';
  await transporte.verify();
  return `ok (${config.smtp.usuario})`;
}
