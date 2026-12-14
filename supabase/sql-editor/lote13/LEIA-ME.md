# Lote 13 no SQL Editor de produção: preços e trial do parceiro (2026-12-12)

Mesmo formato dos lotes anteriores. Não há backup. Tarefa: `docs/tasks/TASK-0047-alinhar-precos-e-trial-do-parceiro.md`.

- **Passo 01: preços e trial do parceiro iguais aos da página Parceiros.**
  - Presença no Hub passa de R$ 65,00 para R$ 109,00. Destaque no Hub passa de R$ 99,00 para R$ 149,00.
  - O trial do parceiro novo passa de 90 para 60 dias. Patrocinador e empresa não mudam.
  - Nenhuma assinatura é tocada: trials em curso mantêm a data gravada. Quem já assina passa a ver o valor novo, porque o preço vem do plano.
- **Teste:** `supabase/tests/tx/out/precos_parceiro_tx.sql`, em transação desfeita. Aprovado em produção em 2026-12-14 (`falhas: []`), com contagens iguais antes e depois.
- **Aplicado em produção em 2026-12-14**, com liberação escrita do responsável: conferência 5/5 `true`, 41 migrations, nenhuma assinatura alterada.

| Passo | Arquivo | Esperado |
|---|---|---|
| 01 | `01_aplicar_20261212120000.sql` e depois `01_conferir_20261212120000.sql` | todas as linhas `ok = true` |

- **Ordem com o Front:** aplicar este lote antes do push do front com R$ 109,00, R$ 149,00 e 60 dias. Se o front subir antes, o cadastro mostra 60 dias e o banco grava 90.
- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise o Back.
  - `conferir` com `false`: pare e avise.
- **Rollback:** voltar o front primeiro e depois rodar `supabase/tests/rollback/20261212120000_rollback.sql`. Trials criados com 60 dias nesse intervalo ficam com 60.
