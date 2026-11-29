// Lógica da Edge Function anon-complaint (ADR-0030), sem rede, para os testes.

export const MAX_BODY = 32_000;

// IP do cliente: primeiro endereço de x-forwarded-for (o gateway do Supabase o preenche); vazio se ausente.
export function clientIp(headers: Headers): string {
  const first = (headers.get('x-forwarded-for') ?? '').split(',')[0].trim();
  return first || (headers.get('x-real-ip') ?? '').trim();
}

// HMAC-SHA256(segredo, dia + IP), 32 caracteres hex. Com o dia na conta, o mesmo IP em dias diferentes dá valores sem
// relação. O IP em si nunca é gravado nem registrado em log.
export async function ipHmac(secret: string, ip: string, day: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', key, enc.encode(`${day}|${ip}`)));
  return Array.from(sig.slice(0, 16), (b) => b.toString(16).padStart(2, '0')).join('');
}

export type Parsed = { ok: true; complaint: Record<string, unknown>; share: boolean } | { ok: false };

export function parseBody(text: string): Parsed {
  if (text.length > MAX_BODY) return { ok: false };
  try {
    const body = JSON.parse(text) as { complaint?: unknown; share?: unknown };
    if (!body || typeof body !== 'object') return { ok: false };
    if (!body.complaint || typeof body.complaint !== 'object' || Array.isArray(body.complaint)) return { ok: false };
    if (typeof body.share !== 'boolean') return { ok: false };
    return { ok: true, complaint: body.complaint as Record<string, unknown>, share: body.share };
  } catch {
    return { ok: false };
  }
}

// Erro do banco: mensagens de validação (P0001) vão ao site; o resto vira mensagem genérica.
export function dbError(error: { code?: string; message?: string } | null): { http: number; body: Record<string, string> } {
  if (error?.code === 'P0001' && error.message) return { http: 400, body: { status: 'invalid', message: error.message } };
  return { http: 500, body: { status: 'error', message: 'Não foi possível registrar agora. Tente de novo em alguns minutos.' } };
}
