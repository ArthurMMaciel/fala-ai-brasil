# Lote 9 no SQL Editor de produção: triagem por IA (2026-11-29)

O formato é o mesmo dos lotes anteriores. Não há backup. Decisão e riscos: [ADR-0029](../../../docs/adr/ADR-0029-triagem-e-liberacao-automatica-por-ia.md). Operação: [AI_TRIAGE](../../../docs/runbooks/AI_TRIAGE.md).

- **O que muda:** tabela `rp_factors` (13 fatores do Guia do MTE, 2025, p. 7), fila e auditoria da IA, chave geral, coluna `company_responses.summary_source` e as funções da Edge Function `ai-triage` e da equipe.
- **O que não muda ao aplicar:** a chave nasce em `off`. Sem ligar a chave, nada entra na fila, nada é enviado à OpenAI e nada é liberado sozinho. Trabalhador, empresa e equipe seguem como hoje.
- **Trava:** exige o lote 8 do Back (20261129140000) aplicado e alguém na equipe (`private.platform_admins`). Não usa nada dos lotes 7 e 8; a ordem é só a combinada.
- **Antes de rodar:** o teste em transação desfeita, `supabase/tests/tx/out/ia_tx.sql`. **Aprovado em produção em 2026-11-29 na versão final** (com `ai_automation_mode()`), depois de os lotes 7 e 8 terem sido aplicados, com liberação escrita do responsável: `falhas: []`, 13 casos, contagens iguais antes e depois (36 migrations registradas; 20261129180000 não registrada; nada novo no banco). Se a migration mudar, rodar de novo.
- **Ordem:** depois dos lotes 7 e 8 do Back. A trava do `aplicar` exige a 20261129140000 (lote 8) registrada e recusa rodar antes.

## Passos (todos do responsável)

| Passo | O que | Onde | Esperado |
|---|---|---|---|
| 01 | `01_aplicar_20261129180000.sql` e depois `01_conferir_20261129180000.sql` | SQL Editor | todas as linhas `ok = true` |
| 02 | Chave da OpenAI no secret `OPENAI_API_KEY` | Painel do Supabase > Edge Functions > Secrets | secret criado; a chave nunca vai para o Git, chat ou log |
| 03 | Segredo do agendador: gerar um valor aleatório e gravar em **dois** lugares, com o mesmo valor: secret `AI_CRON_SECRET` da função e Vault `ai_cron_secret` | Secrets e Vault (como o `notify_cron_secret` do [EMAIL_NOTIFICATIONS](../../../docs/runbooks/EMAIL_NOTIFICATIONS.md)) | os dois existem |
| 04 | Publicar a função `ai-triage` com `--no-verify-jwt`, seguindo os passos 1 a 4 do [EDGE_FUNCTION_DEPLOY](../../../docs/runbooks/EDGE_FUNCTION_DEPLOY.md) (mesmo jeito da `send-notifications`) | terminal, com o login dele (ignorar a variável `SUPABASE_ACCESS_TOKEN` do Windows) | função publicada |
| 05 | Uma chamada manual (o `select net.http_post(...)` do passo 06, sem o `cron.schedule`) | SQL Editor | em `net._http_response`: status 200 e `{"claimed":0,...}` |
| 06 | Agendamento a cada minuto (abaixo) | SQL Editor | rodadas `succeeded` em Integrations > Cron |
| 07 | Ligar: primeiro `assist`, conferir alguns casos; depois `on`, com `02_chave_da_ia.sql` | SQL Editor | linha nova em `ai_automation_log` |

```sql
select cron.schedule(
  'ai-triage',
  '* * * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/ai-triage',
    headers := jsonb_build_object(
      'content-type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'ai_cron_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 90000  -- até 3 chamadas de 25 s; a função tem 150 s no Free
  );
  $$
);
```

- **Na chave da OpenAI (passo 02):** criar num projeto próprio para a plataforma, com limite de gasto mensal no painel da OpenAI. Conferir no painel, em Data controls, a retenção do projeto. O `store=false` da chamada impede guardar a resposta para consulta pela API; não substitui o que o contrato e a política de dados da OpenAI dizem sobre retenção para monitoramento de abuso. Isso é ponto da ADR-0029 para o jurídico.
- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise.
  - `conferir` com `false`: pare e avise.
  - Comportamento estranho depois de ligar: `02_chave_da_ia.sql` com `off`. Não precisa de deploy; os casos voltam à fila da equipe.
- **Rollback completo:** `supabase/tests/rollback/20261129180000_rollback.sql` (exporta a trilha antes; o que a IA já liberou continua liberado).
