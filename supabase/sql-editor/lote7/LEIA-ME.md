# Lote 7 no SQL Editor de produção: formulário de contato e planos de parceiro (2026-11-29)

O formato é o mesmo dos lotes anteriores. Não há backup. Os dois modelos foram aprovados pelo responsável em 2026-11-29.

- **Passo 01: campos do formulário de contato.**
  - Entram o assunto (contato, pedido de relatório, pedido de proposta) e cidade/UF.
  - Para empresa, entram também o cargo e a faixa de colaboradores. Para parceiro, a especialização, a modalidade e o plano de interesse.
  - No banco, os campos são opcionais. O site atual continua funcionando até o push do Front.
- **Passo 02: planos de parceiro.**
  - Presença no Hub custa R$ 65,00 e Destaque no Hub, R$ 99,00.
  - Profissional e Nacional ficam inativos, e as assinaturas deles passam para Destaque, com as mesmas datas.
  - O trial do parceiro novo passa a ser de 90 dias.
- **Teste:** `supabase/tests/tx/out/lote7_tx.sql` foi aprovado em produção em transação desfeita, em 2026-11-29.

| Passo | Arquivo | Esperado |
|---|---|---|
| 01 | `01_aplicar_20261129120000.sql` e depois `01_conferir_20261129120000.sql` | todas as linhas `ok = true` |
| 02 | `02_aplicar_20261129130000.sql` e depois `02_conferir_20261129130000.sql` | todas as linhas `ok = true` |

- **Ordem com o Front:** aplicar o lote antes do push do Front que usa os campos e os planos novos.
- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise o Back.
  - `conferir` com `false`: pare e avise.
- **Rollback, na ordem inversa:**
  1. `supabase/tests/rollback/20261129130000_rollback.sql`. As assinaturas em Destaque voltam todas para Nacional.
  2. `supabase/tests/rollback/20261129120000_rollback.sql`. Os campos novos dos pedidos se perdem.
