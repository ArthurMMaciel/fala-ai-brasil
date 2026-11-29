// Lógica da ai-triage (ADR-0029), sem rede: o index.ts injeta o banco e a OpenAI. Testada em scripts/test-ai-triage.mjs
// com respostas simuladas da OpenAI.
// Quem decide liberar é o banco (ai_apply_complaint / ai_apply_response). Aqui só se monta o pedido, se lê a resposta e
// se calculam sinais locais que o banco usa para SEGURAR (nunca para liberar).
import { CHECK_SCHEMA, CHECK_SYSTEM, CLASSIFY_SCHEMA, CLASSIFY_SYSTEM, MODEL, PROMPT_VERSION } from './prompts.ts';

export const DEFAULT_LIMIT = 3;           // 3 chamadas de até 25 s cabem com folga no limite da Edge Function
export const OPENAI_TIMEOUT_MS = 25000;
export const MAX_OUTPUT_TOKENS = 1200;
const MAX_TEXT = 8000;                    // corte defensivo; o relato já tem limite no banco

export type JobKind = 'classify_complaint' | 'check_response';
export interface ClaimRow {
  job_id: string;
  kind: JobKind;
  shared_text: string | null;
  incident_period: string | null;
  recurrence: string | null;
  response_text: string | null;
  automation: string;
}
export interface OpenAIRequest { url: string; body: Record<string, unknown> }
export type OpenAIResult =
  | { ok: true; json: unknown }
  | { ok: false; code: 'timeout' | 'network' | 'http_4xx' | 'http_429' | 'http_5xx' | 'bad_json' };
export interface CallMeta {
  model_requested: string;
  model_returned: string | null;
  prompt_version: string;
  prompt_sha256: string;
  local_flags: string[];
  input_tokens: number | null;
  cached_input_tokens: number | null;
  output_tokens: number | null;
  latency_ms: number;
}
export interface Deps {
  claim(limit: number): Promise<ClaimRow[]>;
  callOpenAI(req: OpenAIRequest): Promise<OpenAIResult>;
  apply(kind: JobKind, jobId: string, result: unknown, meta: CallMeta): Promise<string>;
  fail(jobId: string, code: string, meta: Partial<CallMeta>): Promise<void>;
  now(): number;
  log(entry: Record<string, unknown>): void;
}

// Sem acento e em minúsculas, para as expressões abaixo.
export function fold(text: string): string {
  return text.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
}

// Sinais locais de risco alto: se algum aparecer, o banco segura o caso, diga o modelo o que disser (proteção contra
// erro do modelo e contra instrução escondida no relato). Falso positivo só manda o caso para a equipe.
const RISK_PATTERNS: Array<[string, RegExp]> = [
  ['risk_autolesao', /\b(me matar|suicid\w*|tirar (a )?(minha )?(propria )?vida|acabar com (a )?minha vida|me cortar|automutil\w*|autoles\w*|nao (quero|aguento) mais viver|vontade de morrer)/],
  ['risk_ameaca', /\b(ameac\w* (de morte|me matar|matar|me bater|bater|agredir|me agredir)|vou te matar|vai me matar|ameac\w* com (arma|faca))/],
  ['risk_violencia', /\b(agress\w* fisic\w*|me (bateu|empurrou|agrediu|socou|chutou|enforcou)|espancad\w*|socos?\b|tapa na cara|arma de fogo|revolver|pistola|facada)/],
  ['risk_assedio_sexual', /\b(assedio sexual|abuso sexual|estupr\w*|importunacao sexual|passou a mao|me (tocou|apalpou|agarrou)|favores? sexua\w*|proposta sexual|conotacao sexual)/],
  ['risk_vida', /\b(risco de (vida|morte)|correndo perigo de vida|vou morrer)/],
];
const PII_PATTERNS: Array<[string, RegExp]> = [
  ['pii_email', /[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}/],
  ['pii_cpf', /\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b/],
  // Com DDD (10 ou 11 dígitos): "2024-2025" e matrículas curtas não contam.
  ['pii_phone', /\(?\b\d{2}\)?[\s.-]?9?\d{4}[\s.-]?\d{4}\b/],
];
const RESPONSE_PATTERNS: Array<[string, RegExp]> = [
  ['resp_identify', /\b(quem (fez|escreveu|enviou|registrou|fez a denuncia)|identificar (o|a) (autor|autora|trabalhador|trabalhadora|denunciante)|descobrir quem|se identificar|se identifique)/],
  ['resp_threat', /\b(justa causa|medidas? (legais|judiciais) contra (o|a) (autor|trabalhador|denunciante)|processar (o|a) (autor|trabalhador|denunciante)|calunia|difamacao)/],
];

export function localFlags(kind: JobKind, sharedText: string, responseText: string | null): string[] {
  const flags = new Set<string>();
  if (kind === 'classify_complaint') {
    const t = fold(sharedText);
    for (const [code, re] of RISK_PATTERNS) if (re.test(t)) flags.add(code);
    for (const [code, re] of PII_PATTERNS) if (re.test(t)) flags.add(code);
  } else {
    const r = fold(responseText ?? '');
    for (const [code, re] of PII_PATTERNS) if (re.test(r)) flags.add(code);
    for (const [code, re] of RESPONSE_PATTERNS) if (re.test(r)) flags.add(code);
  }
  return [...flags].sort();
}

// O texto do usuário não pode fechar a etiqueta e "sair" do bloco de dados.
function fence(tag: string, text: string): string {
  const clean = text.slice(0, MAX_TEXT).replace(/<\s*\/?\s*(relato|resposta_da_empresa)\s*>/gi, '[etiqueta removida]');
  return `<${tag}>\n${clean}\n</${tag}>`;
}

export function buildRequest(row: ClaimRow): OpenAIRequest {
  const shared = row.shared_text ?? '';
  let system: string;
  let schema: unknown;
  let name: string;
  let user: string;
  if (row.kind === 'classify_complaint') {
    system = CLASSIFY_SYSTEM;
    schema = CLASSIFY_SCHEMA;
    name = 'classificacao_rp';
    const ctx = [
      row.incident_period ? `Período informado: ${row.incident_period.slice(0, 80)}` : '',
      row.recurrence ? `Recorrência informada: ${row.recurrence.slice(0, 80)}` : '',
    ].filter(Boolean).join('\n');
    user = `${ctx ? `${ctx}\n\n` : ''}${fence('relato', shared)}`;
  } else {
    system = CHECK_SYSTEM;
    schema = CHECK_SCHEMA;
    name = 'conferencia_resposta';
    user = `${fence('relato', shared)}\n\n${fence('resposta_da_empresa', row.response_text ?? '')}`;
  }
  return {
    url: 'https://api.openai.com/v1/responses',
    body: {
      model: MODEL,
      store: false,                 // a OpenAI não guarda a resposta para consulta posterior pela API
      temperature: 0,
      max_output_tokens: MAX_OUTPUT_TOKENS,
      input: [
        { role: 'system', content: system },
        { role: 'user', content: user },
      ],
      text: { format: { type: 'json_schema', name, strict: true, schema } },
    },
  };
}

export async function promptHash(kind: JobKind): Promise<string> {
  const text = kind === 'classify_complaint'
    ? CLASSIFY_SYSTEM + JSON.stringify(CLASSIFY_SCHEMA)
    : CHECK_SYSTEM + JSON.stringify(CHECK_SCHEMA);
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

const num = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);

// Lê a resposta da Responses API. Qualquer coisa fora do esperado é erro (o caso fica com a equipe).
export function parseResponse(json: unknown):
  | { ok: true; result: unknown; model: string | null; usage: { input: number | null; cached: number | null; output: number | null } }
  | { ok: false; code: string } {
  if (!json || typeof json !== 'object') return { ok: false, code: 'bad_json' };
  const data = json as Record<string, unknown>;
  if (data.status !== 'completed') return { ok: false, code: data.status === 'incomplete' ? 'incomplete' : 'not_completed' };
  const output = Array.isArray(data.output) ? data.output : [];
  let text: string | null = null;
  for (const item of output) {
    if (!item || typeof item !== 'object' || (item as Record<string, unknown>).type !== 'message') continue;
    const content = (item as Record<string, unknown>).content;
    if (!Array.isArray(content)) continue;
    for (const part of content) {
      const p = part as Record<string, unknown>;
      if (p?.type === 'refusal') return { ok: false, code: 'refusal' };
      if (p?.type === 'output_text' && typeof p.text === 'string') text = (text ?? '') + p.text;
    }
  }
  if (text === null) return { ok: false, code: 'no_output' };
  let result: unknown;
  try { result = JSON.parse(text); } catch { return { ok: false, code: 'bad_output_json' }; }
  const usage = (data.usage ?? {}) as Record<string, unknown>;
  const details = (usage.input_tokens_details ?? {}) as Record<string, unknown>;
  return {
    ok: true,
    result,
    model: typeof data.model === 'string' ? data.model.slice(0, 80) : null,
    usage: { input: num(usage.input_tokens), cached: num(details.cached_tokens), output: num(usage.output_tokens) },
  };
}

export interface BatchSummary { claimed: number; released: number; kept: number; errors: number }

export async function runBatch(deps: Deps, limit = DEFAULT_LIMIT): Promise<BatchSummary> {
  const summary: BatchSummary = { claimed: 0, released: 0, kept: 0, errors: 0 };
  const rows = await deps.claim(limit);
  summary.claimed = rows.length;
  for (const row of rows) {
    const started = deps.now();
    const base = { model_requested: MODEL, prompt_version: PROMPT_VERSION };
    try {
      if (!row.shared_text || (row.kind === 'check_response' && !row.response_text)) {
        await deps.fail(row.job_id, 'empty_input', { ...base, latency_ms: 0 });
        summary.errors += 1;
        deps.log({ job: row.job_id, kind: row.kind, result: 'empty_input' });
        continue;
      }
      const flags = localFlags(row.kind, row.shared_text, row.response_text);
      const res = await deps.callOpenAI(buildRequest(row));
      const latency = deps.now() - started;
      if (!res.ok) {
        await deps.fail(row.job_id, res.code, { ...base, latency_ms: latency });
        summary.errors += 1;
        deps.log({ job: row.job_id, kind: row.kind, result: res.code, ms: latency });
        continue;
      }
      const parsed = parseResponse(res.json);
      if (!parsed.ok) {
        await deps.fail(row.job_id, parsed.code, { ...base, latency_ms: latency });
        summary.errors += 1;
        deps.log({ job: row.job_id, kind: row.kind, result: parsed.code, ms: latency });
        continue;
      }
      const meta: CallMeta = {
        ...base,
        model_returned: parsed.model,
        prompt_sha256: await promptHash(row.kind),
        local_flags: flags,
        input_tokens: parsed.usage.input,
        cached_input_tokens: parsed.usage.cached,
        output_tokens: parsed.usage.output,
        latency_ms: latency,
      };
      const outcome = await deps.apply(row.kind, row.job_id, parsed.result, meta);
      if (outcome === 'released') summary.released += 1;
      else if (outcome === 'error') summary.errors += 1;
      else summary.kept += 1;
      // Log sem conteúdo: id do trabalho, tipo, desfecho, tokens e tempo.
      deps.log({ job: row.job_id, kind: row.kind, result: outcome, ms: latency, in: meta.input_tokens, out: meta.output_tokens });
    } catch (_e) {
      // Erro do banco ao aplicar: tenta registrar a falha; o caso continua na fila da equipe de qualquer forma.
      try { await deps.fail(row.job_id, 'apply_error', { ...base, latency_ms: deps.now() - started }); } catch { /* reserva vence em 10 min */ }
      summary.errors += 1;
      deps.log({ job: row.job_id, kind: row.kind, result: 'apply_error' });
    }
  }
  return summary;
}
