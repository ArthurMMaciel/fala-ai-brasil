// Configuração do servidor de envio (ADR-0020, revisão de 2026-12-14: Gmail para Resend). Sem rede, para os testes.
// Os secrets genéricos (SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASSWORD, MAIL_FROM) valem quando SMTP_PASSWORD existe.
// Sem eles, a função continua no Gmail com os secrets antigos (GMAIL_USER, GMAIL_APP_PASSWORD), para a troca não
// derrubar os avisos. Configuração genérica incompleta ou inválida não cai no Gmail: devolve nulo (not_configured).
// Só TLS direto (465 ou 2465): é o que o cliente SMTP faz, e as Edge Functions bloqueiam as portas 25 e 587.

export interface MailConfig {
  host: string;
  port: number;
  user: string;      // usuário do AUTH LOGIN (no Resend, a palavra "resend")
  password: string;  // senha ou chave de API; nunca registrada
  from: string;      // remetente do cabeçalho From e do envelope (MAIL FROM)
  source: 'smtp' | 'gmail';
}

export const IMPLICIT_TLS_PORTS = [465, 2465];
const ADDRESS = /^[^\s<>@,;:"]+@[^\s<>@,;:"]+\.[^\s<>@,;:"]+$/;
const HOST = /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/i;

export function mailConfig(env: (name: string) => string | undefined): MailConfig | null {
  const get = (name: string) => (env(name) ?? '').trim();
  if (get('SMTP_PASSWORD')) {
    const host = get('SMTP_HOST');
    const user = get('SMTP_USER');
    const from = get('MAIL_FROM');
    const port = Number(get('SMTP_PORT') || '465');
    if (!HOST.test(host) || !user || /[\r\n]/.test(user) || !ADDRESS.test(from) || !IMPLICIT_TLS_PORTS.includes(port)) return null;
    return { host, port, user, password: get('SMTP_PASSWORD'), from, source: 'smtp' };
  }
  const user = get('GMAIL_USER');
  const password = get('GMAIL_APP_PASSWORD');
  if (!ADDRESS.test(user) || !password) return null;
  return { host: 'smtp.gmail.com', port: 465, user, password, from: user, source: 'gmail' };
}
