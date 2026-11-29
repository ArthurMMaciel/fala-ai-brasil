import { supabase, type AuthResult } from './account';
import { complaintPayload, rpcError, workerTimeline, type ComplaintFeedback, type ComplaintStatusDb, type DirectoryCompany, type NewComplaintInput, type ResponseRating, type WorkerComplaint, type WorkerComplaintDetail } from './data';
import { normalizeAnonKey, normalizeProtocol } from '../domain/anonymous-report';
import { surveyPayload, type SurveyAnswers } from '../domain/workplace-survey';

// Manifestação anônima (ADR-0030, contrato do Back em 2026-11-29). Envio só pela Edge Function anon-complaint;
// acompanhamento e ações pelas funções anon_*, com protocolo e chave. A chave fica só na memória da tela.
type RpcError = { code?: string; message: string } | null;
const isMissing = (error: RpcError) => Boolean(error && (error.code === 'PGRST202' || error.code === '42883'));
const sendFailure = 'Não foi possível registrar agora. Tente de novo em alguns minutos.';
const accessFailure = 'Não foi possível consultar agora. Tente de novo em alguns minutos.';

export interface AnonCredentials { protocol: string; key: string }

// 200 {protocol, key}; 400 {status:'invalid', message} (inclusive limites de envio); 500 {status:'error', message}.
export async function createAnonymousComplaint(input: NewComplaintInput): Promise<AuthResult<AnonCredentials>> {
  try {
    const { data, error } = await supabase().functions.invoke('anon-complaint', { body: { complaint: complaintPayload(input, true), share: true } });
    if (!error) {
      const body = (data ?? {}) as { protocol?: unknown; key?: unknown };
      return typeof body.protocol === 'string' && typeof body.key === 'string' ? { ok: true, value: { protocol: body.protocol, key: body.key } } : { ok: false, message: sendFailure };
    }
    return { ok: false, message: await functionMessage(error) };
  } catch {
    return { ok: false, message: sendFailure };
  }
}

async function functionMessage(error: unknown): Promise<string> {
  const context = (error as { context?: { status?: number; json?: () => Promise<unknown> } }).context;
  if (!context || typeof context.json !== 'function') return sendFailure;
  try {
    const body = (await context.json()) as { status?: unknown; message?: unknown };
    return context.status === 400 && body?.status === 'invalid' && typeof body.message === 'string' && body.message ? body.message : sendFailure;
  } catch {
    return sendFailure;
  }
}

export interface AnonymousCase {
  complaint: WorkerComplaint; company: DirectoryCompany; detail: WorkerComplaintDetail; ratings: ResponseRating[]; surveyAnswered: boolean;
}

const access = (credentials: AnonCredentials) => ({ p_protocol: normalizeProtocol(credentials.protocol), p_key: normalizeAnonKey(credentials.key) });
const list = (value: unknown) => (Array.isArray(value) ? value as Record<string, any>[] : []);

export async function loadAnonymousComplaint(credentials: AnonCredentials): Promise<{ missing: true } | { missing: false; ok: true; value: AnonymousCase } | { missing: false; ok: false; message: string }> {
  const { data, error } = await supabase().rpc('anon_get_complaint', access(credentials));
  if (isMissing(error)) return { missing: true };
  if (error) return { missing: false, ok: false, message: rpcError(error, accessFailure) };
  const row = (data ?? {}) as Record<string, any>;
  const c = (row.complaint ?? {}) as Record<string, any>;
  const protocol = String(c.protocol ?? normalizeProtocol(credentials.protocol));
  return { missing: false, ok: true, value: {
    // Sem id para a tela: as ações vão por protocolo e chave. O protocolo serve de identificador local.
    complaint: { id: protocol, protocol, companyId: '', category: String(c.category ?? ''), title: String(c.title ?? ''), status: c.status as ComplaintStatusDb,
      feedback: (c.worker_feedback ?? null) as ComplaintFeedback | null, createdAt: String(c.created_at ?? ''), incidentPeriod: c.incident_period ?? null,
      recurrence: c.recurrence ?? null, expectedOutcomes: Array.isArray(c.expected_outcomes) ? c.expected_outcomes.map(String) : [], immediateRisk: c.immediate_risk === true },
    company: { id: '', name: String(c.company_name ?? '—'), city: String(c.company_city ?? ''), state: String(c.company_state ?? '') },
    detail: { original: String(row.original ?? ''), shared: row.shared ?? null, timeline: workerTimeline(list(row.events), list(row.responses)) },
    ratings: list(row.ratings).map(item => ({ responseId: String(item.response_id), rating: item.rating as ComplaintFeedback, createdAt: String(item.created_at ?? '') })),
    surveyAnswered: row.survey_answered === true,
  } };
}

async function anonAction(name: string, credentials: AnonCredentials, params: Record<string, unknown>, fallback: string): Promise<AuthResult<null>> {
  const { error } = await supabase().rpc(name, { ...access(credentials), ...params });
  return error ? { ok: false, message: rpcError(error, fallback) } : { ok: true, value: null };
}

export const anonShareComplaint = (credentials: AnonCredentials, shared: string) => anonAction('anon_share_complaint', credentials, { p_shared: shared.trim() }, 'Não foi possível enviar agora.');
export const anonCloseComplaint = (credentials: AnonCredentials, feedback: ComplaintFeedback | null) => anonAction('anon_close_complaint', credentials, { p_feedback: feedback }, 'Não foi possível encerrar agora.');
export const anonRateResponse = (credentials: AnonCredentials, responseId: string, rating: ComplaintFeedback, comment: string) => anonAction('anon_rate_response', credentials, { p_response: responseId, p_rating: rating, p_comment: comment.trim() || null }, 'Não foi possível registrar a avaliação.');

export async function anonSetImmediateRisk(credentials: AnonCredentials, risk: boolean): Promise<{ ok: true } | { ok: false; missing: boolean; message: string }> {
  const { error } = await supabase().rpc('anon_set_immediate_risk', { ...access(credentials), p_risk: risk });
  if (!error) return { ok: true };
  return { ok: false, missing: isMissing(error), message: rpcError(error, 'Não foi possível registrar agora. Tente novamente.') };
}

export async function anonSubmitSurvey(credentials: AnonCredentials, answers: SurveyAnswers): Promise<{ ok: true } | { ok: false; message: string }> {
  const { error } = await supabase().rpc('anon_submit_survey', { ...access(credentials), p: surveyPayload(answers) });
  if (!error) return { ok: true };
  return { ok: false, message: isMissing(error) ? 'A pesquisa ainda não está disponível.' : error.code === '22023' && error.message ? error.message : rpcError(error, 'Não foi possível enviar a pesquisa. Tente novamente.') };
}

// Operação: o caso é anônimo? Sem a função (banco sem o lote 12), não mostra nada.
export async function opsComplaintIsAnonymous(id: string): Promise<boolean> {
  try {
    const { data, error } = await supabase().rpc('ops_complaint_is_anonymous', { p_id: id });
    return !error && data === true;
  } catch {
    return false;
  }
}
