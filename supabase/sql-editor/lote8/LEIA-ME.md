# Lote 8 no SQL Editor de produção: pesquisa "Escuta sobre o Ambiente de Trabalho" (ADR-0028)

O formato é o mesmo dos lotes anteriores. Não há backup. O modelo foi aprovado pelo responsável em 2026-11-29.

- **O que muda:**
  - O trabalhador pode responder a pesquisa uma vez por manifestação.
  - A resposta guarda só a empresa e o mês: nem pessoa, nem manifestação, nem data e hora.
  - A empresa vê só médias de trimestres fechados, separadas em ativos e ex, com no mínimo 5 respostas por grupo.
  - Comentário só aparece à empresa depois de aprovado pela equipe.
- **Teste:** `supabase/tests/tx/out/pesquisa_tx.sql` foi aprovado em produção em transação desfeita, em 2026-11-29.
- **Ordem:** aplicar depois do lote 7, porque a trava confere a 20261129130000. O Front só liga o modal depois do aviso do Back.

| Passo | Arquivo | Esperado |
|---|---|---|
| 01 | `01_aplicar_20261129140000.sql` e depois `01_conferir_20261129140000.sql` | todas as linhas `ok = true` |

- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise o Back.
  - `conferir` com `false`: pare e avise.
- **Rollback:** `supabase/tests/rollback/20261129140000_rollback.sql`. Ele apaga as respostas da pesquisa.
