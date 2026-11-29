import { supabase } from './account';
import { surveyPayload, type SurveyAnswers, type SurveySummaryRow } from '../domain/workplace-survey';

// Pesquisa de ambiente (ADR-0028, lote 8). Sem a migration aplicada, as funções não existem (PGRST202/42883): a tela
// trata como "missing" e não oferece a pesquisa nem os resultados.
type RpcError = { code?: string; message?: string } | null;
const isMissing = (error: RpcError) => Boolean(error && (error.code === 'PGRST202' || error.code === '42883'));
// Mensagens de regra do banco (P0001/22023) são em português e podem ir para a tela; o resto vira texto genérico.
const ruleMessage = (error: RpcError, fallback: string) => (error && (error.code === 'P0001' || error.code === '22023') && error.message ? error.message : fallback);

export async function mySurveyAnswered(complaintId: string): Promise<{ missing: true } | { missing: false; answered: boolean }> {
  const { data, error } = await supabase().rpc('my_survey_answered', { p_complaint: complaintId });
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível consultar a pesquisa.');
  return { missing: false, answered: Boolean(data) };
}

export async function submitWorkplaceSurvey(complaintId: string, answers: SurveyAnswers): Promise<{ ok: true } | { ok: false; message: string }> {
  const { error } = await supabase().rpc('submit_workplace_survey', { p_complaint: complaintId, p: surveyPayload(answers) });
  if (!error) return { ok: true };
  if (isMissing(error)) return { ok: false, message: 'A pesquisa ainda não está disponível.' };
  return { ok: false, message: ruleMessage(error, 'Não foi possível enviar a pesquisa. Tente novamente.') };
}

export async function loadCompanySurveySummary(companyId: string): Promise<{ missing: true } | { missing: false; rows: SurveySummaryRow[] }> {
  const { data, error } = await supabase().rpc('company_survey_summary', { p_company: companyId });
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar os resultados da pesquisa.');
  const num = (value: unknown) => (value === null || value === undefined ? null : Number(value));
  return { missing: false, rows: (data ?? []).map((row: Record<string, unknown>) => ({
    quarter: String(row.quarter), situation: String(row.situation), metric: String(row.metric),
    value: num(row.value), respondents: num(row.respondents), noAnswerRate: num(row.no_answer_rate),
  })) };
}

export async function loadCompanySurveyComments(companyId: string): Promise<string[]> {
  const { data, error } = await supabase().rpc('company_survey_comments', { p_company: companyId });
  if (isMissing(error)) return [];
  if (error) throw new Error('Não foi possível carregar os comentários da pesquisa.');
  return (data ?? []).map((row: { comment: string }) => String(row.comment));
}

export interface PendingSurveyComment { responseId: string; companyName: string; periodMonth: string; comment: string }

export async function listPendingSurveyComments(): Promise<{ missing: true } | { missing: false; rows: PendingSurveyComment[] }> {
  const { data, error } = await supabase().rpc('ops_list_survey_comments');
  if (isMissing(error)) return { missing: true };
  if (error) throw new Error('Não foi possível carregar os comentários da pesquisa.');
  return { missing: false, rows: (data ?? []).map((row: Record<string, unknown>) => ({ responseId: String(row.response_id), companyName: String(row.company_name), periodMonth: String(row.period_month), comment: String(row.comment) })) };
}

export async function decideSurveyComment(responseId: string, decision: 'approved' | 'rejected'): Promise<{ ok: true } | { ok: false; message: string }> {
  const { error } = await supabase().rpc('ops_decide_survey_comment', { p_response: responseId, p_decision: decision });
  return error ? { ok: false, message: ruleMessage(error, 'Não foi possível registrar a decisão.') } : { ok: true };
}
