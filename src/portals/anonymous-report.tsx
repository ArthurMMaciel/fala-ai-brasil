import { useCallback, useEffect, useMemo, useState } from 'react';
import { showToast } from '../app/toast';
import { ComplaintWizard } from './complaint-wizard';
import { Detail } from './worker-portal-live';
import { reportModes } from '../domain/report-modes';
import {
  anonymousConfidentialAlternative, anonymousCredentialsText, anonymousEmergency, anonymousKeyConfirm, anonymousKeyLeaveWarning, anonymousKeyWarning,
  anonymousLegalInReview, anonymousLosses, anonymousLossesConfirm, formatAnonKey, validateAnonAccess,
} from '../domain/anonymous-report';
import { loadAnonymousComplaint, type AnonCredentials, type AnonymousCase } from '../services/anonymous-report';

// Manifestação anônima, sem conta (ADR-0030). Protocolo e chave ficam só na memória desta tela: nada vai para o
// armazenamento do navegador, para o endereço ou para log. Ao recarregar a página, é preciso digitar de novo.

function AnonymousIntro({ onContinue }: { onContinue: () => void }) {
  const [read, setRead] = useState(false);
  return <section className="anon-intro">
    <div className="worker-portal-heading"><div><span className="editorial-eyebrow">Sem conta</span><h2>{reportModes.anonymous.title}</h2><p className="muted">{reportModes.anonymous.text}</p></div></div>
    <div className="notice warn anon-emergency" role="note"><strong>{anonymousEmergency}</strong></div>
    <h3>Antes de continuar, saiba o que muda</h3>
    <ul className="anon-losses">{anonymousLosses.map(item => <li key={item.title}><strong>{item.title}.</strong> {item.text}</li>)}</ul>
    {anonymousLegalInReview && <p className="legal-review-banner">Texto sobre registros técnicos de acesso em revisão jurídica.</p>}
    <p className="muted small">{anonymousConfidentialAlternative} <a href="/#cadastrar">Fazer manifestação sigilosa</a></p>
    <label className="check-row"><input type="checkbox" checked={read} onChange={event => setRead(event.target.checked)} /> <span>{anonymousLossesConfirm}</span></label>
    <div className="nav-actions"><a className="btn" href="/acompanhar">Já tenho protocolo e chave</a><button className="btn primary" type="button" disabled={!read} onClick={onContinue}>Continuar sem conta</button></div>
  </section>;
}

export function AnonymousKeyScreen({ credentials, companyName, onTrack }: { credentials: AnonCredentials; companyName: string; onTrack: () => void }) {
  const [saved, setSaved] = useState(false);
  const [copyFailed, setCopyFailed] = useState(false);
  // Enquanto a pessoa não confirmar que guardou, o navegador pergunta antes de sair ou recarregar.
  useEffect(() => {
    if (saved) return;
    const warn = (event: BeforeUnloadEvent) => { event.preventDefault(); event.returnValue = anonymousKeyLeaveWarning; };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [saved]);
  async function copy() {
    try { await navigator.clipboard.writeText(anonymousCredentialsText(credentials.protocol, credentials.key)); setCopyFailed(false); showToast('success', 'Protocolo e chave copiados.'); }
    catch { setCopyFailed(true); }
  }
  return <section className="anon-key">
    <div className="worker-portal-heading"><div><span className="editorial-eyebrow">Manifestação anônima enviada</span><h2>Guarde seu protocolo e sua chave</h2><p className="muted">Empresa: <strong>{companyName}</strong>. A equipe confere o seu relato antes de liberar para a empresa.</p></div></div>
    <div className="notice warn" role="alert"><strong>{anonymousKeyWarning}</strong></div>
    <dl className="anon-credentials">
      <div><dt>Protocolo</dt><dd><code>{credentials.protocol}</code></dd></div>
      <div><dt>Chave</dt><dd><code className="anon-key-value">{formatAnonKey(credentials.key)}</code></dd></div>
    </dl>
    <div className="nav-actions"><button className="btn" type="button" onClick={copy}>Copiar protocolo e chave</button></div>
    {copyFailed && <p className="field-error" role="alert">Não foi possível copiar. Anote o protocolo e a chave acima em um lugar seguro.</p>}
    <p className="muted small">Não envie a chave a ninguém. Quem tiver o protocolo e a chave consegue ver e agir sobre esta manifestação. Para acompanhar, use “Acompanhar manifestação anônima” no site.</p>
    <label className="check-row"><input type="checkbox" checked={saved} onChange={event => setSaved(event.target.checked)} /> <span>{anonymousKeyConfirm}</span></label>
    <div className="nav-actions"><a className={`btn${saved ? '' : ' disabled'}`} href="/" aria-disabled={!saved} onClick={event => { if (!saved) event.preventDefault(); }}>Sair</a><button className="btn primary" type="button" disabled={!saved} onClick={onTrack}>Acompanhar agora</button></div>
  </section>;
}

export function AnonymousTracking({ initial }: { initial?: AnonCredentials }) {
  const [protocol, setProtocol] = useState(initial?.protocol ?? '');
  const [key, setKey] = useState(initial?.key ?? '');
  const [credentials, setCredentials] = useState<AnonCredentials | null>(initial ?? null);
  const [data, setData] = useState<AnonymousCase | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const load = useCallback(async (next: AnonCredentials) => {
    setBusy(true); const result = await loadAnonymousComplaint(next).catch(() => ({ missing: false as const, ok: false as const, message: 'Não foi possível consultar agora. Tente de novo em alguns minutos.' })); setBusy(false);
    if (result.missing) { setCredentials(null); return setError('O acompanhamento anônimo ainda não está disponível.'); }
    if (!result.ok) { setCredentials(null); setData(null); return setError(result.message); }
    setError(''); setCredentials(next); setData(result.value);
  }, []);
  useEffect(() => { if (initial) load(initial); }, [initial, load]);
  function submit(event: React.FormEvent) {
    event.preventDefault();
    const problem = validateAnonAccess(protocol, key);
    if (problem) return setError(problem);
    load({ protocol, key });
  }
  // Objeto estável: o detalhe recarrega quando os dados mudam, não a cada desenho da tela.
  const anon = useMemo(() => (credentials && data ? { credentials, data } : null), [credentials, data]);
  function exit() { setCredentials(null); setData(null); setKey(''); setProtocol(''); setError(''); window.scrollTo({ top: 0 }); }
  if (anon) return <Detail complaint={anon.data.complaint} company={anon.data.company} onBack={exit} onChanged={() => load(anon.credentials)} anon={anon} />;
  return <section className="anon-access">
    <div className="worker-portal-heading"><div><span className="editorial-eyebrow">Sem conta</span><h2>Acompanhar manifestação anônima</h2><p className="muted">Digite o protocolo e a chave que apareceram quando você enviou. A chave não pode ser recuperada.</p></div></div>
    <form className="anon-access-form" onSubmit={submit} noValidate>
      <label className="field">Protocolo<input value={protocol} maxLength={40} autoComplete="off" spellCheck={false} onChange={event => { setProtocol(event.target.value); setError(''); }} placeholder="EAB-0000-000" /></label>
      <label className="field">Chave<input value={key} maxLength={40} autoComplete="off" autoCapitalize="characters" spellCheck={false} onChange={event => { setKey(event.target.value); setError(''); }} placeholder="XXXXX-XXXXX-XXXXX-XXXXX" /></label>
      {error && <p className="field-error" role="alert">{error}</p>}
      <div className="nav-actions"><a className="btn" href="/anonimo">Fazer manifestação anônima</a><button className="btn primary" type="submit" disabled={busy}>{busy ? 'Consultando…' : 'Acompanhar'}</button></div>
    </form>
    <p className="muted small">{anonymousEmergency}</p>
  </section>;
}

type Phase = 'intro' | 'form' | 'key' | 'track';

export function AnonymousReportFlow() {
  const [phase, setPhase] = useState<Phase>('intro');
  const [sent, setSent] = useState<{ credentials: AnonCredentials; companyName: string } | null>(null);
  const go = (next: Phase) => { setPhase(next); window.scrollTo({ top: 0 }); };
  if (phase === 'track' && sent) return <AnonymousTracking initial={sent.credentials} />;
  if (phase === 'key' && sent) return <AnonymousKeyScreen credentials={sent.credentials} companyName={sent.companyName} onTrack={() => go('track')} />;
  if (phase === 'form') return <ComplaintWizard companies={[]} onCancel={() => go('intro')} onCreated={() => go('intro')} onAnonymousCreated={(credentials, companyName) => { setSent({ credentials, companyName }); go('key'); }} />;
  return <AnonymousIntro onContinue={() => go('form')} />;
}
