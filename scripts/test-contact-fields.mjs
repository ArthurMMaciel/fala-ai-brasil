import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import ts from 'typescript';

// Lote 7 (contrato do Back aprovado em 2026-11-29): campos novos do formulário de contato e assunto dos serviços.
const compile = file => ts.transpileModule(readFileSync(file, 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.ES2022 } }).outputText;
const asUrl = code => `data:text/javascript;base64,${Buffer.from(code).toString('base64')}`;
const rulesUrl = asUrl(compile('src/domain/account-rules.ts'));
const fields = await import(asUrl(compile('src/domain/contact-fields.ts').replace(/from ['"]\.\/account-rules['"]/, `from '${rulesUrl}'`)));

const company = { subject: 'report_request', city: 'São Paulo', jobTitle: 'Gerente de RH', employeeRange: '100-499' };
const partner = { city: 'Curitiba', state: 'pr', specialty: 'Psicologia organizacional', serviceMode: 'both', planInterest: 'partner-highlight' };

test('empresa: organização, cidade e cargo obrigatórios; faixa opcional e da lista', () => {
  assert.equal(fields.validateContactExtra('company', 'TESTE Empresa', company), null);
  assert.equal(fields.validateContactExtra('company', 'TESTE Empresa', { ...company, employeeRange: '' }), null);
  assert.match(fields.validateContactExtra('company', '', company), /organização/);
  assert.match(fields.validateContactExtra('company', 'TESTE Empresa', { ...company, city: 'X' }), /cidade/);
  assert.match(fields.validateContactExtra('company', 'TESTE Empresa', { ...company, jobTitle: '' }), /cargo/);
  assert.match(fields.validateContactExtra('company', 'TESTE Empresa', { ...company, employeeRange: '1000' }), /faixa/);
  assert.match(fields.validateContactExtra('company', 'TESTE Empresa', { ...company, specialty: 'Psicologia' }), /inválidos/, 'campo de parceiro em empresa');
});

test('parceiro: área, cidade, UF, modalidade e plano obrigatórios; empresa opcional', () => {
  assert.equal(fields.validateContactExtra('partner', '', partner), null);
  assert.match(fields.validateContactExtra('partner', '', { ...partner, state: 'XX' }), /UF/);
  assert.match(fields.validateContactExtra('partner', '', { ...partner, serviceMode: 'hibrido' }), /modalidade/);
  assert.match(fields.validateContactExtra('partner', '', { ...partner, planInterest: 'partner-national' }), /plano/);
  assert.match(fields.validateContactExtra('partner', '', { ...partner, jobTitle: 'Gerente' }), /inválidos/, 'campo de empresa em parceiro');
  assert.match(fields.validateContactExtra('worker', '', { city: 'São Paulo' }), /inválidos/);
});

test('parâmetros da RPC com os nomes do contrato, só os preenchidos, UF em maiúscula', () => {
  assert.deepEqual(fields.contactExtraParams(company), { p_subject: 'report_request', p_city: 'São Paulo', p_job_title: 'Gerente de RH', p_employee_range: '100-499' });
  assert.deepEqual(fields.contactExtraParams(partner), { p_city: 'Curitiba', p_state: 'PR', p_specialty: 'Psicologia organizacional', p_service_mode: 'both', p_plan_interest: 'partner-highlight' });
  assert.deepEqual(fields.contactExtraParams({ employeeRange: '' }), {});
  assert.deepEqual(Object.keys(fields.contactSubjectLabels), ['contact', 'report_request', 'proposal_request', 'specialists_hub', 'continuous_management']);
  assert.equal(fields.validateContactExtra('company', 'TESTE Empresa', { ...company, subject: 'continuous_management' }), null);
  const page = readFileSync('src/landing-site/pages/empresa.tsx', 'utf8');
  for (const subject of ['report_request', 'proposal_request', 'specialists_hub', 'continuous_management']) assert.match(page, new RegExp(`data-contact-subject="${subject}"`), subject);
  assert.deepEqual(Object.keys(fields.planInterestLabels), ['partner-presence', 'partner-highlight']);
  assert.deepEqual([...fields.employeeRanges], ['1-9', '10-49', '50-99', '100-499', '500+']);
});

test('tela: variantes por página, assunto dos serviços e lista da equipe com os campos novos', () => {
  const parts = readFileSync('src/landing-site/site-parts.tsx', 'utf8');
  for (const name of ['cidade', 'cargo', 'colaboradores', 'area', 'uf', 'modalidade', 'plano']) assert.match(parts, new RegExp(`name="${name}"`), name);
  assert.match(readFileSync('src/landing-site/pages/empresa.tsx', 'utf8'), /variant="empresa"/);
  assert.match(readFileSync('src/landing-site/pages/parceiros.tsx', 'utf8'), /variant="parceiro"/);
  // Ordem da Michele (Gestor, 2026-11-29).
  assert.match(parts, /variant === 'empresa' \? \['organizacao', 'cidade', 'email', 'telefone', 'nome', 'cargo', 'colaboradores'\]/);
  assert.match(parts, /variant === 'parceiro' \? \['nome', 'email', 'telefone', 'organizacao', 'area', 'cidade', 'uf', 'modalidade', 'plano'\]/);
  assert.match(readFileSync('src/services/contact-solicitations.ts', 'utf8'), /\.\.\.\(input\.extra \? contactExtraParams\(input\.extra\) : \{\}\)/);
  assert.match(readFileSync('src/portals/contact-solicitations-admin.tsx', 'utf8'), /contactDetails\(item\)/);
});
