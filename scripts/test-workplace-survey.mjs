import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import ts from 'typescript';

// ADR-0028 (lote 8): pesquisa "Escuta sobre o Ambiente de Trabalho", ligada só à empresa.
const code = ts.transpileModule(readFileSync('src/domain/workplace-survey.ts', 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.ES2022 } }).outputText;
const s = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);

test('questionário: 14 itens, escala Nunca a Sempre, N/A só nos itens 13 e 14, Q2 decidida pelo responsável', () => {
  assert.equal(s.surveyTitle, 'Escuta sobre o Ambiente de Trabalho');
  assert.equal(s.surveyItems.length, 14);
  assert.deepEqual([...s.scaleLabels], ['Nunca', 'Raramente', 'Às vezes', 'Frequentemente', 'Sempre']);
  assert.deepEqual(s.surveyItems.filter(item => item.allowsNotApplicable).map(item => item.key), ['q13', 'q14']);
  assert.equal(s.surveyItems[1].text, 'Recebi apoio da liderança quando tive dificuldades no trabalho.');
  assert.equal(s.surveyConfidentialityInReview, true, 'frase de confidencialidade a validar com o jurídico');
});

test('payload do contrato: sem resposta vira undisclosed e null; Q16 só para ex-trabalhador; sem id de pessoa', () => {
  const answers = { ...s.emptySurvey(), situation: 'active', items: { q01: 4, q13: 0 }, recommend: 'maybe', exit: 'partially', comment: '  Mais pausas.  ' };
  const p = s.surveyPayload(answers);
  assert.equal(p.form_version, 'v1-2026-11');
  assert.equal(p.situation, 'active');
  assert.equal(p.q01, 4); assert.equal(p.q02, null); assert.equal(p.q13, 0);
  assert.equal(p.q15, 'maybe');
  assert.equal(p.q16, null, 'Q16 não vai para trabalhador ativo');
  assert.equal(p.comment, 'Mais pausas.');
  assert.equal(s.surveyPayload({ ...answers, situation: 'former' }).q16, 'partially');
  assert.equal(s.surveyPayload(s.emptySurvey()).situation, 'undisclosed');
  assert.deepEqual(Object.keys(p).filter(key => /user|worker|complaint|created|date/i.test(key)), []);
});

test('validação: tudo opcional, mas resposta vazia e valor fora da escala são recusados', () => {
  assert.match(s.validateSurvey(s.emptySurvey()), /pelo menos uma pergunta/);
  assert.equal(s.validateSurvey({ ...s.emptySurvey(), items: { q05: 3 } }), null);
  assert.match(s.validateSurvey({ ...s.emptySurvey(), items: { q05: 0 } }), /fora da escala/, 'N/A só nos itens 13 e 14');
  assert.equal(s.validateSurvey({ ...s.emptySurvey(), items: { q14: 0 } }), null);
  assert.match(s.validateSurvey({ ...s.emptySurvey(), comment: 'a'.repeat(1001) }), /1000/);
  assert.equal(s.validateSurvey({ ...s.emptySurvey(), comment: 'Só um comentário.' }), null);
});

test('resultados da empresa: agrupa por trimestre e situação; abaixo de 5 respostas, sem números', () => {
  const rows = [
    { quarter: '2026-T3', situation: 'active', metric: 'workload', value: 3.2, respondents: 7, noAnswerRate: 0.05 },
    { quarter: '2026-T3', situation: 'active', metric: 'leadership', value: 4.1, respondents: 7, noAnswerRate: 0 },
    { quarter: '2026-T3', situation: 'active', metric: 'recommend_yes', value: 57.1, respondents: 7, noAnswerRate: null },
    { quarter: '2026-T3', situation: 'former', metric: 'insufficient', value: null, respondents: null, noAnswerRate: null },
  ];
  const groups = s.groupSurveySummary(rows);
  assert.equal(groups.length, 2);
  const active = groups.find(group => group.situation === 'active');
  assert.deepEqual(active.dimensions.map(d => d.metric), ['leadership', 'workload'], 'ordem das dimensões');
  assert.equal(active.recommend.yes, 57.1);
  assert.equal(active.respondents, 7);
  const former = groups.find(group => group.situation === 'former');
  assert.equal(former.insufficient, true);
  assert.deepEqual(former.dimensions, []);
  assert.equal(s.insufficientText, 'Resultados disponíveis ao fechar o trimestre, com no mínimo 5 respostas.');
  assert.equal(s.quarterLabel('2026-T3'), '3º trimestre de 2026');
});

test('telas: tela final do assistente, detalhe do trabalhador, empresa e Operação; serviço tolera função ausente', () => {
  const wizard = readFileSync('src/portals/complaint-wizard.tsx', 'utf8');
  assert.match(wizard, /if \(createdId\) return/);
  assert.match(wizard, /<SurveyOffer complaintId=\{createdId\}/);
  assert.match(readFileSync('src/portals/worker-portal-live.tsx', 'utf8'), /<SurveyOffer complaintId=\{complaint\.id\}/);
  assert.match(readFileSync('src/portals/portal-live.tsx', 'utf8'), /view === 'survey' \? <CompanySurveyResults companyId=\{companyId\} \/>/);
  assert.match(readFileSync('src/portals/ops-portal-live.tsx', 'utf8'), /<OpsSurveyComments \/>/);
  const service = readFileSync('src/services/survey.ts', 'utf8');
  assert.match(service, /PGRST202/);
  assert.match(service, /rpc\('submit_workplace_survey', \{ p_complaint: complaintId, p: surveyPayload\(answers\) \}\)/);
  assert.match(readFileSync('src/portals/workplace-survey.tsx', 'utf8'), /surveyButtonLabel/);
  assert.equal(s.surveyButtonLabel, 'Pesquisa sobre ambiente de trabalho (opcional)');
});
