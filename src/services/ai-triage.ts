import { supabase } from './account';
import type { AiAutomation } from '../domain/ai-triage';

// Triagem por IA (ADR-0029, lote 9). Sem a migration, as funções não existem (PGRST202/42883) e a tela não mostra nada.
type RpcError = { code?: string; message?: string } | null;
const isMissing = (error: RpcError) => Boolean(error && (error.code === 'PGRST202' || error.code === '42883'));
const ruleMessage = (error: RpcError, fallback: string) => (error && (error.code === 'P0001' || error.code === '22023') && error.message ? error.message : fallback);
type Result<T> = { missing: true } | { missing: false; value: T };
const str = (value: unknown) => (value === null || value === undefined ? null : String(value));
const num = (value: unknown) => (value === null || value === undefined ? null : Number(value));

// Modo da chave para textos públicos (função pública só com o modo, combinada com a ia-automacao). Uma leitura por
// carregamento; sem a função ou com qualquer erro, vale 'off' (os textos de hoje).
let publicModePromise: Promise<AiAutomation> | null = null;
export function loadPublicAiMode(): Promise<AiAutomation> {
  if (!publicModePromise) {
    publicModePromise = (async () => {
      try {
        const { data, error } = await supabase().rpc('ai_automation_mode');
        const value = Array.isArray(data) ? data[0]?.automation ?? data[0] : data;
        return !error && (value === 'off' || value === 'assist' || value === 'on') ? value : 'off';
      } catch { return 'off'; }
    })();
  }
  return publicModePromise;
}

// Trabalhador: grava a resposta de risco imediato (sim não volta a não; a função recusa com P0001).
export async function setComplaintImmediateRisk(id: string, risk: boolean): Promise<{ ok: true } | { ok: false; missing: boolean; message: string }> {
  const { error } = await supabase().rpc('set_complaint_immediate_risk', { p_id: id, p_risk: risk });
  if (!error) return { ok: true };
  return { ok: false, missing: isMissing(error), message: ruleMessage(error, 'Não foi possível registrar agora. Tente novamente.') };
}

// Empresa: indícios dos fatores de risco psicossociais, só depois da liberação.
export interface RpFactor { code: string; name: string; reportedSituation: string; toVerify: string; classifiedAt: string | null }
export async function loadComplaintRpFactors(id: string): Promise<Result<RpFactor[]>> {
  const { data, error } = await supabase().rpc('get_complaint_rp_factors', { p_id: id });
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar os indícios.');
  return { missing: false, value: (data ?? []).map((row: Record<string, unknown>) => ({ code: String(row.code), name: String(row.name), reportedSituation: String(row.reported_situation ?? ''), toVerify: String(row.to_verify ?? ''), classifiedAt: str(row.classified_at) })) };
}

// Operação.
export interface AiSettings { automation: AiAutomation; minConfidence: number | null; updatedAt: string | null }
export async function loadAiSettings(): Promise<Result<AiSettings>> {
  const { data, error } = await supabase().rpc('ops_ai_settings');
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar a chave da IA.');
  const row = (Array.isArray(data) ? data[0] : data) as Record<string, unknown> | null;
  return { missing: false, value: { automation: (row?.automation as AiAutomation) ?? 'off', minConfidence: num(row?.min_confidence), updatedAt: str(row?.updated_at) } };
}

export async function setAiAutomation(state: AiAutomation, reason: string, minConfidence: number | null): Promise<{ ok: true } | { ok: false; message: string }> {
  const { error } = await supabase().rpc('ops_set_ai_automation', { p_state: state, p_reason: reason.trim(), ...(minConfidence === null ? {} : { p_min_confidence: minConfidence }) });
  return error ? { ok: false, message: ruleMessage(error, 'Não foi possível mudar a chave da IA.') } : { ok: true };
}

export interface AiAutomationLogItem { [key: string]: string | number | null }
export async function loadAiAutomationLog(): Promise<Result<AiAutomationLogItem[]>> {
  const { data, error } = await supabase().rpc('ops_ai_automation_log');
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar a trilha da chave.');
  return { missing: false, value: (data ?? []) as AiAutomationLogItem[] };
}

export interface AiQueueItem {
  kind: string; complaintId: string | null; responseId: string | null; protocol: string; outcome: string; priority: string | null;
  highRisk: boolean; immediateRisk: boolean; riskCategories: string[]; issueCodes: string[]; localFlags: string[];
  confidence: number | null; errorCode: string | null; decidedAt: string | null;
}
const list = (value: unknown) => (Array.isArray(value) ? value.map(String) : []);
export async function loadAiQueue(): Promise<Result<AiQueueItem[]>> {
  const { data, error } = await supabase().rpc('ops_ai_queue');
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar a fila da IA.');
  // A ordem já vem certa do banco (risco imediato, risco alto e prioridade no topo).
  return { missing: false, value: (data ?? []).map((row: Record<string, unknown>) => ({
    kind: String(row.kind), complaintId: str(row.complaint_id), responseId: str(row.response_id), protocol: String(row.protocol ?? '—'), outcome: String(row.outcome),
    priority: str(row.priority), highRisk: row.high_risk === true, immediateRisk: row.immediate_risk === true, riskCategories: list(row.risk_categories),
    issueCodes: list(row.issue_codes), localFlags: list(row.local_flags), confidence: num(row.confidence), errorCode: str(row.error_code), decidedAt: str(row.decided_at),
  })) };
}

export interface AiTriageItem { factors: { code: string; name: string; reportedSituation: string; toVerify: string }[]; highRiskReason: string | null; modelReturned: boolean | null; promptVersion: string | null; raw: Record<string, unknown> }
export async function loadAiTriage(complaintId: string): Promise<Result<AiTriageItem[]>> {
  const { data, error } = await supabase().rpc('ops_ai_triage', { p_complaint: complaintId });
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar a triagem da IA.');
  return { missing: false, value: (data ?? []).map((row: Record<string, unknown>) => ({
    factors: (Array.isArray(row.factors) ? row.factors : []).map((factor: Record<string, unknown>) => ({ code: String(factor.code), name: String(factor.name), reportedSituation: String(factor.reported_situation ?? ''), toVerify: String(factor.to_verify ?? '') })),
    highRiskReason: str(row.high_risk_reason), modelReturned: row.model_returned === undefined || row.model_returned === null ? null : row.model_returned === true, promptVersion: str(row.prompt_version), raw: row,
  })) };
}

export async function loadAiResponseCheck(responseId: string): Promise<Result<{ suggestedSummary: string | null }>> {
  const { data, error } = await supabase().rpc('ops_ai_response_check', { p_response: responseId });
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar a conferência da IA.');
  const row = (Array.isArray(data) ? data[0] : data) as Record<string, unknown> | null;
  return { missing: false, value: { suggestedSummary: str(row?.suggested_summary) } };
}
