# Lote 10 no SQL Editor de produção: alerta interno de risco imediato (2026-11-29)

O formato é o mesmo dos lotes anteriores. Não há backup.

- **O que muda:** quando o trabalhador marca risco imediato numa manifestação, entra na fila de avisos um alerta para a equipe (`private.platform_admins`). Esse alerta:
  - vai a cada e-mail da equipe;
  - leva só o protocolo e o link de entrada: sem texto do relato, sem empresa e sem identidade;
  - sai uma vez por caso; marcar de novo não duplica;
  - conta no teto diário de mensagens.
- **O que não muda ao aplicar:**
  - a `send-notifications` publicada hoje (v3) continua funcionando e não recebe o alerta: a reserva só entrega o alerta a quem pede (`p_include_team_alerts`);
  - nada vai para fora da equipe: alto risco não gera contato externo automático.
- **Depende do lote 9:** a coluna `complaints.immediate_risk` vem da 20261129180000. A trava recusa rodar sem ela.
- **Antes de rodar:** o teste em transação desfeita, `supabase/tests/tx/out/alerta_tx.sql`. Ele foi aprovado em produção em 2026-11-29, antes do lote 9, junto com a versão final da 20261129180000: `falhas: []` e contagens iguais antes e depois. Com o lote 9 aplicado (conferência 12/12), o arquivo foi gerado de novo só com a 20261129200000. **Aprovado de novo em produção em 2026-11-29, depois do lote 9**, com liberação escrita do responsável: `falhas: []` no alerta e nas 7 linhas da conferência; contagens iguais antes e depois (37 migrations, 20261129200000 não registrada, gatilho ausente, nada novo no banco).

| Passo | O que | Onde | Esperado |
|---|---|---|---|
| 01 | `01_aplicar_20261129200000.sql` e depois `01_conferir_20261129200000.sql` | SQL Editor | todas as linhas `ok = true` |
| 02 | Avisar o Back. Ele confere a migration aplicada (só leitura) e pede sua liberação para publicar a `send-notifications` v4 | sessão do Back | v4 publicada |

- **Entre os passos 01 e 02:** um alerta criado nesse intervalo fica na fila e sai quando a v4 for publicada.
- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise o Back.
  - `conferir` com `false`: pare e avise.
- **Rollback:** `supabase/tests/rollback/20261129200000_rollback.sql`. Ele tira o gatilho e volta a reserva antiga. Antes dele, volte a `send-notifications` para a v3, que não pede o alerta.
