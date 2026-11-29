# Lote 12 no SQL Editor de produção: manifestação anônima (2026-11-29)

O formato é o mesmo dos lotes anteriores. Não há backup. Decisão e riscos: [ADR-0030](../../../docs/adr/ADR-0030-manifestacao-anonima-sem-conta.md).

- **O que muda no banco:**
  - o caso ganha um modo, sigiloso ou anônimo; tudo que já existe fica sigiloso;
  - a anônima não tem trabalhador. É acompanhada por protocolo e chave, e só o hash da chave é guardado;
  - a IA nunca recebe caso anônimo nem resposta a ele, em três pontos: fila, reserva e liberação (revisado e aprovado pela sessão da IA);
  - a anônima fica fora do ranking e da responsividade;
  - limites: 3 envios por IP por hora, 30 no total por hora e 5 por empresa por dia.
- **O que não muda ao aplicar:**
  - ninguém consegue enviar anônima até a Edge Function `anon-complaint` ser publicada (passo 02), e o site só mostra a opção quando o front ligar `anonymousReportEnabled`;
  - a sigilosa, a empresa, a equipe e a IA seguem como hoje.
- **Trava:** exige o lote 11 (20261129210000) aplicado e alguém na equipe.
- **Antes de rodar:** o teste em transação desfeita, `supabase/tests/tx/out/anonima_tx.sql`. **Aprovado em produção em 2026-11-29, depois do lote 11**, com liberação escrita do responsável: `falhas: []` no teste completo e nas 8 linhas da conferência; contagens iguais antes e depois (39 migrations, 20261129220000 não registrada, nada novo no banco). Na primeira rodada, o teste achou uma falha que foi corrigida antes do commit: `owns_complaint` devolvia nulo, em vez de falso, para quem não é dono do caso, e `close_complaint` e `rate_response` deixavam passar.

## Passos (todos do responsável)

| Passo | O que | Onde | Esperado |
|---|---|---|---|
| 01 | `01_aplicar_20261129220000.sql` e depois `01_conferir_20261129220000.sql` | SQL Editor | todas as linhas `ok = true` |
| 02 | Secret `ANON_IP_SECRET` da função `anon-complaint`: um valor aleatório com 32 ou mais caracteres. Também `ALLOWED_ORIGINS`, igual ao da `cnpj-lookup` | Painel do Supabase > Edge Functions > Secrets | os dois existem; o valor nunca vai para o Git, chat ou log |
| 03 | Publicar `anon-complaint` com `--no-verify-jwt` (o Back faz, com a sua liberação) | terminal | função publicada |
| 04 | O front liga `anonymousReportEnabled`, só depois do texto jurídico sobre registros técnicos de acesso | Front | opção anônima no site |

- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise o Back.
  - `conferir` com `false`: pare e avise.
- **Rollback:** `supabase/tests/rollback/20261129220000_rollback.sql`. Ele só roda se não houver manifestação anônima gravada; antes, tire do ar a `anon-complaint` e desligue a opção no site.
