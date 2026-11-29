# Lote 11 no SQL Editor de produção: tabela RP interna de 15 códigos (2026-11-29)

**Aplicado pelo responsável em 2026-11-29: conferência 9/9 `ok = true`.** A migration saiu de `supabase/pending` para `supabase/migrations`. Não rodar de novo.

O formato é o mesmo dos lotes anteriores. Não há backup.

- **O que muda** (revisão da ADR-0029 aprovada pelo responsável em 2026-11-29):
  - `rp_factors` passa a ter os 15 códigos da "Tabela de riscos psicossociais" do RH Escuta.Aí;
  - os 13 fatores do Guia MTE 2025 (p. 7) vão para `mte_factors`, sem reescrita;
  - `rp_factor_mte` liga cada código ao fator do guia (equivalente ou parcial), para o relatório da NR-1;
  - a trava de risco deixa de usar o código RP08: retém por `risco_alto.sim`, por qualquer categoria de risco (inclusive a nova `evento_traumatico`), por sinal local e por risco imediato. RP01 sozinho não retém;
  - `get_complaint_rp_factors` ganha a coluna `mte_factors`.
- **Depende do lote 10** (20261129200000). A trava recusa rodar sem ele, sem ninguém em `private.platform_admins` ou se já houver classificação gravada.
- **Com a chave em `off`, nada muda para o usuário.** Antes de ligar a chave, a `ai-triage` publicada precisa estar nas instruções `rp-2026-11-29.2` (o código atual do repositório). Se a função antiga (`rp-2026-11-29.1`) rodar depois deste lote, os códigos que ela devolver são lidos com o significado novo.
- **Antes de rodar:** o teste em transação desfeita, `supabase/tests/tx/out/rp15_tx.sql`, com liberação escrita do responsável. Ele inclui o lote 10 (pulado se já aplicado). **Aprovado em produção em 2026-11-29**, com liberação escrita do responsável, com o lote 10 já aplicado: `falhas: []`, desfechos dos 8 casos como esperado; contagens iguais antes e depois (38 migrations, 20261129210000 não registrada, `rp_factors` com 13, `mte_factors` ausente, chave em `off`, nada novo nas tabelas da IA).

| Passo | O que | Onde | Esperado |
|---|---|---|---|
| 01 | `01_aplicar_20261129210000.sql` e depois `01_conferir_20261129210000.sql` | SQL Editor | todas as linhas `ok = true` |
| 02 | Publicar a `ai-triage` (só quando for ligar a IA; LEIA-ME do lote 9) | responsável | `prompt_version` = `rp-2026-11-29.2` nas decisões |

- **Se algo falhar:**
  - Erro no `aplicar`: nada foi gravado. Rode `rollback;` sozinho e avise a sessão da IA.
  - `conferir` com `false`: pare e avise.
- **Rollback:** `supabase/tests/rollback/20261129210000_rollback.sql`, com a chave em `off`. Recusa rodar se já houver classificação com os códigos novos.
