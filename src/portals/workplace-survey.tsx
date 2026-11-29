import { useEffect, useRef, useState } from 'react';
import { showToast } from '../app/toast';
import { confirmAction } from '../app/confirm-dialog';
import {
  commentHelp, commentMax, commentQuestion, emptySurvey, exitLabels, exitQuestion, groupLabels, groupSurveySummary, insufficientText, notApplicableLabel,
  quarterLabel, recommendLabels, recommendQuestion, safetyNote, scaleLabels, situationLabels, surveyBiasNote, surveyButtonLabel, surveyConfidentiality,
  surveyConfidentialityInReview, surveyGroups, surveyIntro, surveyTitle, validateSurvey, type ExitAnswer, type Recommend, type SurveyAnswers, type SurveyGroupSummary,
  type SurveySituation,
} from '../domain/workplace-survey';
import { decideSurveyComment, listPendingSurveyComments, loadCompanySurveyComments, loadCompanySurveySummary, mySurveyAnswered, submitWorkplaceSurvey, type PendingSurveyComment } from '../services/survey';

// Pesquisa "Escuta sobre o Ambiente de Trabalho" (ADR-0028). O modal é opcional e só manda o id da manifestação, para
// o banco achar a empresa; a resposta não fica ligada à manifestação nem ao trabalhador.

export type SurveySubmitFn = (answers: SurveyAnswers) => Promise<{ ok: true } | { ok: false; message: string }>;

export function SurveyModal({ complaintId, companyName, onClose, onSent, submit }: { complaintId: string; companyName: string; onClose: () => void; onSent: () => void; submit?: SurveySubmitFn }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [answers, setAnswers] = useState<SurveyAnswers>(emptySurvey());
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  useEffect(() => { const node = dialog.current; if (node && !node.open) node.showModal(); return () => node?.close(); }, []);
  const change = (next: Partial<SurveyAnswers>) => { setAnswers(current => ({ ...current, ...next })); setError(''); };
  const setItem = (key: string, value: number | null) => { setAnswers(current => ({ ...current, items: { ...current.items, [key]: value } })); setError(''); };
  async function send(event: React.FormEvent) {
    event.preventDefault();
    const problem = validateSurvey(answers);
    if (problem) return setError(problem);
    setBusy(true); const result = await (submit ? submit(answers) : submitWorkplaceSurvey(complaintId, answers)); setBusy(false);
    if (!result.ok) return setError(result.message);
    showToast('success', 'Pesquisa enviada. Obrigado pela participação.');
    onSent();
  }
  async function close() {
    const started = validateSurvey(answers) === null;
    if (started && !(await confirmAction({ title: 'Sair sem enviar a pesquisa?', text: 'As respostas marcadas não serão guardadas.', confirmLabel: 'Sair sem enviar' }))) return;
    onClose();
  }
  return <dialog ref={dialog} className="survey-dialog" aria-labelledby="survey-title" onCancel={event => { event.preventDefault(); close(); }}>
    <form className="survey-form" onSubmit={send} noValidate>
      <header className="survey-head"><div><span className="editorial-eyebrow">Opcional · {companyName}</span><h2 id="survey-title">{surveyTitle}</h2></div><button type="button" className="text-action" onClick={close} aria-label="Fechar a pesquisa">Fechar</button></header>
      {surveyIntro.map(text => <p className="muted" key={text}>{text}</p>)}
      <p className="survey-confidential"><strong>{surveyConfidentiality}</strong></p>
      {surveyConfidentialityInReview && <p className="legal-review-banner">Texto em revisão jurídica.</p>}
      <fieldset className="survey-question"><legend>Qual é a sua situação em relação à empresa?</legend>
        {(Object.keys(situationLabels) as SurveySituation[]).map(value => <label key={value} className="check-row"><input type="radio" name="survey-situation" checked={answers.situation === value} onChange={() => change({ situation: value, exit: value === 'former' ? answers.exit : '' })} /> <span>{situationLabels[value]}</span></label>)}
      </fieldset>
      <p className="survey-scale-help">No período que você considerou, com que frequência cada situação aconteceu? Marque uma opção por linha ou pule.</p>
      {surveyGroups.map(group => <section className="survey-group" key={group.title}><h3>{group.title}</h3>
        {group.items.map(item => <fieldset className="survey-item" key={item.key}><legend><span className="survey-n">{item.number}.</span> {item.text}</legend>
          <div className="survey-options">
            {scaleLabels.map((label, index) => <label key={label} className="survey-option"><input type="radio" name={`survey-${item.key}`} checked={answers.items[item.key] === index + 1} onChange={() => setItem(item.key, index + 1)} /><span>{label}</span></label>)}
            {item.allowsNotApplicable && <label className="survey-option"><input type="radio" name={`survey-${item.key}`} checked={answers.items[item.key] === 0} onChange={() => setItem(item.key, 0)} /><span>{notApplicableLabel}</span></label>}
            {answers.items[item.key] !== undefined && answers.items[item.key] !== null && <button type="button" className="text-action survey-clear" onClick={() => setItem(item.key, null)}>Limpar</button>}
          </div></fieldset>)}
      </section>)}
      <fieldset className="survey-question"><legend>{recommendQuestion}</legend><div className="survey-options">
        {(Object.keys(recommendLabels) as Recommend[]).map(value => <label key={value} className="survey-option"><input type="radio" name="survey-q15" checked={answers.recommend === value} onChange={() => change({ recommend: value })} /><span>{recommendLabels[value]}</span></label>)}
      </div></fieldset>
      {answers.situation === 'former' && <fieldset className="survey-question"><legend>{exitQuestion}</legend><div className="survey-options">
        {(Object.keys(exitLabels) as ExitAnswer[]).map(value => <label key={value} className="survey-option"><input type="radio" name="survey-q16" checked={answers.exit === value} onChange={() => change({ exit: value })} /><span>{exitLabels[value]}</span></label>)}
      </div></fieldset>}
      <label className="field survey-comment">Comentário opcional: {commentQuestion}<textarea rows={4} maxLength={commentMax} value={answers.comment} onChange={event => change({ comment: event.target.value })} aria-describedby="survey-comment-help" /><small id="survey-comment-help" className="muted">{commentHelp} {answers.comment.length}/{commentMax}</small></label>
      {error && <p className="field-error" role="alert">{error}</p>}
      <div className="nav-actions"><button type="button" className="btn" onClick={close}>Agora não</button><button type="submit" className="btn primary" disabled={busy}>{busy ? 'Enviando…' : 'Enviar pesquisa'}</button></div>
    </form>
  </dialog>;
}

// Oferta da pesquisa numa manifestação do próprio trabalhador. Sem a função no banco, não aparece nada.
export function SurveyOffer({ complaintId, companyName, intro = true, answered, submit }: { complaintId: string; companyName: string; intro?: boolean; answered?: boolean; submit?: SurveySubmitFn }) {
  const [state, setState] = useState<'loading' | 'missing' | 'open' | 'answered'>(answered === undefined ? 'loading' : answered ? 'answered' : 'open');
  const [modal, setModal] = useState(false);
  useEffect(() => { if (answered !== undefined) return; let active = true; mySurveyAnswered(complaintId).then(result => { if (active) setState(result.missing ? 'missing' : result.answered ? 'answered' : 'open'); }).catch(() => { if (active) setState('missing'); }); return () => { active = false; }; }, [complaintId, answered]);
  if (state === 'loading' || state === 'missing') return null;
  if (state === 'answered') return <section className="worker-detail-section survey-offer"><h3>{surveyTitle}</h3><p className="muted small">Pesquisa respondida. Obrigado pela participação.</p></section>;
  return <section className="worker-detail-section survey-offer"><h3>{surveyTitle}</h3>
    {intro && <p className="muted small">Opcional. Suas respostas entram só em resultados agrupados da empresa, sem ligação com esta manifestação.</p>}
    <button type="button" className="btn" onClick={() => setModal(true)}>{surveyButtonLabel}</button>
    {modal && <SurveyModal complaintId={complaintId} companyName={companyName} submit={submit} onClose={() => setModal(false)} onSent={() => { setModal(false); setState('answered'); }} />}
  </section>;
}

const percent = (value: number | undefined) => (value === undefined ? '—' : `${value.toLocaleString('pt-BR', { maximumFractionDigits: 1 })}%`);
const average = (value: number) => value.toLocaleString('pt-BR', { minimumFractionDigits: 1, maximumFractionDigits: 2 });

function SurveyGroupCard({ group }: { group: SurveyGroupSummary }) {
  const title = groupLabels[group.situation] ?? group.situation;
  if (group.insufficient) return <article className="commercial-panel survey-result"><h3>{title}</h3><p className="muted">{insufficientText}</p></article>;
  return <article className="commercial-panel survey-result"><h3>{title}</h3><p className="muted small">{group.respondents ?? 0} respostas. Médias de 1 (Nunca) a 5 (Sempre); quanto maior, melhor a experiência.</p>
    <table className="survey-table"><thead><tr><th>Dimensão</th><th className="num">Média</th><th className="num">Sem resposta</th></tr></thead><tbody>
      {group.dimensions.map(dimension => <tr key={dimension.metric}><td>{dimension.label}{dimension.metric === 'safety' && <small className="muted"> ({safetyNote})</small>}</td><td className="num">{average(dimension.value)}</td><td className="num">{dimension.noAnswerRate === null ? '—' : percent(dimension.noAnswerRate * 100)}</td></tr>)}
    </tbody></table>
    <p className="small"><strong>Recomendaria a empresa:</strong> Sim {percent(group.recommend.yes)} · Talvez {percent(group.recommend.maybe)} · Não {percent(group.recommend.no)}</p>
    {group.situation === 'former' && <p className="small"><strong>Condições influenciaram a saída:</strong> Significativamente {percent(group.exit.significantly)} · Parcialmente {percent(group.exit.partially)} · Não {percent(group.exit.no)}</p>}
  </article>;
}

// Resultados para a empresa: só trimestres fechados e grupos com 5 ou mais respostas (ADR-0028, D4 e D5).
export function CompanySurveyResults({ companyId }: { companyId: string }) {
  const [groups, setGroups] = useState<SurveyGroupSummary[] | null>(null);
  const [comments, setComments] = useState<string[]>([]);
  const [state, setState] = useState<'loading' | 'missing' | 'error' | 'ready'>('loading');
  useEffect(() => {
    let active = true;
    loadCompanySurveySummary(companyId).then(async result => {
      if (!active) return;
      if (result.missing) return setState('missing');
      setGroups(groupSurveySummary(result.rows));
      setComments(await loadCompanySurveyComments(companyId).catch(() => []));
      if (active) setState('ready');
    }).catch(() => { if (active) setState('error'); });
    return () => { active = false; };
  }, [companyId]);
  const head = <div className="commercial-page-head"><div><span className="editorial-eyebrow">Pesquisa opcional dos trabalhadores</span><h1>{surveyTitle}</h1><p>Resultados agrupados por trimestre fechado, separados entre trabalhadores ativos e ex-trabalhadores.</p></div></div>;
  if (state === 'loading') return <>{head}<p className="muted">Carregando…</p></>;
  if (state === 'missing') return <>{head}<section className="commercial-panel"><p className="muted">A pesquisa ainda não está disponível.</p></section></>;
  if (state === 'error') return <>{head}<section className="commercial-panel"><p className="field-error" role="alert">Não foi possível carregar os resultados da pesquisa.</p></section></>;
  const quarters = [...new Set((groups ?? []).map(group => group.quarter))];
  return <>{head}
    <div className="commercial-callout">{surveyBiasNote}</div>
    {!quarters.length ? <section className="commercial-panel"><p className="muted">{insufficientText}</p></section>
      : quarters.map(quarter => <section className="survey-quarter" key={quarter}><h2>{quarterLabel(quarter)}</h2><div className="commercial-grid-two">{(groups ?? []).filter(group => group.quarter === quarter).map(group => <SurveyGroupCard key={group.situation} group={group} />)}</div></section>)}
    {comments.length > 0 && <section className="commercial-panel"><h2>Comentários</h2><p className="muted small">Revisados pela equipe, sem data e em ordem aleatória.</p><ul className="survey-comments">{comments.map((comment, index) => <li key={index}>{comment}</li>)}</ul></section>}
  </>;
}

// Operação: comentários pendentes com o nome da empresa e o mês, nada mais (ADR-0028, D6). Aprova ou recusa inteiro.
export function OpsSurveyComments() {
  const [rows, setRows] = useState<PendingSurveyComment[] | null>(null);
  const [missing, setMissing] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const [version, setVersion] = useState(0);
  useEffect(() => { let active = true; listPendingSurveyComments().then(result => { if (!active) return; if (result.missing) { setMissing(true); setRows([]); } else setRows(result.rows); }).catch(() => { if (active) setRows([]); }); return () => { active = false; }; }, [version]);
  async function decide(row: PendingSurveyComment, decision: 'approved' | 'rejected') {
    if (decision === 'approved' && !(await confirmAction({ title: 'Aprovar o comentário?', text: 'A empresa passa a ver este texto, sem data, quando o grupo do trimestre tiver 5 ou mais respostas. O texto não é editado.', confirmLabel: 'Aprovar' }))) return;
    setBusy(row.responseId); const result = await decideSurveyComment(row.responseId, decision); setBusy(null);
    if (!result.ok) return showToast('error', result.message);
    showToast('success', decision === 'approved' ? 'Comentário aprovado.' : 'Comentário recusado.');
    setVersion(value => value + 1);
  }
  if (rows === null) return <p className="muted">Carregando…</p>;
  if (missing) return <p className="muted">A pesquisa ainda não está disponível.</p>;
  if (!rows.length) return <p className="muted">Nenhum comentário aguardando revisão.</p>;
  const month = (value: string) => new Intl.DateTimeFormat('pt-BR', { month: 'long', year: 'numeric', timeZone: 'UTC' }).format(new Date(`${value.slice(0, 10)}T00:00:00Z`));
  return <div className="survey-moderation">
    <p className="muted small">Recuse o comentário que tiver nome, cargo único, data ou detalhe que identifique alguém. O texto não é editado.</p>
    {rows.map(row => <article className="commercial-panel" key={row.responseId}><p className="small muted">{row.companyName} · {month(row.periodMonth)}</p><p className="worker-original">{row.comment}</p>
      <div className="ops-decision-actions"><button className="btn primary" disabled={busy === row.responseId} onClick={() => decide(row, 'approved')}>Aprovar</button><button className="btn" disabled={busy === row.responseId} onClick={() => decide(row, 'rejected')}>Recusar</button></div></article>)}
  </div>;
}
