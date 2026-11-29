// Edge Function anon-complaint (ADR-0030): recebe a manifestação anônima do site, sem conta.
//   POST /functions/v1/anon-complaint, corpo {"complaint": {...mesmos campos de create_complaint}, "share": true|false}
//   200 {"protocol": "...", "key": "..."} (a chave aparece só aqui) | 400 {"status":"invalid","message"} | 500 {"status":"error"}
// Sem conta: publicar com --no-verify-jwt. O limite por IP usa um HMAC do IP com o segredo ANON_IP_SECRET (secret da
// função; valor aleatório com 32 ou mais caracteres). O IP não é gravado nem registrado. ALLOWED_ORIGINS: mesma lista
// do cnpj-lookup. Log: só o resultado e a duração, sem corpo, IP, protocolo ou chave.
import { createClient } from 'npm:@supabase/supabase-js@2.118.0';
import { clientIp, dbError, ipHmac, parseBody } from './anon.ts';

function pickKey(dictVar: string, legacyVar: string): string {
  try {
    const dict = JSON.parse(Deno.env.get(dictVar) ?? '{}') as Record<string, unknown>;
    const value = typeof dict.default === 'string' ? dict.default : Object.values(dict).find((v) => typeof v === 'string');
    if (typeof value === 'string' && value) return value;
  } catch {
    // dicionário ausente ou inválido: usa a chave legada
  }
  return Deno.env.get(legacyVar) ?? '';
}

const url = Deno.env.get('SUPABASE_URL') ?? '';
const serviceKey = pickKey('SUPABASE_SECRET_KEYS', 'SUPABASE_SERVICE_ROLE_KEY');
const ipSecret = Deno.env.get('ANON_IP_SECRET') ?? '';
const allowedOrigins = (Deno.env.get('ALLOWED_ORIGINS') ?? '').split(',').map((o) => o.trim()).filter(Boolean);
const service = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

function cors(req: Request): Record<string, string> {
  const origin = req.headers.get('origin') ?? '';
  if (!allowedOrigins.includes(origin)) return {};
  return {
    'Access-Control-Allow-Origin': origin,
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
    Vary: 'Origin',
  };
}

function json(req: Request, status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...cors(req) },
  });
}

Deno.serve(async (req) => {
  const started = performance.now();
  const done = (res: Response, result: string) => {
    console.log(JSON.stringify({ result, ms: Math.round(performance.now() - started) }));
    return res;
  };
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req) });
  if (req.method !== 'POST') return done(json(req, 405, { status: 'method_not_allowed' }), 'method');
  if (ipSecret.length < 32) return done(json(req, 500, { status: 'error', message: 'Envio anônimo indisponível no momento.' }), 'no_secret');
  const ip = clientIp(req.headers);
  if (!ip) return done(json(req, 400, { status: 'invalid', message: 'Envio inválido.' }), 'no_ip');

  const parsed = parseBody(await req.text());
  if (!parsed.ok) return done(json(req, 400, { status: 'invalid', message: 'Envio inválido.' }), 'invalid_body');

  const hmac = await ipHmac(ipSecret, ip, new Date().toISOString().slice(0, 10));
  const { data, error } = await service.rpc('anon_create_complaint', { p: parsed.complaint, p_share: parsed.share, p_ip_hmac: hmac });
  if (error || !data?.protocol || !data?.key) {
    const { http, body } = dbError(error);
    return done(json(req, http, body), http === 400 ? 'refused' : 'db_error');
  }
  return done(json(req, 200, { protocol: data.protocol, key: data.key }), 'created');
});
