// Edge Function ai-triage (ADR-0029; runbook docs/runbooks/AI_TRIAGE.md).
// Classifica a manifestação em fatores RP (Guia do MTE, 2025) e confere a resposta da empresa, com OpenAI GPT-4.1 e
// store=false. Quem decide liberar é o banco (ai_apply_*), com a chave geral em private.ai_settings.
// Chamada só pelo Cron (pg_cron + pg_net), a cada minuto, com o cabeçalho x-cron-secret. Publicada com --no-verify-jwt:
// a proteção é o segredo do agendador, comparado em tempo constante com AI_CRON_SECRET.
// Secrets (definidos pelo responsável, nunca no Git): OPENAI_API_KEY, AI_CRON_SECRET. Banco: só ai_claim, ai_apply_*
// e ai_fail, com a chave de serviço injetada pelo Supabase.
// Logs: só id do trabalho, tipo, desfecho, tokens e tempo. Nunca texto, nunca a chave.
import { createClient } from 'npm:@supabase/supabase-js@2.118.0';
import { DEFAULT_LIMIT, OPENAI_TIMEOUT_MS, runBatch, type CallMeta, type ClaimRow, type JobKind, type OpenAIRequest, type OpenAIResult } from './triage.ts';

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

const service = createClient(Deno.env.get('SUPABASE_URL') ?? '', pickKey('SUPABASE_SECRET_KEYS', 'SUPABASE_SERVICE_ROLE_KEY'),
  { auth: { persistSession: false, autoRefreshToken: false } });
const openaiKey = Deno.env.get('OPENAI_API_KEY') ?? '';
const cronSecret = Deno.env.get('AI_CRON_SECRET') ?? '';

function sameSecret(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

const deps = {
  async claim(limit: number): Promise<ClaimRow[]> {
    const { data, error } = await service.rpc('ai_claim', { p_limit: limit });
    if (error) throw new Error('claim');
    return (data ?? []) as ClaimRow[];
  },
  async callOpenAI(req: OpenAIRequest): Promise<OpenAIResult> {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), OPENAI_TIMEOUT_MS);
    try {
      const res = await fetch(req.url, {
        method: 'POST',
        headers: { 'content-type': 'application/json', authorization: `Bearer ${openaiKey}` },
        body: JSON.stringify(req.body),
        signal: ctrl.signal,
      });
      if (res.status === 429) { await res.body?.cancel(); return { ok: false, code: 'http_429' }; }
      if (res.status >= 500) { await res.body?.cancel(); return { ok: false, code: 'http_5xx' }; }
      if (!res.ok) { await res.body?.cancel(); return { ok: false, code: 'http_4xx' }; }
      try { return { ok: true, json: await res.json() }; } catch { return { ok: false, code: 'bad_json' }; }
    } catch (e) {
      return { ok: false, code: e instanceof DOMException && e.name === 'AbortError' ? 'timeout' : 'network' };
    } finally {
      clearTimeout(timer);
    }
  },
  async apply(kind: JobKind, jobId: string, result: unknown, meta: CallMeta): Promise<string> {
    const fn = kind === 'classify_complaint' ? 'ai_apply_complaint' : 'ai_apply_response';
    const { data, error } = await service.rpc(fn, { p_job: jobId, p_result: result, p_meta: meta });
    if (error) throw new Error('apply');
    return String(data);
  },
  async fail(jobId: string, code: string, meta: Partial<CallMeta>): Promise<void> {
    const { error } = await service.rpc('ai_fail', { p_job: jobId, p_error_code: code, p_meta: meta });
    if (error) throw new Error('fail');
  },
  now: () => performance.now(),
  log(entry: Record<string, unknown>) {
    console.log(JSON.stringify(entry));
  },
};

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  if (!cronSecret || !sameSecret(req.headers.get('x-cron-secret') ?? '', cronSecret)) return new Response(null, { status: 401 });
  // Sem chave: não reserva nada; os casos seguem na fila da equipe.
  if (!openaiKey) return Response.json({ status: 'not_configured' }, { status: 500 });
  try {
    return Response.json(await runBatch(deps, DEFAULT_LIMIT));
  } catch {
    console.log(JSON.stringify({ result: 'batch_error' }));
    return Response.json({ status: 'error' }, { status: 500 });
  }
});
