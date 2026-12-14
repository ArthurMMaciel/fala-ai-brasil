# TASK-0047 — Alinhar cadastro e banco do parceiro aos valores do site

- Status: pronta (código, migration e rollback prontos; decisões confirmadas em 2026-12-14; aguarda a liberação escrita do responsável para o teste tx, o lote 13 e o push)
- Área: Back (migration) e Front (cadastro e textos)
- Prioridade: P1 (o site anuncia um valor e a conta mostra outro)
- Estimativa: 0,5 dia, já feita; aplicação em produção leva minutos
- Impacto: cadastro de parceiro, catálogo `public.plans` e trial novo de parceiro
- ClickUp: [17tu7rpnykf](https://app.clickup.com/t/17tu7rpnykf) (consultado em 2026-12-12: não havia tarefa aberta sobre preço ou trial do parceiro; a do lote 7, concluída, tratava dos valores antigos)

## Problema

O PR 31 (merge `8bde474`, 2026-12-12) mudou a página Parceiros para Presença no Hub R$ 109,00/mês, Destaque no Hub R$ 149,00/mês e 60 dias grátis. O cadastro (`src/domain/commercial.ts`), o legado `src/app/main.js` e o banco (`public.plans` e `private.create_subscription`, migration `20261129130000`) continuavam com R$ 65,00, R$ 99,00 e 90 dias.

## Escopo (feito)

1. `src/domain/commercial.ts`: `partner-presence` 10900, `partner-highlight` 14900, `partnerTrialDays` 60.
2. `src/app/main.js`: os dois textos que diziam "90 dias" passam a usar `partnerTrialDays`.
3. Migration `supabase/migrations/20261212120000_precos_parceiro_dezembro.sql`: `update public.plans` e `private.create_subscription` com `interval '60 days'` para parceiro (`security definer`, `set search_path = ''`). Não toca `public.subscriptions`.
4. Rollback `supabase/tests/rollback/20261212120000_rollback.sql` (função de antes, literal, conferida por diff).
5. SQL Editor: `supabase/sql-editor/lote13/` (aplicar, conferir e LEIA-ME), gerado por `supabase/sql-editor/build.mjs`.
6. Teste em transação desfeita: `supabase/tests/tx/precos_parceiro_checks.sql`, gerado em `supabase/tests/tx/out/precos_parceiro_tx.sql`. **Não executado** (exige liberação escrita do responsável).
7. Testes de front atualizados: `scripts/test-navigation.mjs`, `scripts/test-commercial-address.mjs`, comentário em `scripts/test-textos-sem-promessa.mjs`.

## Decisões do responsável (confirmadas em 2026-12-14, na sessão do Gestor)

1. **Trials de parceiro já em curso mantêm os 90 dias?** Resposta: "Sim, continuam". A migration já faz isso: o `next_billing_at` gravado não muda. O teste tx informa quantos trials de parceiro passam de 60 dias.
2. **Assinaturas existentes passam a ver R$ 109,00 e R$ 149,00?** Resposta: "Isso, sim". O preço não é guardado na assinatura: vem de `public.plans`, então a migration já dá esse resultado. Pagamento continua simulado (ADR-0005).

Nenhuma mudança de código foi necessária. As decisões não liberam a execução: o teste tx, o lote 13 e o push continuam esperando a liberação escrita do responsável.

## Fora de escopo

- Cobrança real (TASK-0018) e preço guardado por assinatura.
- Planos de empresa, patrocinador e Intelligence.

## Critérios de aceite

- `npm test` e `npm run build` verdes.
- Cadastro de parceiro mostra "Presença no Hub · R$ 109,00/mês", "Destaque no Hub · R$ 149,00/mês" e "60 dias grátis · mensal depois".
- Em produção, `02`/`01_conferir` do lote 13 com todas as linhas `ok = true`; trial novo de parceiro com `next_billing_at` = agora + 60 dias; patrocinador continua com um mês.
- Trials já gravados não mudam.

## Ordem em produção

1. Liberação escrita do responsável.
2. (Opcional) `supabase/tests/tx/out/precos_parceiro_tx.sql` em produção, transação desfeita, contagem antes e depois.
3. `supabase/sql-editor/lote13/01_aplicar_20261212120000.sql` e `01_conferir_20261212120000.sql`.
4. Push do front na main (pull --rebase, testes e build antes). Se o front subir antes, o cadastro mostra 60 dias e o banco grava 90.

## Rollback

1. Voltar o front (reverter o commit da TASK-0047 na main).
2. `supabase/tests/rollback/20261212120000_rollback.sql` no SQL Editor. Trials criados com 60 dias nesse intervalo ficam com 60.

## Segurança e dados

Sem dado pessoal novo, sem serviço externo. A função mantém `security definer` e `search_path` vazio, e as permissões existentes (`create or replace` preserva o ACL).
