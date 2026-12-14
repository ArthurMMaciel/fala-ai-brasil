// Gera, para cada migration, um arquivo para o responsável colar no SQL Editor de produção (sem db push).
// Uso: node supabase/sql-editor/build.mjs   (regrava supabase/sql-editor/0N_aplicar_<versão>.sql e lote2/0N_aplicar_<versão>.sql)
//
// Cada arquivo gerado:
//   - roda entre begin e commit: ou entra tudo, ou nada;
//   - começa com uma trava que recusa rodar se a versão já estiver registrada ou se a anterior não estiver;
//   - traz a migration como está no repositório (CRLF trocado por LF);
//   - termina gravando a versão em supabase_migrations.schema_migrations (version, name, statements), como o CLI faz,
//     para que um db push futuro não tente reaplicar. `statements` usa o mesmo divisor dos testes tx; o CLI compara só
//     a versão ao decidir o que aplicar.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { basename, dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { splitSql } from '../tests/tx/build.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const supabaseDir = join(here, '..');

const ADMIN_GUARD = `
  if not exists (select 1 from private.platform_admins) then
    raise exception 'Ninguém na equipe (private.platform_admins). Rode o passo 00 antes: sem equipe, as respostas ficariam presas em revisão. Nada foi feito.';
  end if;`;
const VERIFIED_GUARD = `
  if not exists (select 1 from public.company_users where verification_status = 'verified') then
    raise exception 'Nenhum representante verificado. Verifique antes as empresas reais na fila da Operação: depois deste passo, só vínculo verificado vê manifestações. Nada foi feito.';
  end if;`;

// Lote 1: aplicado pelo responsável em 2026-11-18. Lote 2: troca do gate e empresa pré-cadastrada (ADR-0012, ADR-0023);
// os arquivos do lote 2 podem estar em supabase/pending até serem aplicados.
const BATCHES = [
  { out: '.', applied: true, plan: [
    { file: '20261109180000_resposta_revisada_ativa.sql', after: '20261109170000', guard: ADMIN_GUARD,
      warn: 'a partir deste passo, toda resposta de empresa espera a revisão do operador antes de chegar ao trabalhador.' },
    { file: '20261117120000_representante_verificado_estrutura.sql', after: '20261109180000' },
    { file: '20261117140000_aceite_termos_privacidade.sql', after: '20261117120000' },
    { file: '20261117150000_pausa_do_piloto.sql', after: '20261117140000' },
  ] },
  { out: 'lote2', applied: true, plan: [
    { file: '20261117130000_representante_verificado_gate.sql', after: '20261117150000', guard: VERIFIED_GUARD,
      warn: 'a partir deste passo, só representante verificado vê manifestações e responde; confira antes a fila da Operação.' },
    { file: '20261118120000_empresa_pre_cadastrada_estrutura.sql', after: '20261117130000' },
    { file: '20261118130000_empresa_pre_cadastrada_funcoes.sql', after: '20261118120000' },
    { file: '20261118140000_reivindicacao_cnpj.sql', after: '20261118130000' },
    { file: '20261118150000_empresa_contratados.sql', after: '20261118140000' },
  ] },
  // Lote 3: título do relato original fora da lista da empresa (aprovado em 2026-11-23).
  { out: 'lote3', applied: true, plan: [
    { file: '20261123120000_titulo_sem_conteudo_para_empresa.sql', after: '20261118150000' },
  ] },
  // Lote 4: fila de avisos às contas da plataforma (ADR-0020). O agendamento (pg_cron) é script à parte, não migration.
  { out: 'lote4', applied: true, plan: [
    { file: '20261123130000_fila_de_avisos_da_plataforma.sql', after: '20261123120000' },
  ] },
  // Lote 5: até 3 contatos por manifestação; motivo do aviso e aviso automático à empresa não cadastrada
  // (ADR-0023 e ADR-0020, revisões de 2026-11-26).
  // Aplicado pelo responsável em 2026-11-27 (conferências 01 e 02 todas true; hash das instruções conferido pelo Back).
  { out: 'lote5', applied: true, plan: [
    { file: '20261126120000_ate_3_contatos.sql', after: '20261123130000' },
    { file: '20261126130000_avisos_por_evento_e_aviso_automatico.sql', after: '20261126120000',
      warn: 'depois deste passo, publique a versão nova da send-notifications; a aprovação de aviso à empresa não cadastrada passa a gerar envio automático.' },
  ] },
  // Lote 6: conta de empresa gratuita e sem plano (create_profile sem assinatura no ramo 'company'; 2026-11-27).
  // Aplicado pelo responsável em 2026-11-28 (hash das instruções conferido pelo Back).
  { out: 'lote6', applied: true, plan: [
    { file: '20261127140000_empresa_sem_plano.sql', after: '20261126130000' },
  ] },
  // Lote 7: campos do formulário de contato e planos de parceiro (modelos aprovados em 2026-11-29). Aplicado em 2026-11-29.
  { out: 'lote7', applied: true, plan: [
    { file: '20261129120000_formulario_contato_campos.sql', after: '20261127140000' },
    { file: '20261129130000_planos_parceiro.sql', after: '20261129120000' },
  ] },
  // Lote 8: pesquisa de ambiente de trabalho (ADR-0028, modelo aprovado em 2026-11-29). Aplicado em 2026-11-29.
  { out: 'lote8', applied: true, plan: [
    { file: '20261129140000_pesquisa_ambiente_de_trabalho.sql', after: '20261129130000' },
  ] },
  // Lote 9: triagem por IA (ADR-0029). Nasce com a chave em 'off'. Sobe depois dos lotes 7 e 8: a trava exige a
  // 20261129140000 (lote 8) e recusa rodar antes dela. Aplicado em 2026-11-29 (conferência 12/12 true; chave em 'off').
  { out: 'lote9', applied: true, plan: [
    { file: '20261129180000_ia_triagem_automatica.sql', after: '20261129140000', guard: ADMIN_GUARD,
      warn: 'a chave da IA nasce desligada; ligar só depois do secret, da função e do agendamento (LEIA-ME do lote 9).' },
  ] },
  // Lote 10: alerta interno à equipe quando o trabalhador marca risco imediato (modelo aprovado em 2026-11-29).
  // Depende do lote 9 (coluna complaints.immediate_risk vem da 20261129180000).
  // Aplicado em 2026-11-29 (conferência 7/7 true; hash conferido pelo Back).
  { out: 'lote10', applied: true, plan: [
    { file: '20261129200000_alerta_risco_imediato.sql', after: '20261129180000', guard: ADMIN_GUARD,
      warn: 'depois deste passo, publique a send-notifications v4; sem ela, os alertas ficam na fila e não saem.' },
  ] },
  // Lote 11: tabela RP interna de 15 códigos ligada ao Guia MTE 2025 (ADR-0029, revisão aprovada em 2026-11-29).
  // Sobe depois do lote 10. A própria migration recusa rodar se já houver classificação gravada.
  // Aplicado pelo responsável em 2026-11-29 (conferência 9/9 true).
  { out: 'lote11', applied: true, plan: [
    { file: '20261129210000_tabela_rp_interna.sql', after: '20261129200000', guard: ADMIN_GUARD,
      warn: 'antes de ligar a chave, a ai-triage publicada precisa estar nas instruções rp-2026-11-29.2 (15 códigos).' },
  ] },
  // Lote 12: manifestação anônima sem conta, por protocolo e chave (ADR-0030, 6 decisões aprovadas em 2026-11-29;
  // trava da IA revisada e aprovada pela sessão da IA). Sobe depois do lote 11: a trava exige a 20261129210000.
  // Aplicado em 2026-11-29 (conferência ok; hash das instruções conferido pelo Back).
  { out: 'lote12', applied: true, plan: [
    { file: '20261129220000_manifestacao_anonima.sql', after: '20261129210000', guard: ADMIN_GUARD,
      warn: 'nada muda no site até a Edge Function anon-complaint ser publicada e o front ligar anonymousReportEnabled.' },
  ] },
  // Lote 13: preços e trial do parceiro iguais aos da página Parceiros (TASK-0047, 2026-12-12). Sobe ANTES do push do
  // front com R$ 109,00, R$ 149,00 e 60 dias. Aplicado em 2026-12-14 com liberação escrita do responsável
  // (conferência 5/5 true).
  { out: 'lote13', applied: true, plan: [
    { file: '20261212120000_precos_parceiro_dezembro.sql', after: '20261129220000',
      warn: 'a partir deste passo, parceiro novo em trial ganha 60 dias e os planos custam R$ 109,00 e R$ 149,00; faça o push do front em seguida.' },
  ] },
  // Lote 14: teto da fila de avisos em 60 por dia UTC, para o plano gratuito do Resend (ADR-0020, revisão de 2026-12-14).
  // Sobe ANTES do deploy da send-notifications com os secrets do Resend.
  // Aplicado em 2026-12-14 pelo responsável; hash das instruções conferido pelo Back.
  { out: 'lote14', applied: true, plan: [
    { file: '20261214120000_teto_avisos_resend.sql', after: '20261212120000',
      warn: 'a partir deste passo, a fila envia no máximo 60 avisos por dia (dia UTC); o que passar espera o dia seguinte.' },
  ] },
];

function source(file) {
  for (const dir of ['migrations', 'pending']) {
    const path = join(supabaseDir, dir, file);
    if (existsSync(path)) return { dir, sql: readFileSync(path, 'utf8').replace(/\r\n/g, '\n') };
  }
  throw new Error(`migration não encontrada: ${file}`);
}

function quote(text) {
  let n = 0;
  while (text.includes(`$s${n}$`)) n += 1;
  return `$s${n}$${text}$s${n}$`;
}

// Lotes já aplicados não são regerados (os arquivos ficam como foram rodados), salvo com --all.
for (const { out: outDir, plan, applied } of BATCHES) {
  if (applied && !process.argv.includes('--all')) continue;
  mkdirSync(join(here, outDir), { recursive: true });
  plan.forEach(({ file, after, guard, warn }, idx) => {
    const [, version, name] = /^(\d{14})_(.+)\.sql$/.exec(file);
    const { dir, sql } = source(file);
    const stmts = splitSql(sql);
    for (const s of stmts) {
      if (/^\s*(begin|commit|rollback|start\s+transaction)\b/i.test(s)) throw new Error(`${file}: controle de transação`);
      if (/alter\s+type\s+[^;]*\badd\s+value\b/i.test(s)) throw new Error(`${file}: ALTER TYPE ADD VALUE não roda em transação`);
    }
    const n = String(idx + 1).padStart(2, '0');
    const out = `-- GERADO por supabase/sql-editor/build.mjs a partir de supabase/${dir}/${file}. Não editar à mão.
-- Passo ${n} de ${String(plan.length).padStart(2, '0')}. SQL Editor de produção: colar o arquivo INTEIRO e rodar UMA vez.
-- Tudo ou nada (begin ... commit). Se aparecer erro, nada foi gravado: rode \`rollback;\` sozinho e avise o Back.
-- Depois de rodar: ${n}_conferir_${version}.sql (todas as linhas com ok = true).${warn ? `
-- AVISO: ${warn}` : ''}
begin;
set local lock_timeout = '5s';

do $trava$
begin
  if exists (select 1 from supabase_migrations.schema_migrations where version = '${version}') then
    raise exception 'A migration ${version} já está registrada. Nada foi feito; não rode de novo.';
  end if;
  if not exists (select 1 from supabase_migrations.schema_migrations where version = '${after}') then
    raise exception 'Falta a ${after} (passo anterior). Nada foi feito.';
  end if;${guard ?? ''}
end $trava$;

-- ======== início da migration ${file} (${stmts.length} instruções) ========
${sql.trimEnd()}
-- ======== fim da migration ========

insert into supabase_migrations.schema_migrations (version, name, statements)
values ('${version}', '${name}', array[
${stmts.map((s) => quote(s)).join(',\n')}
]::text[]);

commit;
`;
    const target = join(here, outDir, `${n}_aplicar_${version}.sql`);
    writeFileSync(target, out);
    process.stderr.write(`${outDir}/${basename(target)}: ${stmts.length} instruções\n`);
  });
}
