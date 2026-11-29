import { useEffect, useState } from 'react';
import { showToast } from '../app/toast';
import { confirmAction } from '../app/confirm-dialog';
import {
  aiTriageUiEnabled, automationHelp, automationLabels, automationReasonMax, immediateRiskButton, immediateRiskQueueLabel, immediateRiskTeamNotice, kindLabels,
  automationLogLabels, localFlagLabels, mteFactorsLabel, outcomeLabels, priorityLabels, riskCategoryLabel, rpFactorsTitle, validateAutomationChange, womenHotline, type AiAutomation,
} from '../domain/ai-triage';
import { emergencyLine } from '../domain/print-document';
import {
  loadAiAutomationLog, loadAiQueue, loadAiSettings, loadAiTriage, loadComplaintRpFactors, setAiAutomation, setComplaintImmediateRisk,
  type AiAutomationLogItem, type AiQueueItem, type AiSettings, type AiTriageItem, type RpFactor,
} from '../services/ai-triage';

// Telas da triagem por IA (ADR-0029, lote 9). Sem as funções no banco (PGRST202), cada bloco some.
const when = (value: string | null) => (value ? new Intl.DateTimeFormat('pt-BR', { dateStyle: 'short', timeStyle: 'short' }).format(new Date(value)) : '—');

// Trabalhador: "Estou em risco agora" no detalhe. Sim não volta a não (o banco recusa).
export type ImmediateRiskFn = (risk: boolean) => Promise<{ ok: true } | { ok: false; missing: boolean; message: string }>;

export function ImmediateRiskWorker({ complaintId, immediateRisk, open, onChanged, inform: save, note }: { complaintId: string; immediateRisk: boolean | undefined; open: boolean; onChanged: () => void; inform?: ImmediateRiskFn; note?: string }) {
  const [busy, setBusy] = useState(false);
  const [missing, setMissing] = useState(false);
  if (!aiTriageUiEnabled || immediateRisk === undefined || missing) return null;
  if (immediateRisk) return <section className="worker-detail-section risk-informed" role="note"><h3>Risco imediato informado</h3><p className="small">{immediateRiskTeamNotice}</p>{note && <p className="small"><strong>{note}</strong></p>}<p className="small">{emergencyLine} {womenHotline}</p></section>;
  if (!open) return null;
  async function inform() {
    if (!(await confirmAction({ title: 'Informar risco imediato?', text: `${immediateRiskTeamNotice}${note ? ` ${note}` : ''} Em perigo agora, procure ajuda: CVV 188, SAMU 192, Polícia Militar 190. ${womenHotline}`, confirmLabel: immediateRiskButton }))) return;
    setBusy(true); const result = await (save ? save(true) : setComplaintImmediateRisk(complaintId, true)); setBusy(false);
    if (!result.ok) { if (result.missing) { setMissing(true); return; } return showToast('error', result.message); }
    showToast('success', 'Risco imediato registrado. A equipe vê este caso primeiro.'); onChanged();
  }
  return <section className="worker-detail-section"><h3>Risco imediato</h3><p className="muted small">Se a situação mudou e há risco à sua segurança ou à de alguém, avise. {immediateRiskTeamNotice}</p>{note && <p className="muted small"><strong>{note}</strong></p>}<button className="btn" type="button" disabled={busy} onClick={inform}>{immediateRiskButton}</button></section>;
}

// Empresa: indícios dos fatores de risco psicossociais (só depois da liberação). Sem risco, prioridade ou confiança.
export function RpFactorsSection({ complaintId }: { complaintId: string }) {
  const [factors, setFactors] = useState<RpFactor[] | null>(null);
  useEffect(() => { if (!aiTriageUiEnabled) return; let active = true; loadComplaintRpFactors(complaintId).then(result => { if (active) setFactors(result.missing ? [] : result.value); }).catch(() => { if (active) setFactors([]); }); return () => { active = false; }; }, [complaintId]);
  if (!factors || !factors.length) return null;
  return <section className="commercial-panel rp-factors"><h2>{rpFactorsTitle}</h2><p className="muted small">Classificação automática do texto liberado, para orientar a apuração. Não é diagnóstico nem conclusão.</p>
    <ul className="rp-factor-list">{factors.map(factor => <li key={factor.code}><strong>{factor.code} · {factor.name}</strong>{factor.mteFactors.length > 0 && <p className="muted small">{mteFactorsLabel}: {factor.mteFactors.join('; ')}</p>}{factor.reportedSituation && <p><span className="muted small">Situação relatada: </span>{factor.reportedSituation}</p>}{factor.toVerify && <p><span className="muted small">A verificar: </span>{factor.toVerify}</p>}</li>)}</ul></section>;
}

// Operação: chave geral, com motivo e confirmação, e a trilha.
export function OpsAiSettings() {
  const [settings, setSettings] = useState<AiSettings | null>(null);
  const [log, setLog] = useState<AiAutomationLogItem[]>([]);
  const [missing, setMissing] = useState(false);
  const [state, setState] = useState<AiAutomation>('off');
  const [reason, setReason] = useState('');
  const [minConfidence, setMinConfidence] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [version, setVersion] = useState(0);
  useEffect(() => {
    let active = true;
    loadAiSettings().then(async result => {
      if (!active) return;
      if (result.missing) return setMissing(true);
      setSettings(result.value); setState(result.value.automation); setMinConfidence(result.value.minConfidence === null ? '' : String(result.value.minConfidence).replace('.', ','));
      const trail = await loadAiAutomationLog().catch(() => ({ missing: true as const }));
      if (active && !trail.missing) setLog(trail.value);
    }).catch(() => { if (active) setError('Não foi possível carregar a chave da IA.'); });
    return () => { active = false; };
  }, [version]);
  if (missing) return <p className="muted">A triagem por IA ainda não está disponível.</p>;
  if (!settings) return error ? <p className="field-error" role="alert">{error}</p> : <p className="muted">Carregando…</p>;
  async function save(event: React.FormEvent) {
    event.preventDefault();
    const problem = validateAutomationChange(state, reason, minConfidence);
    if (problem) return setError(problem);
    if (!(await confirmAction({ title: `Mudar a IA para "${automationLabels[state]}"?`, text: `${automationHelp[state]} A mudança fica registrada na trilha com o motivo.`, confirmLabel: 'Mudar a chave' }))) return;
    setBusy(true); const result = await setAiAutomation(state, reason, minConfidence.trim() ? Number(minConfidence.replace(',', '.')) : null); setBusy(false);
    if (!result.ok) return setError(result.message);
    showToast('success', 'Chave da IA atualizada.'); setReason(''); setError(''); setVersion(value => value + 1);
  }
  const logKeys = log.length ? Object.keys(log[0]) : [];
  return <div className="ai-settings">
    <section className="commercial-panel"><h2>Estado atual: {automationLabels[settings.automation]}</h2><p className="muted small">{automationHelp[settings.automation]} Confiança mínima: {settings.minConfidence === null ? '—' : settings.minConfidence.toLocaleString('pt-BR', { maximumFractionDigits: 2 })}. Última mudança: {when(settings.updatedAt)}.</p></section>
    <form className="commercial-panel" onSubmit={save} noValidate><h2>Mudar a chave</h2>
      <fieldset className="response-rating"><legend>Estado</legend>{(Object.keys(automationLabels) as AiAutomation[]).map(value => <label key={value} className="check-row"><input type="radio" name="ai-state" checked={state === value} onChange={() => { setState(value); setError(''); }} /> <span><strong>{automationLabels[value]}</strong> · {automationHelp[value]}</span></label>)}</fieldset>
      <label className="field">Confiança mínima (opcional, de 0 a 1)<input value={minConfidence} inputMode="decimal" onChange={event => { setMinConfidence(event.target.value); setError(''); }} placeholder="0,70" /></label>
      <label className="field">Motivo (obrigatório)<textarea rows={3} maxLength={automationReasonMax} value={reason} onChange={event => { setReason(event.target.value); setError(''); }} /><small className="muted">{reason.trim().length}/{automationReasonMax}</small></label>
      {error && <p className="field-error" role="alert">{error}</p>}
      <div className="ops-decision-actions"><button className="btn primary" type="submit" disabled={busy}>{busy ? 'Salvando…' : 'Mudar a chave'}</button></div>
    </form>
    {log.length > 0 && <section className="commercial-panel"><h2>Trilha da chave</h2><div className="contact-admin-table-wrap"><table className="contact-admin-table"><thead><tr>{logKeys.map(key => <th key={key}>{automationLogLabels[key] ?? key}</th>)}</tr></thead><tbody>{log.map((row, index) => <tr key={index}>{logKeys.map(key => <td key={key}>{/_at$/.test(key) ? when(row[key] as string | null) : (key === 'state' || key === 'automation') && typeof row[key] === 'string' ? automationLabels[row[key] as AiAutomation] ?? String(row[key]) : typeof row[key] === 'number' ? (row[key] as number).toLocaleString('pt-BR') : String(row[key] ?? '—')}</td>)}</tr>)}</tbody></table></div></section>}
  </div>;
}

// Operação: o que a IA deixou para a equipe. A ordem vem do banco (risco imediato, risco alto e prioridade no topo).
export function OpsAiQueue({ onOpenComplaint }: { onOpenComplaint: (id: string) => void }) {
  const [rows, setRows] = useState<AiQueueItem[] | null>(null);
  const [missing, setMissing] = useState(false);
  useEffect(() => { let active = true; loadAiQueue().then(result => { if (!active) return; if (result.missing) { setMissing(true); setRows([]); } else setRows(result.value); }).catch(() => { if (active) setRows([]); }); return () => { active = false; }; }, []);
  if (rows === null) return <p className="muted">Carregando…</p>;
  if (missing) return <p className="muted">A triagem por IA ainda não está disponível.</p>;
  if (!rows.length) return <p className="muted">Nada da IA aguardando a equipe.</p>;
  return <div className="contact-admin-table-wrap"><table className="contact-admin-table ai-queue"><thead><tr><th>Protocolo</th><th>Tipo</th><th>Desfecho</th><th>Sinais</th><th>Confiança</th><th>Quando</th><th>Ação</th></tr></thead><tbody>
    {rows.map((row, index) => <tr key={`${row.kind}-${row.complaintId ?? row.responseId ?? index}`} className={row.immediateRisk ? 'ai-immediate' : row.highRisk ? 'ai-high' : undefined}>
      <td><strong>{row.protocol}</strong>{row.immediateRisk && <span className="worker-status retida">{immediateRiskQueueLabel}</span>}{!row.immediateRisk && row.highRisk && <span className="worker-status retida">Possível risco alto</span>}</td>
      <td>{kindLabels[row.kind] ?? row.kind}{row.priority && <small>Prioridade: {priorityLabels[row.priority] ?? row.priority}</small>}</td>
      <td>{outcomeLabels[row.outcome] ?? row.outcome}{row.errorCode && <small>Erro: {row.errorCode}</small>}</td>
      <td>{[...localFlagLabels(row.localFlags), ...row.riskCategories.map(riskCategoryLabel), ...row.issueCodes].map(label => <small key={label}>{label}</small>)}</td>
      <td className="num">{row.confidence === null ? '—' : row.confidence.toLocaleString('pt-BR', { maximumFractionDigits: 2 })}</td>
      <td>{when(row.decidedAt)}</td>
      <td>{row.complaintId && <button className="btn" type="button" onClick={() => onOpenComplaint(row.complaintId as string)}>Abrir caso</button>}</td>
    </tr>)}
  </tbody></table></div>;
}

// Operação: histórico da classificação no detalhe do caso.
export function OpsAiTriage({ complaintId }: { complaintId: string }) {
  const [items, setItems] = useState<AiTriageItem[] | null>(null);
  useEffect(() => { if (!aiTriageUiEnabled) return; let active = true; loadAiTriage(complaintId).then(result => { if (active) setItems(result.missing ? [] : result.value); }).catch(() => { if (active) setItems([]); }); return () => { active = false; }; }, [complaintId]);
  if (!items || !items.length) return null;
  return <section className="worker-detail-section ai-triage"><h3>Triagem da IA</h3>
    {items.map((item, index) => <div key={index} className="ai-triage-item">
      {item.highRiskReason && <p className="notice warn small"><strong>Possível risco alto:</strong> {item.highRiskReason}</p>}
      {item.factors.length ? <ul className="rp-factor-list">{item.factors.map(factor => <li key={factor.code}><strong>{factor.code} · {factor.name}</strong>{factor.reportedSituation && <p className="small">{factor.reportedSituation}</p>}{factor.toVerify && <p className="small muted">A verificar: {factor.toVerify}</p>}</li>)}</ul> : <p className="muted small">Sem fatores apontados.</p>}
      {(item.modelReturned || item.promptVersion) && <p className="muted small">{[item.modelReturned && `Modelo: ${item.modelReturned}`, item.promptVersion && `Versão das instruções: ${item.promptVersion}`].filter(Boolean).join(" · ")}</p>}
    </div>)}
  </section>;
}
