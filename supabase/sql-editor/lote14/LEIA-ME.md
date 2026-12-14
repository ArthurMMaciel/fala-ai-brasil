# Lote 14 no SQL Editor de produção: teto da fila de avisos no Resend (2026-12-14)

O formato é o mesmo dos lotes anteriores. Não há backup. Decisão: [ADR-0020](../../../docs/adr/ADR-0020-avisos-por-email-pelo-gmail-da-plataforma.md), revisão de 2026-12-14.

- **O que muda:**
  - a fila de avisos envia no máximo **60 por dia**, em vez de 300;
  - o dia passa a ser o **dia UTC** (vira às 21h de Brasília), igual ao do Resend;
  - os outros 40 do limite gratuito do Resend (100 por dia) ficam para os e-mails do Auth e para respostas recebidas.
- **O que não muda:** quem recebe, os textos, a ordem da fila e as permissões. O que passar do teto espera o dia seguinte, sem gastar tentativa.
- **Ordem:** aplicar **antes** de publicar a `send-notifications` com os secrets do Resend. Com o Gmail, o teto menor só deixa a fila mais lenta.
- **Antes de rodar:** o teste em transação desfeita, `supabase/tests/tx/out/teto_tx.sql`. **Aprovado em produção em 2026-12-14**, com liberação escrita do responsável: `falhas: []` no teste do teto (com 59 enviados no dia, sobra 1; com 60, nada sai; envio do dia UTC anterior não conta) e nas 3 linhas da conferência. Contagens iguais antes e depois (41 migrations, 20261214120000 não registrada, nada novo no banco).

| Passo | Arquivo | Esperado |
|---|---|---|
| 01 | `01_aplicar_20261214120000.sql` e depois `01_conferir_20261214120000.sql` | todas as linhas `ok = true` |

- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise o Back.
  - `conferir` com `false`: pare e avise.
- **Rollback:** `supabase/tests/rollback/20261214120000_rollback.sql`. Ele volta a 300 por dia no dia de Brasília, o que só faz sentido se os avisos voltarem ao Gmail.
