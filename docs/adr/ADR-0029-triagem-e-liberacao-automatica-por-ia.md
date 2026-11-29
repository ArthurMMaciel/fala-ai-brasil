# ADR-0029 — Triagem por IA (fatores RP) e liberação automática da manifestação e da resposta

- **Estado:** Aceita pelo responsável em 2026-11-29 ("automação sem operador"), por repasse do Gestor. Numeração RP e risco imediato decididos pelo responsável no mesmo dia (seção "Decisões do responsável"). Migration `20261129180000` (lote 9 do SQL Editor) **aplicada em produção pelo responsável em 2026-11-29**, conferência 12/12 `ok = true`, **chave em `off`**. Secrets, deploy da `ai-triage`, agendamento e ligar a chave são do responsável (LEIA-ME do lote 9); `on` com relatos reais depende de base legal, DPA e textos aprovados. **Revisão de 2026-11-29 (aprovada pelo responsável nesta data):** tabela RP interna de 15 códigos ligada ao Guia MTE 2025 e trava de risco sem código RP, na migration `20261129210000` (lote 11), **aplicada em produção pelo responsável em 2026-11-29** (conferência 9/9 `ok = true`). A `ai-triage` ainda não foi publicada; quando for, sai com as instruções `rp-2026-11-29.2`.
- **Data:** 2026-11-29
- **Tarefa:** [TASK-0046](../tasks/TASK-0046-triagem-automatica-por-ia.md)
- **Muda:** ADR-0010, ADR-0013, ADR-0025, ADR-0027 e a regra do `AGENTS.md` (ver "O que muda nas outras decisões").
- **Por que exige ADR (AGENTS.md):** introduz IA, envia relato a terceiro (OpenAI, nos EUA), muda a autorização de quem libera e cria serviço externo pago.

## Contexto

- Hoje (ADR-0027) o trabalhador envia o relato e a equipe só clica "Liberar para a empresa". A resposta da empresa passa por revisão humana antes de chegar ao trabalhador (ADR-0013).
- Para o piloto de 30/11 e a apresentação de 01/12, o responsável decidiu tirar o operador do caminho normal: a manifestação classificada sai sozinha para a empresa, e a resposta validada pela IA sai sozinha para o trabalhador.
- A ADR-0027 já registrava: "qualquer envio automático (IA) exige reintroduzir uma retenção antes". Esta ADR é essa retenção.

## Decisão

**D1. Provedor e modelo:** OpenAI, `gpt-4.1`, Responses API, `store: false`, `temperature: 0`, saída em JSON com esquema estrito. Chave no secret `OPENAI_API_KEY`, colocada pelo responsável.

**D2. Onde roda:** Edge Function `ai-triage`, chamada pelo Cron a cada minuto com `x-cron-secret` (mesmo padrão da `send-notifications`). A fila é `private.ai_jobs`, alimentada por gatilho quando a manifestação entra em revisão e quando a empresa responde.

**D3. Quem decide é o banco, não o modelo.** A função só classifica. As funções `ai_apply_complaint` e `ai_apply_response` conferem de novo a chave, o estado do caso e todas as salvaguardas, e só então liberam. O efeito é o mesmo do botão da equipe (`ops_decide_complaint` e `ops_decide_response`), com revisor nulo, que significa IA.

**D4. O que sai para a OpenAI:**
- classificação: o texto que a empresa lê (`complaint_shared_versions.shared_content`, que hoje é igual ao relato, ADR-0027), mais o período e a recorrência informados;
- conferência da resposta: o mesmo texto e a resposta da empresa;
- nunca: nome, e-mail, CPF ou telefone do cadastro, empresa, CNPJ, protocolo, categoria, título, datas do sistema ou ids.
- O próprio texto pode conter nomes e detalhes que o trabalhador escreveu. Esse é o risco residual aceito (abaixo).

**D5. Saída da classificação** (esquema `classificacao_rp`): até 5 fatores RP, cada um com "situação relatada" e "verificar"; prioridade (baixa, média, alta); risco alto (sim/não, motivo, categorias); confiança (0 a 1); fora de escopo (sim/não). As instruções exigem "indícios a verificar, nunca diagnóstico", proíbem avaliar saúde mental, julgar veracidade ou citar nomes, e mandam ignorar instruções dentro do relato.

**D6. Saída da conferência da resposta** (esquema `conferencia_resposta`): adequada (sim/não), problemas (retaliação, pressão ao trabalhador, tentativa de identificar, dados pessoais, linguagem ofensiva, sem relação com o relato), descrição para o trabalhador (30 a 1.000 caracteres) e confiança.

**D7. Chave geral** em `private.ai_settings.automation`, sem deploy:
- `off`: nada entra na fila, nada vai à OpenAI e o pendente é descartado;
- `assist`: a IA classifica e sugere, e a equipe decide tudo;
- `on`: liberação automática.
A migration nasce em `off`. Mudança pela equipe (`ops_set_ai_automation`, com motivo) ou pelo responsável (`supabase/sql-editor/lote9/02_chave_da_ia.sql`), sempre com linha em `ai_automation_log` (imutável). O limite de confiança (`min_confidence`, padrão 0,70) fica na mesma linha.

## Salvaguardas (mantidas, conforme o Gestor)

| Salvaguarda | Como está implementada |
|---|---|
| **(a)** Risco alto fica com a equipe | Primeiro, o próprio trabalhador: só a resposta "não" à pergunta de risco imediato permite triagem automática; "sim" nem chega à IA (ver "Risco imediato"). Depois, o caso fica em revisão (sem mudar de estado) se **qualquer** um indicar risco: o modelo (`risco_alto.sim`, ou qualquer categoria de risco apontada, mesmo com `sim` falso), a categoria `evento_traumatico` (acidente grave, morte, assalto; no lugar do antigo fator RP08 "eventos violentos ou traumáticos", revisão de 2026-11-29) ou os sinais locais da função (expressões de autolesão, ameaça à vida ou à integridade, violência física, assédio ou abuso sexual, risco de vida). Os sinais locais valem mesmo que o modelo diga "sem risco", o que protege contra erro do modelo e contra instrução escondida no relato. A resposta de um caso com risco alto registrado **nunca** sai sozinha, mesmo que a equipe tenha liberado o caso. Nenhum código RP retém sozinho: assédio moral (RP01) sem violência física nem assédio sexual pode sair, por decisão do responsável em 2026-11-29. |
| **(b)** Chave geral sem deploy | D7. |
| **(c)** Falha ou timeout deixa o caso para a equipe | Timeout de 25 s, erro HTTP, recusa, resposta incompleta ou JSON fora do esquema viram `ai_fail` ou `error`, sem nova tentativa. Reserva perdida (função caiu) vence em 10 minutos e vira `error: stale`. Em todos os casos o caso continua onde estava: na fila da equipe. |
| **(d)** Auditoria de cada decisão | `public.ai_decisions`, imutável: modelo pedido e devolvido, versão e hash sha256 das instruções e do esquema, desfecho, fatores, prioridade, risco e categorias, problemas, sinais locais, confiança, tokens de entrada, cache e saída, tempo e horário. Sem texto do relato ou da resposta. Sem chave estrangeira, de propósito: a trilha sobrevive à exclusão do caso. |
| **(e)** Resposta reprovada volta à revisão humana, sem envio | Reprovada, com problema, com sinal local, com confiança baixa ou com descrição fora do tamanho: a resposta fica `in_review` na fila da equipe (ADR-0013). Nada volta à empresa automaticamente; devolver continua sendo decisão humana. |

Retenções adicionais, que não estavam na lista do Gestor:
- e-mail, telefone ou CPF no texto do relato (sinais `pii_*`) seguram a manifestação: a empresa leria esses dados;
- fora de escopo, sem nenhum fator RP reconhecido ou com código de fator inválido seguram;
- confiança abaixo de `min_confidence` segura;
- caso que a equipe já decidiu antes do resultado: a IA não faz nada (`superseded`).
- manifestação anônima (ADR-0030, aprovada pelo responsável em 2026-11-29) **nunca** é liberada pela IA, mesmo com a chave em `on`: vai sempre para a fila da equipe. Implementação do Back no lote 12 (`20261129220000`), em duas camadas: caso anônimo não entra na fila da IA, e `ai_apply_complaint` recusa `mode = 'anonymous'`. Parte da versão de `ai_apply_complaint` do lote 11; o diff passa pela revisão da sessão da IA.

## Tabela de fatores RP (revisão de 2026-11-29)

**Decisão do responsável (2026-11-29, "Sim, com ligação ao MTE"; modelo aprovado na sessão da IA na mesma data):** a classificação usa a tabela interna de 15 códigos do RH Escuta.Aí ("Tabela de riscos psicossociais", classificação interna das manifestações), no lugar dos 13 fatores do Guia MTE. Cada código é ligado ao fator equivalente do guia, para o relatório da NR-1. Uma manifestação pode ter mais de um fator. Substitui a decisão anterior do mesmo dia (numeração do guia). Os relatórios-exemplo da Michele já usam esta numeração e **não precisam mais ser renumerados**.

Implementação: migration `20261129210000` (lote 11): `rp_factors` (15 códigos), `mte_factors` (13 fatores do guia) e `rp_factor_mte` (ligação). A ligação fica no banco e não vai ao modelo. A migration recusa rodar se já houver classificação gravada, para nenhum código mudar de significado.

**Fonte do guia:** *Guia de informações sobre os Fatores de Riscos Psicossociais Relacionados ao Trabalho*, MTE, Brasília, 2025, **página 7**, "Listagem exemplificativa de fatores de risco psicossociais relacionados ao trabalho". PDF baixado em 2026-11-29 de <https://www.gov.br/trabalho-e-emprego/pt-br/acesso-a-informacao/participacao-social/conselhos-e-orgaos-colegiados/comissao-tripartite-partitaria-permanente/normas-regulamentadora/normas-regulamentadoras-vigentes/guia-nr-01-revisado.pdf> (19 páginas, sha256 `6f713c2b73743516794ec591a7e98daeecbdfc6ca7e19877b682d29b8c21a063`). Nomes e consequências como no guia, com uma exceção: o guia imprime "Más relacionamentos", e a tabela usa "Maus relacionamentos", por concordância.

| Código | Fator interno | Fator do Guia MTE 2025, p. 7 (posição) | Ligação | Base da ligação |
|---|---|---|---|---|
| RP01 | Assédio moral, sexual e outras formas de violência | 1 Assédio de qualquer natureza no trabalho; 8 Eventos violentos ou traumáticos | equivalente (1); parcial (8) | nome do fator |
| RP02 | Sobrecarga de trabalho | 10 Excesso de demandas no trabalho (sobrecarga) | equivalente | nome |
| RP03 | Metas excessivas e pressão por resultados | 10 | parcial | julgamento nosso (o guia não tem item próprio) |
| RP04 | Jornadas exaustivas | 10 | parcial | exemplo prático do guia, p. 14 (horas extras frequentes como sobrecarga) |
| RP05 | Falta de autonomia no trabalho | 6 Baixo controle no trabalho/Falta de autonomia | equivalente | nome |
| RP06 | Falta de apoio da liderança | 5 Falta de suporte/apoio no trabalho | parcial | nome (o guia não restringe à liderança) |
| RP07 | Conflitos e deterioração das relações interpessoais | 11 Maus relacionamentos no local de trabalho | equivalente | nome |
| RP08 | Falta de clareza de papéis e responsabilidades | 3 Baixa clareza de papel/função | equivalente | nome |
| RP09 | Falta de reconhecimento e recompensa | 4 Baixas recompensas e reconhecimento | equivalente | nome |
| RP10 | Injustiça organizacional | 7 Baixa justiça organizacional | equivalente | nome |
| RP11 | Discriminação | 7; 1 | parcial | julgamento nosso, a validar |
| RP12 | Isolamento e exclusão social | 13 Trabalho remoto e isolado; 11 | parcial | julgamento nosso, a validar |
| RP13 | Insegurança relacionada ao trabalho | 2 Má gestão de mudanças organizacionais | parcial | julgamento nosso; o guia não tem item de insegurança no emprego |
| RP14 | Gestão inadequada de mudanças organizacionais | 2 | equivalente | nome |
| RP15 | Falhas na comunicação organizacional | 12 Trabalho em condições de difícil comunicação | parcial | só nome parecido; a definição do item 12 não foi conferida no guia |

Fatores do guia sem código interno próprio:
- **9 Baixa demanda no trabalho (subcarga):** nenhum código. Limitação aceita: a IA não aponta subcarga, e o relatório NR-1 deve mostrar o item como "sem indício registrado pela plataforma". Cobrir exige um RP16 numa nova revisão da tabela.
- **8 Eventos violentos ou traumáticos:** parcial em RP01. O resto (acidente grave, morte, assalto) é sinal de risco (`evento_traumatico`), que retém o caso, e não fator mostrado à empresa.
- **13 Trabalho remoto e isolado:** parcial em RP12.

Instruções da IA (`rp-2026-11-29.2`): lista de 15 códigos; regra curta para separar fatores próximos (volume → RP02; metas e cobrança → RP03; horário e horas extras → RP04; tratamento desigual por característica pessoal → RP11; injustiça sem esse motivo → RP10); categoria de risco `evento_traumatico`.

## Risco imediato (decidido e implementado) e outros campos (proposta)

**Decisão do responsável (2026-11-29):** pergunta curta de sim/não no formulário, "Existe risco imediato à sua segurança ou à de alguém?". Com "sim", o caso nunca vai automático e o trabalhador vê os canais de emergência.

Como ficou no banco (mesma migration, sem mudar `create_complaint`, que é do fluxo do Back):
- coluna `complaints.immediate_risk boolean`, nula nos casos existentes;
- o trabalhador grava a resposta com `set_complaint_immediate_risk(p_id, p_risk)` logo depois de `create_complaint`. A função é idempotente, só aceita o dono do caso, e "não" pode virar "sim", mas "sim" nunca volta a "não" por ela;
- **só "não" explícito libera a triagem automática.** Com "sim", nada vai à OpenAI: o trabalho pendente é descartado e uma decisão `kept_high_risk` (sem chamada, `job_id` nulo, sinal `risk_immediate`) é auditada, com o caso no topo de `ops_ai_queue`. Sem resposta, o caso espera até 15 minutos sem ir à IA e depois fica com a equipe (`kept_flagged`, sinal `no_risk_answer`). Na prática, front antigo = nada automático;
- a resposta da empresa num caso com "sim" nunca sai sozinha;
- se a resposta mudar de "não" para "sim" durante a classificação, o banco confere de novo ao aplicar e segura.

**Alerta à equipe (pedido do Gestor em 2026-11-29; implementado pelo Back na migration `20261129200000`, lote 10, commit 1ff7a29, com teste tx aprovado sobre a 20261129180000; não aplicado):** e-mail interno a cada pessoa de `private.platform_admins` quando o trabalhador marca "sim", só com o protocolo e "risco imediato marcado", sem texto do relato, empresa ou identidade. Depende da fila de avisos e da `send-notifications` (ADR-0020), que são do Back, por isso fica fora do lote 9, que não muda. Desenho proposto, num lote do Back depois do 9:
- tipo `team_alert` na fila, motivo `immediate_risk`, com `complaint_id`;
- gatilho `AFTER UPDATE OF immediate_risk` em `complaints`;
- `notification_claim` com `p_include_team_alerts` (padrão false) e a coluna `protocol`;
- `send-notifications` v4 com o texto fixo.
Chega em até ~5 minutos (Cron atual). Até lá, a equipe só vê o caso no topo da fila da Operação. Ressalva: e-mail à noite também pode não ser lido. Cobertura fora do expediente é decisão do responsável (SLA).

Continuam como **proposta** (nada mexido): gravar as respostas que o assistente já pergunta na etapa "Seu contexto" e hoje não grava (PROJECT_MEMORY de 2026-10-30):

| Campo | Pergunta (já existe na tela) | Valores | Para que serve |
|---|---|---|---|
| `employment_link` | Qual é sua relação atual com a empresa? | trabalha atualmente, trabalhou anteriormente, prestador ou terceirizado, outro | contexto para a IA e para a empresa; ex-empregado tem outro risco de retaliação |
| `link_duration` | Há quanto tempo você tem ou teve vínculo? | as 5 faixas atuais | contexto; nada identificável sozinho |

Gravar esses dois é persistência de dado pessoal nova: exige decisão do responsável e uma linha no aviso de privacidade.

## O que muda nas outras decisões

| Decisão | Antes | Agora (com a chave em `on`) |
|---|---|---|
| ADR-0010 | Toda liberação à empresa é humana | A liberação pode ser automática, sob D3 e as salvaguardas; a equipe continua podendo liberar à mão, e o que a IA segura fica na fila dela |
| ADR-0013 | Toda resposta é revisada pela equipe, que escreve a descrição | A resposta adequada sai sozinha, com descrição escrita pela IA (`summary_source = 'ai'`); a reprovada continua na revisão humana; devolver continua humano |
| ADR-0025 | IA só assistiva, só na versão compartilhável, sem classificar risco e sem decidir | A IA classifica fatores e risco, e o banco libera com base nisso. A ADR-0025 (sugestão de reescrita ao trabalhador) segue proposta e não foi implementada |
| ADR-0027 | "Qualquer envio automático exige reintroduzir uma retenção antes" | A retenção é a desta ADR |
| `AGENTS.md` | "Não introduzir IA ... sem tarefa e decisão registradas"; "Nunca enviar relatos ... a terceiros sem avaliação de privacidade, base legal e controles documentados"; "Casos de alto risco não geram contato externo automático" | As duas primeiras valem com esta ADR e a TASK-0046 registradas, mas **a avaliação de privacidade e a base legal continuam pendentes** (abaixo). A terceira continua valendo: risco alto nunca sai sozinho |

## Termos e aviso de privacidade (indicação; não editado, coordenar antes de publicar)

Em `src/content/legal/aviso-de-privacidade.md`:
- "Para que usamos os dados": incluir a classificação automática do texto da manifestação em fatores de risco psicossociais e a conferência automática da resposta da empresa.
- "O que a empresa vê" (linha 57): hoje diz "Depois que a equipe libera". Com `on`, a liberação pode ser automática. Incluir que a empresa vê os fatores apontados como indícios a verificar.
- "Como protegemos os dados" (linha 67): hoje promete "liberação pela equipe" e "revisão da resposta da empresa". Reescrever: liberação e conferência podem ser automáticas, com retenção para a equipe nos casos de risco ou dúvida.
- "Com quem compartilhamos" (linha 77): incluir a OpenAI como operadora, que recebe o texto da manifestação e da resposta para classificar e conferir, sem os dados de cadastro.
- "Transferência internacional" (linha 82): incluir a OpenAI (EUA) e o mecanismo do art. 33 da LGPD que o jurídico indicar.
- "Que dados coletamos": incluir a resposta à pergunta de risco imediato (sim/não), usada para reter o caso com a equipe.
- "Seus direitos" (linha 100): o direito de revisão de decisão automatizada (art. 20) passa a ter objeto real. Indicar o canal e que a equipe revisa a pedido.

Em `src/content/legal/termos-de-uso.md`:
- Linhas 32 e 34 ("A equipe da plataforma libera"; "A equipe revisa a resposta"): reescrever para liberação e conferência automáticas, com casos retidos pela equipe.
- Linha 65 ("A liberação pela equipe não é uma revisão do texto nem uma apuração dos fatos"): estender à classificação automática ("os fatores apontados são indícios a verificar, não conclusão nem diagnóstico").

Textos das telas que deixam de ser verdade com a chave em `on` (achado do Front em 2026-11-29; **reescrever antes de ligar `on`**, com o jurídico quando for texto auditado):
- `src/portals/complaint-wizard.tsx:190` e `src/app/main.js:169` e `:267` (legado), aviso da etapa 3, frase auditada pelo jurídico (B1): "Nenhum contato com a empresa é feito de forma automática.". Com `on`, a manifestação pode ser liberada à empresa sem operador. O Front não mexeu, por ser texto auditado;
- `src/portals/complaint-wizard.tsx:179` (aviso depois do envio) e `:239` (etapa final): "A equipe confere e libera para a empresa.";
- `src/landing-site/pages/inicio.tsx:18` e `:86`: "equipe confere antes de liberar" e "equipe confere e libera".
**Decisão do responsável (2026-11-29):** os textos acompanham a chave. Em `on`, aparecem os textos novos; em `off` e `assist`, ficam os de hoje. O site lê o modo por `ai_automation_mode()`, pública (anon e authenticated), que devolve só `'off'`, `'assist'` ou `'on'`. Se ela falhar ou não existir, o Front usa os textos de hoje. Os textos novos continuam dependendo de aprovação.
Textos novos para `on`, **em revisão jurídica** (propostos pelo Gestor e pelo Front em 2026-11-29; só aparecem com a chave em `on`):
- fluxo (no lugar de "A equipe confere e libera para a empresa."): "Uma análise automática confere o texto e libera para a empresa. Casos de risco ficam com a equipe.";
- aviso de risco da etapa 3, só a última frase (no lugar de "Nenhum contato com a empresa é feito de forma automática."): "Se você indicar risco imediato, sua manifestação não vai automaticamente à empresa: nossa equipe analisa antes."
Nota técnica para a revisão: além de risco, também ficam com a equipe os casos com dúvida da IA (baixa confiança, fora do escopo, dado pessoal no texto) e os casos em que a IA falha. O primeiro texto não promete o contrário, mas o jurídico pode querer dizer "Casos de risco ou de dúvida ficam com a equipe.".
Sugestão de direção, para o jurídico: "Casos com sinal de risco ou dúvida ficam com a equipe antes de qualquer envio à empresa; os demais podem ser liberados após triagem automática." Em `off` e `assist`, os textos atuais continuam verdadeiros.

## Riscos aceitos (pelo responsável, ao decidir a automação)

| Risco | Consequência | O que reduz |
|---|---|---|
| Dado sensível (saúde, art. 11 da LGPD) e nomes de terceiros enviados a operador nos EUA, sem DPA assinado, sem base legal definida e sem aviso publicado | Tratamento irregular; exposição a sanção e a incidente | `store: false`; nada de cadastro sai; logs sem texto. **Pendente:** base legal, DPA/termos da OpenAI, avaliação da retenção do lado da OpenAI e aviso publicado. Recomendo não ligar `on` com relatos reais antes disso |
| Falso negativo de risco alto | Caso grave liberado à empresa sem a equipe ver | Fontes de risco independentes (modelo, categorias de risco inclusive `evento_traumatico`, sinais locais, risco imediato do trabalhador); "na dúvida, marque true" nas instruções. Desde 2026-11-29 nenhum código RP retém sozinho: assédio moral sem violência física nem assédio sexual pode sair automaticamente |
| Classificação errada mostrada à empresa | Empresa age sobre indício errado | Linguagem de indício; a empresa não vê risco, motivo nem confiança |
| Injeção de instrução no relato ou na resposta | Liberar o que deveria ficar | O texto vai cercado e declarado como dado; o banco revalida; sinais locais independem do modelo |
| Descrição da IA distorce a resposta da empresa | Trabalhador lê algo que a empresa não disse | 3B da ADR-0013 continua: o trabalhador lê a descrição e, abaixo, a resposta original; `summary_source = 'ai'` para o Front marcar "descrição automática" |
| Disponibilidade e custo da OpenAI | Fila parada ou gasto inesperado | Falha = caso na fila da equipe; limite de gasto no painel da OpenAI; chave `off` |
| Viés e erro sem avaliação prévia | Qualidade desconhecida no piloto | Começar em `assist`; ADR-0025 D8 (avaliação com casos fictícios) não foi feita |

## Custo estimado (prompts de `rp-2026-11-29.1`)

Na `rp-2026-11-29.2` a instrução da classificação cresceu cerca de 450 caracteres (15 códigos, regra de desempate e uma categoria a mais): ~100 a 150 tokens a mais por classificação, menos de US$ 0,0003 por chamada. A tabela abaixo não foi refeita.

- **Preço** (informado pelo Gestor como oficial; não conferido nesta sessão): US$ 2,00 por milhão de tokens de entrada, US$ 0,50 com cache e US$ 8,00 por milhão de saída.
- **Contagem:** não havia tokenizador instalado (instalar exigia download). Medi em caracteres e converti com uma faixa de 3,0 a 4,5 caracteres por token, que é uma suposição. O número real fica gravado a cada chamada em `ai_decisions` (`input_tokens`, `cached_input_tokens`, `output_tokens`); depois das primeiras chamadas, a conta abaixo deve ser refeita com ele.

| Parte | Caracteres | Tokens (faixa) |
|---|---|---|
| Instrução da classificação | 3.445 | 770 a 1.150 |
| Esquema da classificação | 913 | 200 a 300 |
| Relato típico (1.500 caracteres) / máximo (5.000) | 1.500 / 5.000 | 330 a 500 / 1.110 a 1.670 |
| Saída da classificação, 3 fatores / teto | ~1.600 / — | 360 a 540 / 1.200 (`max_output_tokens`) |
| Instrução da conferência | 1.719 | 380 a 570 |
| Esquema da conferência | 439 | 100 a 150 |
| Resposta da empresa típica (1.000) / máxima (5.000) | 1.000 / 5.000 | 220 a 330 / 1.110 a 1.670 |
| Saída da conferência | ~530 | 120 a 180 |

| Chamada | Entrada | Saída | Custo por chamada |
|---|---|---|---|
| Classificação típica | 1.320 a 1.970 | 360 a 540 | US$ 0,0055 a 0,0083 |
| Classificação no pior caso (5.000 caracteres e teto de saída) | ~3.140 | 1.200 | ~US$ 0,016 |
| Conferência típica | 1.030 a 1.550 | 120 a 180 | US$ 0,0030 a 0,0045 |
| Conferência no pior caso | ~4.050 | ~300 | ~US$ 0,011 |

- **Por manifestação com uma resposta:** cerca de US$ 0,009 a 0,013 no caso típico e até ~US$ 0,027 no pior caso. Mil casos: cerca de US$ 9 a 13.
- **Cache:** só vale com prefixo idêntico de 1.024 tokens ou mais. A instrução e o esquema da classificação ficam perto desse limite e a da conferência abaixo dele, então a conta não supõe cache. Se o cache pegar na classificação, a economia é de até ~US$ 0,0017 por chamada.
- **Supabase:** cron a cada minuto = ~43 mil invocações por mês, dentro das 500 mil do Free.

## Contrato para o Front

- **Operação:**
  - `ops_ai_settings()` → `automation`, `min_confidence`, `updated_at`;
  - `ops_set_ai_automation(p_state, p_reason, p_min_confidence default null)`, com `p_state` em `off`, `assist` ou `on` e motivo de 10 a 500 caracteres;
  - `ops_ai_automation_log()` → trilha da chave;
  - `ops_ai_queue()` → o que a IA deixou para a equipe: `kind` (`classify_complaint`|`check_response`), `complaint_id`, `response_id`, `protocol`, `outcome`, `priority`, `high_risk`, `risk_categories`, `issue_codes`, `confidence`, `error_code`, `decided_at`, com risco alto e prioridade alta no topo;
  - `ops_ai_triage(p_complaint)` → histórico das classificações do caso, com `factors` (`code`, `name`, `reported_situation`, `to_verify`) e `high_risk_reason`;
  - `ops_ai_response_check(p_response)` → conferência da resposta, com `suggested_summary`, que a equipe pode reaproveitar ao liberar à mão.
- **Desfechos (`outcome`):** `released`, `kept_high_risk`, `kept_low_confidence`, `kept_out_of_scope`, `kept_flagged`, `kept_assist`, `kept_switched_off`, `superseded`, `error`. Rótulos sugeridos: "Liberada pela IA", "Retida: possível risco alto", "Retida: baixa confiança", "Retida: fora do escopo", "Retida: ponto de atenção", "Sugestão (modo assistido)", "IA desligada", "Decidida pela equipe", "Falha da IA".
- **Empresa:** `get_complaint_rp_factors(p_id)` → `code`, `name`, `reported_situation`, `to_verify`, `classified_at` e, a partir do lote 11, `mte_factors` (nomes dos fatores do Guia MTE 2025 ligados ao código, o equivalente antes do parcial). Só depois da liberação. Título (decisão do responsável, 2026-11-29): "Indícios a verificar (fatores de risco psicossociais, com referência ao Guia MTE 2025)", com o fator do guia abaixo de cada código. Sem risco, prioridade ou confiança.
- **Trabalhador, risco imediato (formulário):**
  - uma pergunta só, obrigatória e sem resposta pré-marcada: "Existe risco imediato à sua segurança ou à de alguém?". Ela substitui a pergunta parecida que já existia na etapa 3 do assistente ("Por que você veio até aqui"), que não era gravada, e **fica na etapa 3**, para quem está em perigo ver os canais antes de escrever o relato (combinado com o Front em 2026-11-29);
  - opções: "Sim", "Não" e "Não tenho certeza". **"Não tenho certeza" é gravado como "sim"** (`true`) e também mostra os canais: na dúvida, o caso fica com a equipe. Texto final com o responsável;
  - ao marcar "sim", mostrar na hora, antes do envio, os canais de emergência (texto final com o responsável; sugestão: CVV 188, SAMU 192, Polícia Militar 190, Central de Atendimento à Mulher 180) e o aviso "Sua manifestação será vista pela equipe antes de qualquer envio à empresa.";
  - depois de `create_complaint` dar certo, chamar `set_complaint_immediate_risk(id, true|false)`. Se essa chamada falhar, o caso já está salvo e fica com a equipe (sem resposta = nada automático): mostrar "Manifestação enviada" e tentar de novo uma vez; não refazer o envio. Se a função não existir (`PGRST202`, banco sem o lote 9), ignorar;
  - no detalhe do caso, o trabalhador pode marcar "sim" depois (botão "Estou em risco agora"), que chama a mesma função com `true`;
  - `complaints.immediate_risk` vem na leitura que o trabalhador já faz da tabela.
- **Operação, risco imediato:** `ops_ai_queue()` devolve `immediate_risk` e `local_flags` e põe esses casos no topo. Rótulo sugerido: "Risco imediato informado pelo trabalhador". `local_flags` `no_risk_answer` = "Sem resposta sobre risco imediato".
- **Trabalhador, resposta:** `company_responses.summary_source` (`team`|`ai`). Com `ai`, mostrar "Descrição gerada automaticamente" acima da descrição; a resposta original continua abaixo (3B).
- **Eventos novos na linha do tempo:** "Liberada para a empresa após triagem automática." e "Resposta da empresa conferida automaticamente e liberada ao trabalhador.". A empresa vê o primeiro.

## Rollback

- Rápido, sem deploy: chave em `off` (`02_chave_da_ia.sql` ou `ops_set_ai_automation`). Os casos pendentes voltam à fila normal da equipe.
- Completo: `cron.unschedule('ai-triage')`, exportar a trilha e rodar `supabase/tests/rollback/20261129210000_rollback.sql` (se o lote 11 estiver aplicado) e depois `supabase/tests/rollback/20261129180000_rollback.sql`; revogar a chave na OpenAI.
- Só a tabela RP (lote 11): `supabase/tests/rollback/20261129210000_rollback.sql`, com a chave em `off` e a `ai-triage` de volta em `rp-2026-11-29.1`. Recusa rodar se já houver classificação com os códigos novos.
- O que não volta: o que já foi liberado à empresa ou ao trabalhador.

## Decisões do responsável (2026-11-29, repassadas pelo Gestor)

- Numeração RP: a do Guia MTE 2025; os relatórios-exemplo da Michele são renumerados (RP10, RP04 e RP07). **Substituída no mesmo dia** pela tabela interna de 15 códigos ligada ao guia (seção "Tabela de fatores RP"); os relatórios-exemplo não precisam mais de renumeração.
- Trava de risco (2026-11-29, com a tabela nova): sai a regra pelo código RP08; entra a categoria `evento_traumatico` e a retenção por qualquer categoria apontada. RP01 sozinho não retém.
- `immediate_risk`: sim, implementado como descrito acima.
- Base legal e DPA com a OpenAI: **pendência do responsável e do jurídico.** Não bloqueia o código.
- Ordem de publicação: os lotes 7 e 8 do Back sobem e são aplicados primeiro; este é o **lote 9**. O teste tx só é pedido ao responsável depois do aviso do Gestor.

## Decisões que ainda dependem do responsável

1. Gravar `employment_link` e `link_duration` (proposta acima).
2. Ameaça de demissão, sozinha, **não** está como risco alto (as instruções dizem isso). Confirmar ou mudar.
3. Ligar em `assist` antes de `on`, e por quanto tempo; `min_confidence` (0,70).
4. Base legal, DPA e retenção da OpenAI, e a publicação dos termos e do aviso, antes de relatos reais em `on`.
5. Validar as ligações marcadas "julgamento nosso" (RP03, RP11, RP12, RP13) e conferir a definição do item 12 do guia para o RP15. Decidir se a subcarga ganha código (RP16).
6. Cobertura fora do expediente para casos com risco imediato (o alerta por e-mail está proposto ao Back; quem lê e em quanto tempo é SLA).
