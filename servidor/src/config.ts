import 'dotenv/config';

function obrigatorio(nome: string): string {
  const valor = process.env[nome];
  if (!valor) throw new Error(`Variável ${nome} não definida no arquivo .env (veja o .env.example)`);
  return valor;
}

const emailDesligado = process.env.EMAIL_DESLIGADO === '1';
/** 'smtp' (Gmail no PC da loja) ou 'brevo' (API por HTTPS, para nuvens que bloqueiam SMTP, como o Render grátis) */
const emailProvedor = (process.env.EMAIL_PROVEDOR ?? 'smtp').toLowerCase() === 'brevo' ? 'brevo' : 'smtp';
const usaSmtp = !emailDesligado && emailProvedor === 'smtp';

export const config = {
  // PORT é a variável que as hospedagens (Render etc.) definem sozinhas
  porta: Number(process.env.PORTA ?? process.env.PORT ?? 3000),
  databaseUrl: obrigatorio('DATABASE_URL'),
  jwtSegredo: obrigatorio('JWT_SEGREDO'),
  jwtValidade: process.env.JWT_VALIDADE ?? '12h',
  margemPadrao: Number(process.env.MARGEM_PADRAO ?? 20),
  emailDesligado,
  emailProvedor,
  brevo: {
    chave: !emailDesligado && emailProvedor === 'brevo' ? obrigatorio('BREVO_API_KEY') : '',
    remetente: process.env.EMAIL_REMETENTE ?? process.env.SMTP_USER ?? '',
    nome: process.env.EMAIL_NOME ?? 'Controle de Caixa',
  },
  smtp: {
    host: process.env.SMTP_HOST ?? 'smtp.gmail.com',
    porta: Number(process.env.SMTP_PORT ?? 587),
    usuario: usaSmtp ? obrigatorio('SMTP_USER') : (process.env.SMTP_USER ?? ''),
    senha: usaSmtp ? obrigatorio('SMTP_PASS') : (process.env.SMTP_PASS ?? ''),
    remetente: process.env.SMTP_FROM ?? `Controle de Caixa <${process.env.SMTP_USER ?? ''}>`,
  },
};
