import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import ts from 'typescript';

// ADR-0029 (lote 9): triagem por IA. Contrato da sessão ia-automacao (2026-11-29).
const code = ts.transpileModule(readFileSync('src/domain/ai-triage.ts', 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.ES2022 } }).outputText;
const ai = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);

test('risco imediato: pergunta da etapa 3, "Não tenho certeza" gravado como sim, sem resposta = nada', () => {
  assert.equal(ai.immediateRiskQuestion, 'Existe risco imediato à sua segurança ou à de alguém?');
  assert.deepEqual([...ai.immediateRiskOptions], ['Sim', 'Não', 'Não tenho certeza']);
  assert.equal(ai.immediateRiskFromAnswer('Sim'), true);
  assert.equal(ai.immediateRiskFromAnswer('Não tenho certeza'), true);
  assert.equal(ai.immediateRiskFromAnswer('Não'), false);
  assert.equal(ai.immediateRiskFromAnswer(undefined), null);
  const wizard = readFileSync('src/portals/complaint-wizard.tsx', 'utf8');
  assert.match(wizard, /\[immediateRiskQuestion, \[\.\.\.immediateRiskOptions\]\]\]/, 'substitui a pergunta antiga da etapa 3');
  assert.doesNotMatch(wizard, /Você sente que há risco imediato/);
  assert.match(wizard, /immediateRiskFromAnswer\(answers\[riskAnswerKey\]\) === true && <div className="notice warn small" role="alert">/, 'canais só com sim ou dúvida');
  assert.match(wizard, /\{womenHotline\}<br \/><strong>\{immediateRiskTeamNotice\}<\/strong>/);
  assert.match(wizard, /const first = await setComplaintImmediateRisk\(result\.value, risk\);\s*if \(!first\.ok && !first\.missing\) await setComplaintImmediateRisk\(result\.value, risk\);/, 'tenta mais uma vez e não refaz o envio');
});

// Textos que acompanham a chave (Gestor, 2026-11-29): off e assist com os de hoje; on com os novos. Falha = off.
test('textos por modo: off e assist mantêm os de hoje, on mostra os novos; leitura com falha vale off', () => {
  assert.equal(ai.flowText('off'), 'A equipe confere e libera para a empresa.');
  assert.equal(ai.flowText('assist'), 'A equipe confere e libera para a empresa.');
  assert.equal(ai.flowText('on'), 'Uma análise automática confere o texto e libera para a empresa. Casos de risco ficam com a equipe.');
  assert.equal(ai.riskNoticeLast('assist'), 'Nenhum contato com a empresa é feito de forma automática.');
  assert.equal(ai.riskNoticeLast('on'), 'Se você indicar risco imediato, sua manifestação não vai automaticamente à empresa: nossa equipe analisa antes.');
  assert.equal(ai.automaticTextsInReview, true);
  const service = readFileSync('src/services/ai-triage.ts', 'utf8');
  assert.match(service, /rpc\('ai_automation_mode'\)/);
  assert.match(service, /catch \{ return 'off'; \}/);
  assert.match(readFileSync('src/portals/use-ai-mode.ts', 'utf8'), /useState<AiAutomation>\('off'\)/, 'começa com os textos de hoje');
  const wizard = readFileSync('src/portals/complaint-wizard.tsx', 'utf8');
  assert.match(wizard, /\{riskNoticeLast\(aiMode\)\} \{womenHotline\}/);
  assert.doesNotMatch(wizard, /Nenhum contato com a empresa é feito de forma automática/, 'a frase vem do domínio');
  for (const file of ['src/portals/complaint-wizard.tsx', 'src/portals/worker-portal-live.tsx', 'src/landing-site/pages/inicio.tsx']) assert.doesNotMatch(readFileSync(file, 'utf8'), /A equipe confere e libera para a empresa\./, file);
  // Revisão Page RH 02 (2026-12-11): o selo "A equipe confere antes de liberar" saiu do topo da página do trabalhador.
  assert.doesNotMatch(readFileSync('src/landing-site/pages/inicio.tsx', 'utf8'), /A equipe confere antes de liberar/);
});

test('chave da IA: estados, motivo de 10 a 500 e confiança de 0 a 1', () => {
  assert.deepEqual(Object.keys(ai.automationLabels), ['off', 'assist', 'on']);
  assert.match(ai.validateAutomationChange('on', 'curto', ''), /motivo/);
  assert.equal(ai.validateAutomationChange('assist', 'Teste assistido por uma semana.', ''), null);
  assert.equal(ai.validateAutomationChange('on', 'Liberado pelo responsável.', '0,7'), null);
  assert.match(ai.validateAutomationChange('on', 'Liberado pelo responsável.', '1,5'), /confiança/);
  assert.match(ai.validateAutomationChange('talvez', 'Liberado pelo responsável.', ''), /estado/);
});

test('rótulos da fila: desfechos, sinais locais e destaque do risco imediato', () => {
  assert.equal(ai.outcomeLabels.released, 'Liberada pela IA');
  assert.equal(ai.outcomeLabels.kept_high_risk, 'Retida: possível risco alto');
  assert.equal(ai.outcomeLabels.error, 'Falha da IA');
  assert.equal(Object.keys(ai.outcomeLabels).length, 9);
  assert.deepEqual(ai.localFlagLabels(['risk_immediate', 'no_risk_answer', 'pii_email', 'pii_phone', 'risk_violence']), ['Risco imediato informado', 'Sem resposta sobre risco imediato', 'Dado pessoal no texto', 'Sinal de risco no texto']);
  assert.equal(ai.localFlagLabel('anonymous_case'), 'Manifestação anônima: só a equipe');
  assert.equal(ai.immediateRiskQueueLabel, 'Risco imediato informado pelo trabalhador');
  assert.equal(ai.rpFactorsTitle, 'Indícios a verificar (fatores de risco psicossociais, com referência ao Guia MTE 2025)');
  assert.equal(ai.aiSummaryLabel, 'Descrição gerada automaticamente');
});

test('lote 11: rótulos das categorias de risco e fator do Guia MTE ao lado do código RP', () => {
  assert.deepEqual(Object.keys(ai.riskCategoryLabels), ['ameaca', 'risco_de_vida', 'violencia', 'assedio_sexual', 'autolesao', 'evento_traumatico']);
  assert.equal(ai.riskCategoryLabel('evento_traumatico'), 'Evento traumático (acidente grave, morte, assalto)');
  assert.equal(ai.riskCategoryLabel('assedio_sexual'), 'Assédio sexual');
  assert.equal(ai.riskCategoryLabel('categoria_nova'), 'categoria_nova');
  assert.equal(ai.riskCategoryLabel('toString'), 'toString');
  const service = readFileSync('src/services/ai-triage.ts', 'utf8');
  assert.ok(service.includes('mteFactors: list(row.mte_factors)'));
  const ui = readFileSync('src/portals/ai-triage-ui.tsx', 'utf8');
  assert.ok(ui.includes(`factor.mteFactors.length > 0 && <p className="muted small">{mteFactorsLabel}: {factor.mteFactors.join('; ')}</p>`));
  assert.ok(ui.includes('row.riskCategories.map(riskCategoryLabel)'));
  assert.doesNotMatch(ui + service, /RP\d{2}/, 'nenhum código RP fixo no front');
});

test('telas: trabalhador, empresa, Operação e leituras tolerantes ao banco sem o lote 9', () => {
  const ui = readFileSync('src/portals/ai-triage-ui.tsx', 'utf8');
  assert.doesNotMatch(ui.slice(ui.indexOf('export function RpFactorsSection'), ui.indexOf('export function OpsAiSettings')), /confidence|priority|high_risk|risco alto/i, 'empresa sem risco, prioridade ou confiança');
  assert.match(readFileSync('src/portals/worker-portal-live.tsx', 'utf8'), /<ImmediateRiskWorker complaintId=\{complaint\.id\}/);
  assert.match(readFileSync('src/portals/response-review.tsx', 'utf8'), /response\.summarySource === 'ai' \? aiSummaryLabel/);
  assert.match(readFileSync('src/portals/portal-live.tsx', 'utf8'), /<RpFactorsSection complaintId=\{item\.id\} \/>/);
  const ops = readFileSync('src/portals/ops-portal-live.tsx', 'utf8');
  assert.match(ops, /<OpsAiQueue onOpenComplaint=/);
  assert.match(ops, /<OpsAiSettings \/>/);
  assert.match(ops, /<OpsAiTriage complaintId=\{complaint\.id\} \/>/);
  const data = readFileSync('src/services/data.ts', 'utf8');
  assert.match(data, /select\(`\$\{base\}, immediate_risk`\)/);
  assert.match(data, /withRisk\.error && missingColumn\(withRisk\.error\)/);
  assert.match(data, /responses\.error && missingColumn\(responses\.error\)/);
  assert.match(readFileSync('src/services/ai-triage.ts', 'utf8'), /PGRST202/);
  // model_returned é o nome do modelo devolvido pela OpenAI (texto), não um booleano (aviso da IA, 2026-11-29).
  assert.match(readFileSync('src/services/ai-triage.ts', 'utf8'), /modelReturned: str\(row\.model_returned\)/);
  assert.doesNotMatch(readFileSync('src/portals/ai-triage-ui.tsx', 'utf8'), /modelReturned === false/);
});
