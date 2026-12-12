import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';

// Auditoria de textos pedida pelo parecer jurídico (2026-11-09): sem promessa de anonimato absoluto nem de
// atendimento a risco imediato. Se alguma frase voltar ao src/, o teste falha.
const forbidden = ['recebem atenção humana', 'sem revelar quem você é', 'sem saber quem você é', 'Identidade protegida', 'anonimizada'];

function sourceFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap(entry => {
    const path = `${dir}/${entry.name}`;
    return entry.isDirectory() ? sourceFiles(path) : /\.(ts|tsx|js|jsx|html|css)$/.test(entry.name) ? [path] : [];
  });
}

test('nenhuma frase proibida pelo parecer volta ao src/', () => {
  const found = [];
  for (const file of [...sourceFiles('src'), 'index.html']) {
    readFileSync(file, 'utf8').split(/\r?\n/).forEach((line, index) => {
      for (const phrase of forbidden) if (line.toLowerCase().includes(phrase.toLowerCase())) found.push(`${file}:${index + 1} "${phrase}"`);
    });
  }
  assert.deepEqual(found, []);
});

// Nome do produto (decisão do responsável em 2026-11-27): "RH Escuta.Aí" em todo lugar, vindo de src/domain/brand.ts.
test('nome antigo do produto não volta às telas', () => {
  const allowed = [];
  const found = [];
  for (const file of [...sourceFiles('src'), 'index.html']) {
    if (allowed.includes(file)) continue;
    readFileSync(file, 'utf8').split(/\r?\n/).forEach((line, index) => {
      if (/escuta a[íi] brasil|escuta\.a[íi]/i.test(line.replaceAll('RH Escuta.Aí', ''))) found.push(`${file}:${index + 1}`);
    });
  }
  assert.deepEqual(found, []);
});

// Revisão da Michele (2026-11-29): parceiros voltam a ter preço (Presença no Hub R$ 65,00 e Destaque no Hub R$ 99,00,
// com 90 dias grátis). Desde o lote 7 do Back os botões levam ao cadastro com o plano (partner-presence e partner-highlight).
// Revisão Page RH 02 (2026-12-11): R$ 109,00 e R$ 149,00, com 60 dias grátis. Cadastro e banco alinhados na TASK-0047.
test('parceiros: Presença no Hub e Destaque no Hub com preço e 60 dias grátis, sem mensal/anual', () => {
  const page = readFileSync('src/landing-site/pages/parceiros.tsx', 'utf8');
  assert.match(page, /<h3>Presença no Hub<\/h3><p className="para">Para integrar o Hub e apresentar sua atuação profissional\.<\/p><div className="val">R\$ 109,00<\/div>/);
  assert.match(page, /<h3>Destaque no Hub<\/h3><p className="para">Para ampliar sua visibilidade e fortalecer sua presença no Hub\.<\/p><div className="val">R\$ 149,00<\/div>/);
  assert.match(page, /Experimente os benefícios de integrar nossa rede de especialistas com 60 dias de participação gratuita\./);
  assert.doesNotMatch(page, /<Price|BillButton|-5%|SponsorStrip|cadastrar-plano-partner-(professional|national)/);
  assert.match(page, /href="\/#cadastrar-plano-partner-presence"/);
  assert.match(page, /href="\/#cadastrar-plano-partner-highlight"/);
});

// Revisão da Michele (2026-11-29): serviços da empresa; o "Solicitar relatório" leva ao contato (sem pagamento).
// Revisão Page RH 02 (2026-12-11): os três serviços ficam sem a linha "Investimento sob consulta".
test('empresa: Relatório de análise psicossocial R$ 299,00 e três serviços sem preço', () => {
  const page = readFileSync('src/landing-site/pages/empresa.tsx', 'utf8');
  assert.doesNotMatch(page, /<Price|BillButton|grátis|desconto|-5%|\/mês|cadastrar-plano|SponsorStrip/);
  assert.match(page, /<h3>Relatório de análise psicossocial<\/h3><div className="val">R\$ 299,00<\/div><div className="per">por manifestação recebida<\/div>/);
  assert.match(page, /href="#contato" data-contact-subject="report_request" style=\{\{ marginTop: "auto" \}\}>Solicitar relatório<\/a>/);
  for (const name of ['Implantação do \\{brandName\\}', 'Hub de serviços especializados', 'Gestão continuada de riscos psicossociais']) assert.match(page, new RegExp(`<h3>${name}</h3><p className="para">`));
  assert.doesNotMatch(page, /Investimento sob consulta/);
  assert.match(page, /<h3>Destaque-se<\/h3>/);
  assert.match(readFileSync('src/portals/portal-live.tsx', 'utf8'), /<p className="muted small company-free-account">Conta gratuita\. Relatório inicial por manifestação: R\$ 299, sob pedido à equipe\.<\/p>\s*<button className="btn" onClick=\{\(\) => onView\('profile'\)\}>/);
});

// Revisão da Michele (2026-11-29): "para" no lugar de "pra", sem vídeo e sem patrocinadores; rodapé com a NR-1.
test('site: sem "pra", sem link do vídeo nem patrocinadores, rodapé novo, anônima atrás de chave', () => {
  const files = ['inicio', 'empresa', 'parceiros', 'intelligence', 'patrocinio', '404'].map(name => readFileSync(`src/landing-site/pages/${name}.tsx`, 'utf8'));
  const parts = readFileSync('src/landing-site/site-parts.tsx', 'utf8');
  for (const text of [...files, parts, readFileSync('src/domain/site-pages.ts', 'utf8'), readFileSync('index.html', 'utf8')]) assert.doesNotMatch(text, /(?<![\p{L}-])[Pp]ra(?![\p{L}-])/u);
  assert.doesNotMatch(files[0], /video-link|\.mp4|SponsorStrip|Como tá/);
  assert.match(parts, /A NR-1 estabelece a obrigatoriedade da identificação, avaliação e gestão dos fatores de riscos psicossociais/);
  assert.match(parts, /<span>Solução em fase de validação de mercado<\/span>/);
  assert.match(parts, /<h4>Para quem<\/h4>/);
  const modes = readFileSync('src/domain/report-modes.ts', 'utf8');
  assert.match(modes, /export const anonymousReportEnabled = false;/);
  assert.match(files[0], /visibleReportModes\(\)/);
});

// ADR-0027 (2026-11-27): o relato vai direto, a equipe só libera e os textos públicos não prometem o que saiu.
test('ADR-0027: envio direto, só "Liberar" na Operação e textos públicos sem versão separada', () => {
  const wizard = readFileSync('src/portals/complaint-wizard.tsx', 'utf8');
  assert.match(wizard, /export const directSendWarning = 'A empresa vai ler exatamente este texto, sem o seu nome\. Antes de enviar, tire nomes, datas, setores e qualquer detalhe que identifique você ou outras pessoas\.';/);
  assert.match(wizard, /<h2>Revise seu relato<\/h2>/);
  assert.match(wizard, />Alterar relato<\/button>/);
  assert.match(wizard, /\{busy \? 'Enviando…' : 'Enviar manifestação'\}/);
  assert.match(wizard, /original: draft\.original, shared: draft\.original,/);
  assert.match(wizard, /<div className="notice warn direct-send-warning" role="note">\{directSendWarning\}<\/div>\s*\{errorLine\}<div className="nav-actions">\{back\}<button className="btn primary"/, 'aviso D4 logo acima do botão');
  assert.doesNotMatch(wizard, /Guardar sem compartilhar|Versão que será enviada|Sugerir versão revisada|Quero ajustar meu relato|Solicitar revisão/);
  const ops = readFileSync('src/portals/ops-portal-live.tsx', 'utf8');
  assert.equal((ops.match(/onClick=\{release\}/g) ?? []).length, 1);
  assert.doesNotMatch(ops, /decide\('adjustment_requested'\)|decide\('held'\)|pedir ajuste|reter para/i);
  const worker = readFileSync('src/portals/worker-portal-live.tsx', 'utf8');
  assert.match(worker, /adjustment_requested: 'Ajuste solicitado'/, 'casos antigos continuam com o rótulo');
  const publicText = ['src/landing-site/pages/inicio.tsx', 'src/landing-site/pages/empresa.tsx', 'src/portals/portal-live.tsx', 'src/portals/worker-portal-live.tsx', 'src/domain/site-pages.ts'].map(file => readFileSync(file, 'utf8')).join('\n');
  assert.doesNotMatch(publicText, /Fica protegido|<li>O relato original<\/li>|escolhe o que compartilhar|Escolha o que pode ser compartilhado|decida o que pode ser compartilhado|liberad[ao]s? pelos? trabalhador|versão compartilhável revisada|nunca vê seu relato original|revisa a versão que a empresa vai ler/i);
  assert.doesNotMatch(readFileSync('src/landing-site/pages/inicio.tsx', 'utf8'), /ContactForm/);
});

test('assistente de manifestação mostra os canais de emergência e diz que não é canal de emergência', () => {
  const wizard = readFileSync('src/portals/complaint-wizard.tsx', 'utf8');
  assert.ok(wizard.includes('Em caso de risco imediato, procure ajuda: CVV 188, SAMU 192 ou Polícia Militar 190. A {brandName} não é um canal de emergência.'), 'frase fixa (B4)');
  assert.ok(wizard.includes('procure agora ajuda: CVV 188 (apoio emocional, 24 horas), SAMU 192 ou Polícia Militar 190. A {brandName} não é canal de emergência e não acompanha casos em tempo real.'), 'aviso da pergunta de risco (B1)');
  assert.match(readFileSync('src/domain/brand.ts', 'utf8'), /export const brandName = 'RH Escuta\.Aí';/);
  const fixed = wizard.match(/Etapa \{step \+ 1\} de \{total\}[\s\S]{0,200}?Em caso de risco imediato/);
  assert.ok(fixed, 'a frase fixa fica no cabeçalho, visível em todas as etapas');
});

// Design P3.10 (2026-11-24): glossário. "Manifestação" é o caso; "relato" é o texto do trabalhador. Sem sobretítulo repetido.
test('glossário: manifestação para o caso, relato para o texto; sobretítulos que só repetem a área saem', () => {
  const main = readFileSync('src/app/main.js', 'utf8');
  for (const old of ['acompanhar seus relatos', 'Acompanhe seus relatos', 'Seus últimos relatos']) assert.ok(!main.includes(old), old);
  assert.match(readFileSync('src/portals/ops-portal-live.tsx', 'utf8'), /label: 'Manifestações para revisar'/);
  assert.match(readFileSync('src/portals/worker-portal-live.tsx', 'utf8'), /Quantas manifestações você registrou no período\./);
  const notices = readFileSync('src/portals/company-notices.tsx', 'utf8');
  assert.match(notices, /<th>Manifestações<\/th><\/tr>/);
  for (const file of ['company-notices', 'response-review', 'representatives', 'profile-live', 'worker-portal-live', 'portal-live', 'ops-portal-live']) {
    assert.doesNotMatch(readFileSync(`src/portals/${file}.tsx`, 'utf8'), /<span className="editorial-eyebrow">(Operação|Hub de parceiros|Área do trabalhador|Área da empresa)<\/span>/, file);
  }
  // Textos em revisão jurídica (aviso à empresa e consentimento) não mudam.
  const legal = readFileSync('src/domain/company-notice.ts', 'utf8');
  assert.match(legal, /existe um relato sobre a sua empresa/);
  assert.match(readFileSync('src/domain/site-pages.ts', 'utf8'), /description: 'Receba manifestações de quem trabalha, organize a atuação e dê retorno\.'/);
});

// Correção jurídica de 2026-12-14 (aprovada pelo responsável, repassada pelo Gestor): "empresa pública" é empresa do
// Estado (Lei 13.303/2016), e a sigilosa não tem a opção de se identificar à empresa nem proteção sem exceções.
test('sem "empresa pública" e sem "a menos que você deseje se identificar"; textos corrigidos no lugar', () => {
  for (const file of sourceFiles('src')) {
    const text = readFileSync(file, 'utf8');
    assert.doesNotMatch(text, /empresa pública/i, file);
    assert.doesNotMatch(text, /a menos que você deseje se identificar/i, file);
  }
  assert.match(readFileSync('src/landing-site/pages/inicio.tsx', 'utf8'), /O \{brandName\} é um serviço independente de escuta ao trabalhador\. Este serviço não substitui serviços de saúde, orientação jurídica ou atendimento de urgência\./);
  assert.match(readFileSync('src/domain/report-modes.ts', 'utf8'), /mas sua identidade é protegida e não é compartilhada com a empresa denunciada, ressalvadas as hipóteses legais aplicáveis\.\`/);
});
