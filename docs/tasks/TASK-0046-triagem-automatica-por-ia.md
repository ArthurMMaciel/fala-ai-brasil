# TASK-0046 — Triagem por IA (fatores RP) e liberação automática

- Status: em-andamento (lote 9 aplicado em produção em 2026-11-29, conferência 12/12 true, chave em `off`; faltam secrets, deploy, agendamento e ligar a chave)
- Área: Back (banco e Edge Function), Front (telas depois), jurídico (aviso e termos)
- Prioridade: P0 (apresentação de 2026-12-01)
- Estimativa: código 1 dia; produção depende do responsável (SQL, secret, deploy, cron)
- Impacto: a manifestação e a resposta da empresa deixam de depender do operador no caso normal
- ADR: [ADR-0029](../adr/ADR-0029-triagem-e-liberacao-automatica-por-ia.md)
- ClickUp: **não consultado** nesta sessão (sem liberação para usar o token). Fica com o Gestor verificar duplicidade e criar a tarefa com link para este arquivo.

## Problema

O responsável decidiu, em 2026-11-29, que a manifestação classificada vai sozinha à empresa e que a resposta da empresa validada pela IA vai sozinha ao trabalhador, com salvaguardas.

## Escopo (feito)

1. Tabela `rp_factors` com os 13 fatores do Guia do MTE (2025), p. 7, como dado versionado.
2. Edge Function `ai-triage` (OpenAI `gpt-4.1`, `store: false`, JSON estrito, timeout de 25 s).
3. Fila, chave geral (`off`/`assist`/`on`), auditoria imutável e decisão no banco (`ai_apply_*`).
4. Salvaguardas (a) a (e) da ADR-0029.
5. Testes: `scripts/test-ai-triage.mjs` (23 testes, OpenAI simulada); `supabase/tests/tx/ia_checks.sql` (gerado em `out/ia_tx.sql`, **não executado**).
6. SQL Editor: `supabase/sql-editor/lote9/` (aplicar, conferir, chave e LEIA-ME); rollback em `supabase/tests/rollback/20261129180000_rollback.sql`.
7. Estimativa de custo na ADR-0029.
8. Risco imediato (decisão do responsável, 2026-11-29): `complaints.immediate_risk` e `set_complaint_immediate_risk`; só "não" permite triagem automática.
9. Tabela RP interna de 15 códigos ligada ao Guia MTE 2025 (revisão da ADR-0029 aprovada pelo responsável em 2026-11-29): migration `20261129210000` (lote 11, **aplicada em produção em 2026-11-29**, conferência 9/9 true), `mte_factors`, `rp_factor_mte`, `get_complaint_rp_factors` com `mte_factors`; trava de risco sem código RP, com a categoria `evento_traumatico`; instruções `rp-2026-11-29.2`. Testes: `scripts/test-ai-triage.mjs` (26) e `supabase/tests/tx/rp15_checks.sql` (gerado em `out/rp15_tx.sql`; **Aprovado em produção em 2026-11-29**, com liberação escrita do responsável, com o lote 10 já aplicado: `falhas: []`, desfechos dos 8 casos como esperado; contagens iguais antes e depois (38 migrations, 20261129210000 não registrada, `rp_factors` com 13, `mte_factors` ausente, chave em `off`, nada novo nas tabelas da IA).); rollback `supabase/tests/rollback/20261129210000_rollback.sql`; SQL Editor `supabase/sql-editor/lote11/`.

## Fora de escopo

- Telas (Front): contrato na ADR-0029, incluindo a pergunta de risco imediato e os canais de emergência.
- `employment_link` e `link_duration`: só proposta na ADR-0029.
- Termos e aviso: só indicação na ADR-0029.
- Reescrita do relato pela IA (ADR-0025).

## Critérios de aceite

- Com a chave em `off`, nenhum trabalho é criado e nada vai à OpenAI (teste tx, passo 1 e 8).
- Risco alto do modelo, categoria de risco (inclusive `evento_traumatico`) ou sinal local seguram o caso; nenhum código RP retém sozinho desde o lote 11 (tx do lote 9, B e C; tx do lote 11, casos 2 a 5; unitário de sinais).
- Falha ou timeout não liberam nada e ficam auditados (unitário com 5 falhas; tx, G).
- Resposta reprovada fica `in_review`, sem devolução nem envio (tx, passo 6).
- Cada decisão tem modelo, versão do prompt, resultado e horário (tx, A).
- Empresa vê fatores só depois da liberação e não lê a auditoria (tx, passo 5).

## Pendências do responsável

0. Ordem: lotes 7 e 8 do Back aplicados antes do lote 9.
1. ~~Teste tx em produção~~: **feito em 2026-11-29**, com liberação escrita do responsável nesta sessão. Resultado `aprovado: true`, `falhas: []`, 13 casos de teste; contagens de 14 tabelas iguais antes e depois, 20261129180000 não registrada, nenhuma tabela ou coluna nova. Refeito na versão final (com `ai_automation_mode()`), depois dos lotes 7 e 8 aplicados, com nova liberação: aprovado, contagens iguais. Refazer se a migration mudar.
2. ~~Lote 9 no SQL Editor~~: aplicado e conferido em 2026-11-29 (12/12 true).
3. Secrets `OPENAI_API_KEY` e `AI_CRON_SECRET`, e Vault `ai_cron_secret`.
4. Deploy da `ai-triage` e agendamento (LEIA-ME do lote 9).
5. Ligar `assist` e depois `on`.
6. Decisões que restam na ADR-0029: `employment_link`/`link_duration`, ameaça de demissão, base legal e DPA, alerta de risco imediato. (`immediate_risk` decidido em 2026-11-29. Numeração RP: tabela interna de 15 códigos, aprovada em 2026-11-29; os relatórios-exemplo da Michele já seguem essa numeração.)
7. Lote 11: ~~teste tx~~ aprovado e ~~aplicar e conferir~~ feito em 2026-11-29 (9/9 true); publicar a `ai-triage` em `rp-2026-11-29.2` antes de ligar a chave. Validar as ligações ao MTE marcadas "julgamento nosso" na ADR-0029.

## Rollback

Chave em `off`. Rollback completo no arquivo indicado na ADR-0029.
