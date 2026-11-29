# ADR-0028 — Pesquisa de ambiente de trabalho, desvinculada da manifestação e do trabalhador

- Estado: **Aceita**. O responsável aprovou o modelo em 2026-11-29, na sessão do Back ("Aprovo o modelo"). Migration `20261129140000`, ainda não aplicada.
- Data: 2026-11-29
- Origem: decisão do responsável de 2026-11-29, repassada pelo Gestor. A pesquisa é um modal opcional na etapa da manifestação. As respostas ficam ligadas **só à empresa**, sem vínculo com a manifestação nem com o usuário.
- Questionário: "Leitura do Ambiente de Trabalho - RH Escuta Ai" (Michele), com 14 itens de Nunca a Sempre (itens 13 e 14 com N/A), situação, Q15, Q16 (só para ex-trabalhador) e um comentário opcional.
- Relacionadas: ADR-0023 (empresa pré-cadastrada), ADR-0027 (envio direto), TASK-0007 (base legal e retenção)

## Contexto

O formulário promete: "Suas respostas são usadas apenas de forma agrupada, sem identificar você e sem ligação com o seu registro." A própria autora anota que essa frase só pode ficar se a plataforma realmente separar as respostas do registro. O modelo abaixo existe para tornar essa frase verdadeira no banco, e não só na tela.

## Decisões propostas

**D1. Tabela própria, sem chave para pessoa ou manifestação.** `private.workplace_survey_responses`:

| Coluna | Tipo | Regra |
|---|---|---|
| `id` | uuid | aleatório (v4) |
| `company_id` | uuid | empresa da manifestação; cadastrada ou pré-cadastrada |
| `period_month` | date | primeiro dia do mês, no horário de Brasília; **sem data e hora exatas** |
| `form_version` | text | versão do questionário (por causa das variantes de Q2 e do título) |
| `situation` | text | `active`, `former`, `undisclosed` |
| `q01` … `q12` | smallint | 1 = Nunca … 5 = Sempre; nulo = pulou |
| `q13`, `q14` | smallint | 0 = N/A, 1 a 5; nulo = pulou |
| `q15` | text | `yes`, `maybe`, `no`; nulo = pulou |
| `q16` | text | `significantly`, `partially`, `no`, `undisclosed`; só com `situation = 'former'` |
| `comment` | text | até 1.000 caracteres; nulo se vazio |
| `comment_status` | text | `pending`, `approved` ou `rejected`; nulo sem comentário |

Ficam de fora, de propósito: `user_id`, `worker_id`, `complaint_id`, `created_at` e qualquer carimbo de data e hora. A data exata, cruzada com a criação da manifestação, religaria a resposta à pessoa.

**D2. "Pesquisa respondida" fora da manifestação.** Para impedir duas respostas na mesma manifestação, há uma tabela à parte, `private.complaint_survey_answered (complaint_id primary key)`, sem nenhuma coluna da resposta. Ela não fica em `complaints`, para que nenhuma leitura da empresa sobre a manifestação, atual ou futura, alcance o indicador.

**D3. Gravação só por uma função.** `public.submit_workplace_survey(p_complaint uuid, p jsonb)`, do próprio trabalhador:
- confere que a manifestação é dele e que ainda não foi marcada como respondida;
- marca a manifestação em D2 e grava a resposta em D1, com o `company_id` da manifestação e o mês corrente;
- não grava nem devolve nenhum id que ligue as duas tabelas;
- valida faixas e tipos, e recusa Q16 para quem não é ex-trabalhador;
- todas as perguntas são opcionais, mas a resposta totalmente vazia é recusada.

Ninguém lê D1 diretamente: nem a empresa, nem o trabalhador, nem `authenticated`.

**D4. A empresa só vê agregados, com piso de 5 respostas.** `public.company_survey_summary()`, para representante verificado:
- média de 1 a 5 por dimensão, separada por `active` e `former`. O grupo `undisclosed` não aparece nem num total: com um total ao lado de ativo e ex, a empresa obteria esse grupo por subtração quando ele fosse pequeno;
- dimensões: liderança (1, 2); carga e organização (3, 4, 5); respeito e conflitos (6, 7, 8); valorização (9); confiança (10); bem-estar (11 e 12, com **12 invertido**: 6 − valor); segurança ocupacional (13, 14), mostrada à parte e não classificada como risco psicossocial;
- para cada grupo, o número de respondentes e a taxa de não resposta por item;
- grupo com menos de 5 respostas aparece como "respostas insuficientes", sem média;
- Q15 com percentuais só com 5 ou mais respostas; Q16 só para ex-trabalhadores, com o mesmo piso.

**D5. Proteção contra diferença entre leituras.** A empresa sabe quando cada manifestação foi liberada. Se o agregado mudasse a cada resposta, bastaria comparar duas leituras para descobrir as respostas de quem acabou de relatar. Decidido: publicar só **trimestres fechados** (trimestre civil, horário de Brasília), cada um com no mínimo 5 respostas por grupo e sem somar trimestres. Com isso, o trimestre em curso nunca aparece para a empresa.

**D6. Comentário só depois de revisão.**
- A equipe vê os comentários pendentes com o nome da empresa e o mês, nada mais, e aprova ou recusa.
- A empresa vê os aprovados sem data e em ordem aleatória, e só quando o grupo tiver 5 ou mais respostas.
- A revisão retira nomes e detalhes identificáveis e não edita o texto: recusa o comentário inteiro.

**D7. Retenção.** Até a decisão da TASK-0007, as respostas ficam enquanto a empresa existir. O indicador de D2 sai junto com a manifestação, quando ela for apagada. **A definir com o jurídico.**

## Riscos e limites

- **Empresa pequena:** com o piso de 5 por trimestre, muitas empresas não terão agregado publicado. É o custo de não identificar ninguém.
- **Ordem física das linhas:** a ordem de gravação em disco e os registros do banco podem, para quem administra a infraestrutura, aproximar resposta e manifestação. Nenhum perfil da aplicação tem esse acesso. Fica registrado como risco residual.
- **Viés:** quem responde logo depois de relatar tende a avaliar pior. O texto da empresa precisa dizer que o resultado não representa o clima de toda a empresa, como pede a autora.
- **Validação:** psicólogo organizacional (suficiência para os fatores psicossociais da NR-1) e jurídico (frase de confidencialidade e base legal) ainda não validaram.

## Decisões do responsável (2026-11-29, na sessão do Back)

1. Título: **"Escuta sobre o Ambiente de Trabalho"**.
2. Q2: **"Recebi apoio da liderança quando tive dificuldades no trabalho."**
3. Item 12: **inverter no cálculo** (6 − valor), mantendo o texto.
4. Publicação: **só trimestres fechados**, cada um com no mínimo 5 respostas por grupo, sem somar trimestres (D5).

Continuam a validar: a suficiência para a NR-1, com psicólogo organizacional, e a frase de confidencialidade e a base legal, com o jurídico.

## Testes previstos

Teste tx em produção, em transação desfeita:
- resposta gravada sem nenhuma chave para pessoa ou manifestação;
- segunda resposta na mesma manifestação recusada;
- outra pessoa não responde por manifestação alheia;
- a empresa não lê a tabela;
- agregado suprimido abaixo de 5;
- item 12 invertido;
- Q16 recusada para trabalhador ativo;
- comentário invisível até aprovado.

## Rollback

Migration própria e reversível. Apagar as funções e as duas tabelas apaga as respostas, que não são usadas em nenhum outro lugar.
