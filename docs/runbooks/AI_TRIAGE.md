# Runbook — Triagem por IA (`ai-triage`)

Decisão: [ADR-0029](../adr/ADR-0029-triagem-e-liberacao-automatica-por-ia.md). Instalação: [LEIA-ME do lote 9](../../supabase/sql-editor/lote9/LEIA-ME.md). Incidente de qualidade ou vazamento: [AI_ERROR](AI_ERROR.md).

## Desligar agora (sem deploy)

1. SQL Editor: `supabase/sql-editor/lote9/02_chave_da_ia.sql` com `v_state := 'off'` e o motivo.
2. Na próxima rodada (até 1 minuto), o que estiver na fila é descartado e os casos ficam na fila normal da equipe.
3. Se a suspeita for de chave vazada: revogar a chave no painel da OpenAI e seguir [CREDENTIAL_LEAK](CREDENTIAL_LEAK.md).

## Ver o que a IA fez (só leitura, SQL Editor)

```sql
-- Últimas decisões, sem texto.
select created_at, kind, outcome, priority, high_risk, risk_categories, issue_codes, local_flags, confidence,
       error_code, model_returned, prompt_version, input_tokens, cached_input_tokens, output_tokens, latency_ms
from public.ai_decisions order by created_at desc limit 50;

-- Desfechos e custo aproximado do dia (preço da ADR-0029; cache não descontado).
select outcome, count(*), sum(input_tokens) as entrada, sum(output_tokens) as saida,
       round((sum(input_tokens) * 2.0 + sum(output_tokens) * 8.0) / 1e6, 4) as usd
from public.ai_decisions where created_at >= now() - interval '1 day' group by outcome;

-- Fila agora.
select status, kind, count(*) from private.ai_jobs group by 1, 2;

-- Agendamento.
select status, start_time from cron.job_run_details
where jobid = (select jobid from cron.job where jobname = 'ai-triage') order by start_time desc limit 5;
```

## Sinais de problema

| Sinal | O que fazer |
|---|---|
| Muitos `error` com `http_4xx` | Chave inválida ou sem saldo. Chave `off`, conferir o secret e o painel da OpenAI |
| `http_429` frequente | Limite da conta. Manter; os casos ficam com a equipe |
| `timeout` frequente | Lentidão do provedor. Manter; a equipe cobre |
| `stale` | A função caiu no meio. Conferir os logs da função (sem texto) |
| Caso grave liberado (`released` com risco depois visto pela equipe) | Chave `off`, seguir AI_ERROR, registrar o caso (sem conteúdo) e rever os sinais locais em `supabase/functions/ai-triage/triage.ts` |
| Fila `pending` crescendo | Agendamento parado ou secret errado (401). Ver `cron.job_run_details` e `net._http_response` |

## Mudar instruções

Qualquer mudança em `supabase/functions/ai-triage/prompts.ts` troca `PROMPT_VERSION`, passa pelos testes (`npm test`) e exige novo deploy. O hash sha256 de cada versão fica em `ai_decisions.prompt_sha256`.
