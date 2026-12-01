import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import ts from 'typescript';

// Piloto de 2026-11-30 (decisões do responsável, repassadas pelo Gestor): declaração de boa-fé obrigatória na
// revisão, pelo menos 1 contato da empresa e contatos sem repetição. Dados inventados.
const compile = file => ts.transpileModule(readFileSync(file, 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.ES2022 } }).outputText;
const asUrl = code => `data:text/javascript;base64,${Buffer.from(code).toString('base64')}`;
const rulesUrl = asUrl(compile('src/domain/account-rules.ts'));
const brandUrl = asUrl(compile('src/domain/brand.ts'));
const notice = await import(asUrl(compile('src/domain/company-notice.ts').replace(/from ['"]\.\/account-rules['"]/, `from '${rulesUrl}'`).replace(/from ['"]\.\/brand['"]/, `from '${brandUrl}'`)));
const goodFaith = await import(asUrl(compile('src/domain/good-faith.ts')));
const wizard = readFileSync('src/portals/complaint-wizard.tsx', 'utf8');

const first = (over = {}) => ({ email: 'rh@empresa-teste.com.br', phone: '', involvement: 'no', consent: true, ...over });
const extra = (over = {}) => ({ email: '', phone: '', involvement: 'no', ...over });

test('boa-fé: texto exato, em revisão jurídica, e envio bloqueado até marcar', () => {
  assert.equal(goodFaith.goodFaithDeclaration, 'Declaro que as informações prestadas nesta manifestação são fornecidas de boa-fé e assumo a responsabilidade pelo conteúdo relatado.');
  assert.equal(goodFaith.goodFaithInReview, true);
  assert.ok(wizard.includes('<input type="checkbox" checked={goodFaith} onChange={event => { setGoodFaith(event.target.checked); setError(\'\'); }} /> <span>{goodFaithDeclaration}</span>'));
  assert.match(wizard, /disabled=\{busy \|\| Boolean\(editing\) \|\| !goodFaith\} onClick=\{submit\}/, 'botão bloqueado sem a declaração');
  assert.match(wizard, /if \(!goodFaith\) return setError\(goodFaithMissing\);/, 'envio recusa sem a declaração, mesmo se o botão for acionado');
  assert.match(wizard, /\{goodFaithInReview && <p className="legal-review-banner">Texto em revisão jurídica\.<\/p>\}/);
  // Um assistente só para a sigilosa e a anônima: a declaração vale para as duas, antes do envio de cada uma.
  assert.ok(wizard.indexOf('if (!goodFaith) return setError(goodFaithMissing);') < wizard.indexOf('if (anonymous) return submitAnonymous();'));
  // Ainda não vai ao banco.
  assert.doesNotMatch(wizard, /good_faith|goodFaith:/);
});

test('contato obrigatório: sem e-mail nem telefone não avança, com mensagem clara', () => {
  assert.equal(notice.validateNoticeContacts(first({ email: '' }), [], true), 'Indique pelo menos um contato da empresa, com e-mail ou telefone.');
  assert.equal(notice.validateNoticeContacts(first({ email: '' }), [extra()], false), notice.noticeContactRequired);
  assert.equal(notice.validateNoticeContacts(first(), [], true), null);
  assert.equal(notice.validateNoticeContacts(first({ email: '', phone: '(11) 91234-5678' }), [], true), null, 'telefone sozinho basta');
  // Um contato que "pode estar envolvido" conta como o contato obrigatório (fica registrado; a equipe não o usa).
  assert.equal(notice.validateNoticeContacts(first({ involvement: 'yes' }), [], false), null);
  assert.equal(notice.validateNoticeContacts(first({ involvement: 'unknown' }), [], true), null);
  // Pergunta de envolvimento e consentimento continuam valendo.
  assert.match(notice.validateNoticeContacts(first({ involvement: '' }), [], true), /envolvida/);
  assert.match(notice.validateNoticeContacts(first({ consent: false }), [], true), /confirme/);
  // Textos de tela sem "opcional".
  for (const label of [notice.noticeTexts.field, notice.registeredContactTexts.email, notice.registeredContactTexts.phone, notice.registeredContactTexts.intro]) assert.doesNotMatch(label, /opcional/i, label);
  assert.match(notice.registeredContactTexts.intro, /pelo menos um contato/);
  assert.doesNotMatch(wizard, /Se quiser, indique também um contato|Sem contato, a equipe/);
});

test('contatos repetidos: e-mail sem caixa e espaços, telefone pelos dígitos, apontando qual repete', () => {
  assert.equal(notice.validateNoticeContacts(first(), [extra({ email: ' RH@Empresa-Teste.com.br ' })], true), 'Contato 2: o e-mail é o mesmo do contato 1.');
  assert.equal(notice.validateNoticeContacts(first({ phone: '(11) 91234-5678' }), [extra({ email: 'ouvidoria@empresa-teste.com.br' }), extra({ phone: '11912345678' })], true), 'Contato 3: o telefone é o mesmo do contato 1.');
  assert.equal(notice.validateNoticeContacts(first(), [extra({ email: 'ouvidoria@empresa-teste.com.br' }), extra({ email: 'OUVIDORIA@empresa-teste.com.br' })], false), 'Contato 3: o e-mail é o mesmo do contato 2.');
  assert.equal(notice.validateNoticeContacts(first(), [extra({ email: 'ouvidoria@empresa-teste.com.br' }), extra({ phone: '(11) 3333-4444' })], true), null);
  // Contato vazio no meio não conta nem desloca a numeração.
  assert.equal(notice.validateNoticeContacts(first(), [extra(), extra({ email: 'rh@empresa-teste.com.br' })], true), 'Contato 3: o e-mail é o mesmo do contato 1.');
  // Formato inválido aparece antes da repetição.
  assert.match(notice.validateNoticeContacts(first(), [extra({ email: 'rh@' })], true), /^Contato 2: Informe um e-mail/);
  assert.equal(notice.duplicateNoticeContact([{ email: 'a@b.com.br', phone: '' }, { email: '', phone: '' }]), null);
});
