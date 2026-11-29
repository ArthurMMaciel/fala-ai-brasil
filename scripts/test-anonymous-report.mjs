import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import ts from 'typescript';

// ADR-0030 (manifestação anônima, sem conta), contrato do Back de 2026-11-29. Supabase simulado; dados inventados.
const compile = file => ts.transpileModule(readFileSync(file, 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.ES2022 } }).outputText;
const asUrl = code => `data:text/javascript;base64,${Buffer.from(code).toString('base64')}`;
const brandUrl = asUrl(compile('src/domain/brand.ts'));
const domainUrl = asUrl(compile('src/domain/anonymous-report.ts').replace(/from ['"]\.\/brand['"]/, `from '${brandUrl}'`));
const anon = await import(domainUrl);
const reportModes = await import(asUrl(compile('src/domain/report-modes.ts').replace(/from ['"]\.\/brand['"]/, `from '${brandUrl}'`)));

const accountStub = asUrl('export const supabase = () => globalThis.__sb;');
const dataStub = asUrl(`
export const complaintPayload = (input, share) => ({ company_cnpj: input.companyCnpj, company_manual: input.companyManual, title: input.title, original_content: input.original, shared_content: share ? input.shared : null });
export const rpcError = (error, fallback) => error.code === 'P0001' ? error.message : fallback;
export const workerTimeline = (events, responses) => [...events.map(e => ({ kind: 'event', status: e.status })), ...responses.map(r => ({ kind: 'response', id: r.id }))];`);
const surveyStub = asUrl('export const surveyPayload = answers => ({ v: answers.v });');
const service = await import(asUrl(compile('src/services/anonymous-report.ts')
  .replace(/from ['"]\.\/account['"]/, `from '${accountStub}'`).replace(/from ['"]\.\/data['"]/, `from '${dataStub}'`)
  .replace(/from ['"]\.\.\/domain\/anonymous-report['"]/, `from '${domainUrl}'`).replace(/from ['"]\.\.\/domain\/workplace-survey['"]/, `from '${surveyStub}'`)));

function fakeSupabase({ invoke, rpc } = {}) {
  const calls = { invoke: [], rpc: [] };
  globalThis.__sb = {
    functions: { async invoke(name, options) { calls.invoke.push({ name, body: options.body }); return invoke ? invoke(name, options) : { data: { protocol: 'EAB-2026-900', key: 'ABCDEFGHJKMNPQRSTUVW' }, error: null }; } },
    async rpc(name, params) { calls.rpc.push({ name, params }); return rpc ? rpc(name, params) : { data: null, error: null }; },
  };
  return calls;
}
const httpError = (status, body) => ({ data: null, error: { name: 'FunctionsHttpError', context: { status, json: async () => body } } });
const input = { companyId: '', companyCnpj: '11222333000181', companyManual: { name: 'TESTE Empresa', city: 'TESTE Cidade', state: 'SP' }, category: 'Outro', title: 'TESTE título', original: 'TESTE relato inventado.', shared: 'TESTE relato inventado.', expectedOutcomes: [] };
const creds = { protocol: ' eab-2026-900 ', key: 'abcde-fghjk mnpqr-stuvw' };

test('chave: 20 caracteres do alfabeto sem ambíguos; conferência ignora caixa, espaços e traços; exibição 5-5-5-5', () => {
  assert.equal(anon.anonKeyAlphabet, 'ABCDEFGHJKMNPQRSTUVWXYZ23456789');
  assert.equal(anon.normalizeAnonKey('abcde-fghjk mnpqr-stuvw'), 'ABCDEFGHJKMNPQRSTUVW');
  assert.equal(anon.isValidAnonKey('abcde-fghjk mnpqr-stuvw'), true);
  assert.equal(anon.isValidAnonKey('ABCDEFGHJKMNPQRSTUV'), false, '19 caracteres');
  assert.equal(anon.isValidAnonKey('ABCDEFGHJKMNPQRSTUV0'), false, 'zero não faz parte do alfabeto');
  assert.equal(anon.isValidAnonKey('ABCDEFGHJKMNPQRSTUVI'), false, 'I não faz parte do alfabeto');
  assert.equal(anon.formatAnonKey('ABCDEFGHJKMNPQRSTUVW'), 'ABCDE-FGHJK-MNPQR-STUVW');
  assert.equal(anon.validateAnonAccess('', 'ABCDEFGHJKMNPQRSTUVW'), 'Informe o protocolo.');
  assert.match(anon.validateAnonAccess('EAB-2026-1', 'curta'), /20 letras e números/);
  assert.equal(anon.validateAnonAccess('EAB-2026-1', 'ABCDE FGHJK MNPQR STUVW'), null);
});

test('antes do envio: o que se perde (ADR-0030, item 5) e os telefones de emergência', () => {
  const text = anon.anonymousLosses.map(item => `${item.title} ${item.text}`).join(' ');
  assert.equal(anon.anonymousLosses.length, 4);
  assert.match(text, /Sem aviso por e-mail/);
  assert.match(text, /Sem recuperação da chave/);
  assert.match(text, /Sem contato da equipe/);
  assert.match(text, /pode(m)? (identificar|permitir que a empresa reconheça)/);
  for (const phone of ['CVV 188', 'SAMU 192', '190']) assert.ok(anon.anonymousEmergency.includes(phone), phone);
  assert.equal(anon.anonymousLegalInReview, true, 'acréscimo jurídico ainda em revisão');
  assert.doesNotMatch(`${text} ${anon.anonymousKeyWarning}`, /anonimato|garantid|100%|impossível identificar/i);
  assert.match(anon.anonymousKeyWarning, /única vez/);
  assert.match(anon.anonymousRiskNoContact, /não tem como falar com você/);
  for (const phone of ['CVV 188', 'SAMU 192', '190']) assert.ok(anon.anonymousRiskNoContact.includes(phone), phone);
  assert.match(anon.anonymousCredentialsText('EAB-1', 'ABCDEFGHJKMNPQRSTUVW'), /Chave: ABCDE-FGHJK-MNPQR-STUVW/);
});

test('chave da anônima desligada até o texto jurídico; com ela, as duas modalidades aparecem', () => {
  assert.equal(reportModes.anonymousReportEnabled, false);
  assert.deepEqual(reportModes.visibleReportModes().map(mode => mode.title), ['Manifestação sigilosa']);
});

test('envio: só pela Edge Function anon-complaint, com share true, e protocolo e chave devolvidos', async () => {
  const calls = fakeSupabase();
  const result = await service.createAnonymousComplaint(input);
  assert.deepEqual(result, { ok: true, value: { protocol: 'EAB-2026-900', key: 'ABCDEFGHJKMNPQRSTUVW' } });
  assert.equal(calls.invoke[0].name, 'anon-complaint');
  assert.equal(calls.invoke[0].body.share, true);
  assert.equal(calls.invoke[0].body.complaint.company_cnpj, '11222333000181');
  assert.equal(calls.invoke[0].body.complaint.shared_content, 'TESTE relato inventado.');
  assert.equal(calls.rpc.length, 0, 'sem RPC direta no envio');
});

test('envio: 400 mostra a mensagem do servidor (inclusive limites); 500, rede ou corpo estranho mostram mensagem genérica', async () => {
  fakeSupabase({ invoke: () => httpError(400, { status: 'invalid', message: 'Muitos envios agora. Tente de novo mais tarde.' }) });
  assert.deepEqual(await service.createAnonymousComplaint(input), { ok: false, message: 'Muitos envios agora. Tente de novo mais tarde.' });
  fakeSupabase({ invoke: () => httpError(500, { status: 'error', message: 'detalhe interno' }) });
  assert.match((await service.createAnonymousComplaint(input)).message, /^Não foi possível registrar agora/);
  fakeSupabase({ invoke: () => { throw new Error('rede'); } });
  assert.match((await service.createAnonymousComplaint(input)).message, /^Não foi possível registrar agora/);
  fakeSupabase({ invoke: () => ({ data: { protocol: 'EAB-1' }, error: null }) });
  assert.equal((await service.createAnonymousComplaint(input)).ok, false, 'sem chave na resposta');
});

test('acompanhamento: protocolo em maiúsculas e chave normalizada; leitura monta o caso sem id interno', async () => {
  const calls = fakeSupabase({ rpc: () => ({ error: null, data: {
    complaint: { protocol: 'EAB-2026-900', category: 'Outro', title: 'TESTE', status: 'answered', worker_feedback: null, created_at: '2026-11-29T12:00:00Z', incident_period: null, recurrence: null, expected_outcomes: ['Receber uma resposta'], immediate_risk: false, company_name: 'TESTE Empresa', company_city: 'TESTE Cidade', company_state: 'SP' },
    original: 'TESTE relato', shared: 'TESTE relato', events: [{ id: 'e1', status: 'received' }], responses: [{ id: 'r1' }], ratings: [{ response_id: 'r1', rating: 'yes', created_at: '2026-11-29T13:00:00Z' }], survey_answered: true,
  } }) });
  const result = await service.loadAnonymousComplaint(creds);
  assert.deepEqual(calls.rpc[0], { name: 'anon_get_complaint', params: { p_protocol: 'EAB-2026-900', p_key: 'ABCDEFGHJKMNPQRSTUVW' } });
  assert.equal(result.ok, true);
  assert.equal(result.value.complaint.id, 'EAB-2026-900');
  assert.equal(result.value.complaint.immediateRisk, false);
  assert.deepEqual(result.value.company, { id: '', name: 'TESTE Empresa', city: 'TESTE Cidade', state: 'SP' });
  assert.equal(result.value.detail.timeline.length, 2);
  assert.deepEqual(result.value.ratings, [{ responseId: 'r1', rating: 'yes', createdAt: '2026-11-29T13:00:00Z' }]);
  assert.equal(result.value.surveyAnswered, true);
});

test('acompanhamento: protocolo ou chave errados mostram a mensagem única do banco; sem a função, missing', async () => {
  fakeSupabase({ rpc: () => ({ data: null, error: { code: 'P0001', message: 'Protocolo ou chave não conferem.' } }) });
  assert.deepEqual(await service.loadAnonymousComplaint(creds), { missing: false, ok: false, message: 'Protocolo ou chave não conferem.' });
  fakeSupabase({ rpc: () => ({ data: null, error: { code: 'PGRST202', message: 'not found' } }) });
  assert.deepEqual(await service.loadAnonymousComplaint(creds), { missing: true });
});

test('ações por protocolo e chave, com os nomes de parâmetro do contrato', async () => {
  const calls = fakeSupabase();
  await service.anonShareComplaint(creds, ' TESTE texto ');
  await service.anonCloseComplaint(creds, 'partial');
  await service.anonRateResponse(creds, 'r1', 'no', ' ');
  await service.anonSetImmediateRisk(creds, true);
  await service.anonSubmitSurvey(creds, { v: 1 });
  const access = { p_protocol: 'EAB-2026-900', p_key: 'ABCDEFGHJKMNPQRSTUVW' };
  assert.deepEqual(calls.rpc, [
    { name: 'anon_share_complaint', params: { ...access, p_shared: 'TESTE texto' } },
    { name: 'anon_close_complaint', params: { ...access, p_feedback: 'partial' } },
    { name: 'anon_rate_response', params: { ...access, p_response: 'r1', p_rating: 'no', p_comment: null } },
    { name: 'anon_set_immediate_risk', params: { ...access, p_risk: true } },
    { name: 'anon_submit_survey', params: { ...access, p: { v: 1 } } },
  ]);
  fakeSupabase({ rpc: () => ({ data: null, error: { code: '22023', message: 'Responda ao menos uma pergunta.' } }) });
  assert.deepEqual(await service.anonSubmitSurvey(creds, { v: 1 }), { ok: false, message: 'Responda ao menos uma pergunta.' });
});

test('Operação: selo só quando ops_complaint_is_anonymous devolve true; erro ou função ausente, nada', async () => {
  fakeSupabase({ rpc: () => ({ data: true, error: null }) });
  assert.equal(await service.opsComplaintIsAnonymous('c1'), true);
  fakeSupabase({ rpc: () => ({ data: null, error: { code: 'PGRST202', message: 'x' } }) });
  assert.equal(await service.opsComplaintIsAnonymous('c1'), false);
  assert.equal(anon.anonymousOpsBadge, 'Anônima, sem contato possível');
  assert.match(readFileSync('src/portals/ops-portal-live.tsx', 'utf8'), /<OpsAnonymousBadge complaintId=\{complaint\.id\} \/>/);
});

test('telas: chave só na memória, avisos antes do envio, IA fora do caso anônimo e rotas atrás da chave', () => {
  const screens = readFileSync('src/portals/anonymous-report.tsx', 'utf8');
  const files = [screens, readFileSync('src/services/anonymous-report.ts', 'utf8'), readFileSync('src/domain/anonymous-report.ts', 'utf8')].join('\n');
  assert.doesNotMatch(files, /localStorage|sessionStorage|indexedDB|document\.cookie|history\.(push|replace)State|location\.(hash|search)\s*=|console\./);
  assert.match(screens, /anonymousLosses\.map/);
  assert.match(screens, /anonymousEmergency/);
  assert.match(screens, /disabled=\{!read\}/, 'continuar só depois de ler o que se perde');
  assert.match(screens, /beforeunload/, 'aviso ao sair antes de guardar a chave');
  assert.match(screens, /disabled=\{!saved\}/);
  const wizard = readFileSync('src/portals/complaint-wizard.tsx', 'utf8');
  assert.match(wizard, /const aiMode = anonymous \? 'off' : liveMode;/, 'caso anônimo nunca é liberado pela IA: textos de revisão pela equipe');
  assert.match(wizard, /if \(anonymous\) return setPhase\('manual'\);/, 'sem busca no cadastro (as buscas exigem conta)');
  const detail = readFileSync('src/portals/worker-portal-live.tsx', 'utf8');
  assert.match(detail, /\{!anon && <MyComplaintContact/, 'contatos de terceiros fora do acompanhamento anônimo');
  assert.ok(detail.includes('note={anon ? anonymousRiskNoContact : undefined}'), 'risco imediato na anônima avisa que a equipe não fala com a pessoa');
  assert.ok(wizard.includes('{anonymous && <><br /><strong>{anonymousRiskNoContact}</strong></>}'));
  const pages = readFileSync('src/domain/site-pages.ts', 'utf8');
  assert.match(pages, /if \(\(anonymousPages as SitePageId\[\]\)\.includes\(id\)\) return anonymousReportEnabled;/);
  assert.match(readFileSync('src/landing-site/pages/inicio.tsx', 'utf8'), /\{anonymousReportEnabled && <p className="anon-links">/);
});
