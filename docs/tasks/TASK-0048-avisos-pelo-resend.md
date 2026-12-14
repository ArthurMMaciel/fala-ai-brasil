# TASK-0048 — Avisos da plataforma pelo Resend, no lugar do Gmail

- Status: em-andamento (código na main e lote 14 aplicado; secrets, deploy e teste de envio pendentes)
- Área: Back (Edge Function `send-notifications` e migration do teto)
- Prioridade: P1 (os avisos saem de um Gmail pessoal e, pela hipótese de 2026-11-27, chegam só ao responsável)
- Estimativa: 0,5 dia de código, já feito; a troca em produção leva minutos por passo
- Impacto: envio dos avisos às contas, à empresa não cadastrada e do alerta de risco imediato à equipe
- ClickUp: [17tu7rppe78](https://app.clickup.com/t/17tu7rppe78), criada pelo Gestor em 2026-12-14 depois de conferir que não havia duplicada. Relacionada: [17tu7rpj3h3](https://app.clickup.com/t/17tu7rpj3h3) (domínio, Vercel, DNS, Resend e Auth).
- Decisão: [ADR-0020](../adr/ADR-0020-avisos-por-email-pelo-gmail-da-plataforma.md), revisão de 2026-12-14 ("Sim, pede", do responsável, na sessão do Gestor)

## Problema

A `send-notifications` tinha o servidor fixo no código (`smtp.gmail.com`) e usava os secrets `GMAIL_USER` e `GMAIL_APP_PASSWORD`. O remetente visto pelos usuários era o Gmail pessoal do responsável. O teto da fila (300 por dia de Brasília) passa do limite gratuito do Resend (100 por dia UTC).

## Escopo

- `supabase/functions/send-notifications/config.ts`: servidor, porta, usuário, senha e remetente vindos de `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD` e `MAIL_FROM`, com o Gmail como reserva enquanto `SMTP_PASSWORD` não existir. Configuração genérica inválida não cai no Gmail.
- `smtp.ts`: remetente do envelope (`MAIL FROM`) separado do usuário de login. No Resend, o login é `resend`.
- Migration `20261214120000_teto_avisos_resend.sql` (lote 14): teto de 60 por dia, contado no dia UTC.
- Runbooks EMAIL_NOTIFICATIONS (seção "Troca para o Resend") e PILOT_SUSPENSION.

## Fora de escopo

- SMTP do Auth (confirmação de cadastro e senha): o responsável troca no painel do Supabase.
- `Reply-To` para uma caixa da equipe: a caixa ainda não existe.
- Texto do aviso de privacidade sobre o Resend como operador fora do Brasil: fica com o jurídico.

## Critérios de aceite

- [x] Sem os secrets novos, a função continua no Gmail (teste).
- [x] Com os secrets do Resend, login `resend`, envelope e cabeçalho From no remetente configurado (teste).
- [x] Porta fora de 465 e 2465, host com porta, `MAIL_FROM` inválido ou com quebra de linha: `not_configured`, sem cair no Gmail (teste).
- [x] Teto de 60 no dia UTC, com teste em transação desfeita escrito (`supabase/tests/tx/teto_checks.sql`).
- [x] Teste tx do lote 14 em produção, com liberação escrita do responsável (2026-12-14: `falhas: []`, contagens iguais antes e depois).
- [x] Lote 14 aplicado em produção em 2026-12-14 e conferido pelo Back (só leitura: versão registrada, hash igual ao arquivo, teto 60 no dia UTC, reserva só para service_role).
- [ ] Secrets do Resend gravados pelo responsável; função publicada com liberação; rodada do Cron com 200.
- [ ] Um aviso de teste entregue fora do Gmail.
- [ ] Uma semana sem falha: `GMAIL_*` removidos e senha de app revogada.

## Riscos

- O Resend não documenta a resposta SMTP quando a cota acaba (só o 429 da API). O teto de 60 evita chegar lá. Se acontecer, a linha volta para nova tentativa.
- O Auth e a fila dividem os 100 por dia. Um pico de cadastros pode esgotar a cota do dia.

## Rollback

Remover `SMTP_PASSWORD` dos secrets: volta ao Gmail na rodada seguinte, sem deploy. Teto: `supabase/tests/rollback/20261214120000_rollback.sql`.

## Testes

`node --test scripts/test-send-notifications.mjs`: 25 de 25 em 2026-12-14. `npm test` completo antes do commit.
