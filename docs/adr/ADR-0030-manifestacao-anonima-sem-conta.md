# ADR-0030: manifestação anônima, sem conta, acompanhada por protocolo e chave

- **Status:** aceita em 2026-11-29. O responsável aprovou as 6 decisões abaixo por escrito, na sessão do Back. Banco aplicado em produção em 2026-11-29 (lote 12, 20261129220000). Ainda faltam o secret `ANON_IP_SECRET`, o deploy da Edge Function `anon-complaint`, as telas do front e o texto jurídico. A opção anônima continua desligada no site.
- **Contexto de decisão:**
  - A revisão da Michele, aceita pelo responsável em 2026-11-29, define duas modalidades no site: sigilosa e anônima. O texto da anônima já existe em `src/domain/report-modes.ts`, atrás de `anonymousReportEnabled = false`.
  - Em 2026-11-29 o responsável pediu o desenho para validar antes de implementar.
- **Relaciona-se com:**
  - ADR-0010 (revisão humana);
  - ADR-0027 (envio direto);
  - ADR-0028 (pesquisa);
  - ADR-0029 (IA);
  - R-004 (reidentificação pelo conteúdo).

## Problema

Hoje toda manifestação nasce de uma conta de trabalhador, com nome, CPF, e-mail e endereço. A identidade fica só na plataforma e nunca vai para a empresa. Isso é a manifestação **sigilosa**.

A **anônima** promete outra coisa: que o trabalhador não fornece nada que permita à plataforma ou à empresa identificá-lo. Para cumprir isso, ela não pode passar por cadastro, CPF ou e-mail.

## Decisão proposta

### 1. Modelo de dados

| Mudança | Detalhe |
|---|---|
| `complaints.worker_id` passa a aceitar nulo | Nova coluna `mode` (`'confidential'` ou `'anonymous'`), com um check que amarra os dois: a sigilosa tem `worker_id`; a anônima não tem |
| Tabela nova `private.anonymous_access` | `complaint_id` (PK), `key_hash` (SHA-256 da chave) e `last_access_on` (só a **data**, sem hora). Sem IP, sem user agent, sem e-mail. Ver "Ajustes na implementação" |
| Tabela nova `private.anonymous_rate` | Contador por janela de 1 hora contra envio em massa. Guarda só um HMAC truncado do IP, com segredo que muda a cada dia, e é apagada em 48 h. Detalhes no item 4 |
| Restante sem mudança | Original e versão compartilhável continuam separados (`complaint_originals` e `complaint_shared_versions`). Linha do tempo, revisão, resposta da empresa, avaliação e pesquisa ficam iguais |

**Chave de acompanhamento:**
- 20 caracteres em base32 sem letras ambíguas, cerca de 100 bits de entropia;
- gerada no banco e mostrada **uma única vez**;
- só o hash fica guardado;
- sem a chave, ninguém recupera o caso, nem a equipe: é a contrapartida do anonimato.

### 2. Funções (todas `security definer`; o site chama como `anon`, sem sessão)

| Função | O que faz |
|---|---|
| `anon_create_complaint(p jsonb)` | Igual a `create_complaint`, sem trabalhador. Devolve `protocol` e `key` uma vez. Recusa com o piloto pausado e acima da cota |
| `anon_get_complaint(protocol, key)` | Linha do tempo do próprio caso, a mesma que o trabalhador vê hoje. A mensagem de erro é a mesma para protocolo inexistente, protocolo de manifestação sigilosa e chave errada |
| `anon_share / anon_close / anon_rate_response(protocol, key, ...)` | As mesmas ações do trabalhador com conta: enviar a versão compartilhável, encerrar e avaliar a resposta |
| `anon_set_immediate_risk(protocol, key)` | Marca risco imediato. O alerta à equipe da migration 20261129200000 continua igual |
| `anon_submit_survey(protocol, key, answers)` | A pesquisa da ADR-0028 continua desvinculada. O indicador "já respondeu" segue por manifestação |

Funções de hoje que precisam de ajuste para `worker_id` nulo:
- o gatilho de `worker_update` na fila de avisos não gera aviso, porque não há e-mail;
- a Operação ganha `ops_complaint_is_anonymous(id)`; as funções da Operação de hoje não mostram dados do trabalhador, então não mudam;
- `my_*` e `owns_complaint` não mudam, porque a anônima não tem dono com conta;
- a RLS das tabelas não muda: o caso anônimo só é lido pelas funções `anon_*`, com protocolo e chave.

### 3. O que a empresa vê

**Exatamente o que vê hoje:** categoria, período, recorrência, a versão compartilhável revisada e a linha do tempo da empresa. Ela não vê o relato original, a identidade (que nem existe aqui) nem o modo do caso.

**Pergunta para o responsável:** a empresa deve saber que o caso é anônimo? Proponho que **não**, por dois motivos:
- não há o que esconder a mais, porque a sigilosa já não mostra a identidade;
- o rótulo "anônima" pode levar a empresa a dar menos peso ao caso, ou a tentar descobrir quem escreveu.

### 4. Abuso e relato falso

Sem conta, o custo de enviar relato falso ou em massa contra uma empresa cai muito. Controles propostos:

1. **Revisão humana sempre.** Caso anônimo nunca é liberado pela IA, mesmo com a chave da ADR-0029 em `on`: vai para a fila da equipe. Isso exige uma revisão da ADR-0029.
2. **Cota:** por empresa, no máximo N anônimas abertas por dia (proposta: 5); acima disso, o envio é recusado com mensagem neutra. Há também um teto geral por hora.
3. **Envio em massa:** passa por uma Edge Function `anon-complaint`, que limita por IP. O IP vira um HMAC com segredo diário, guardado 48 h e nunca junto do caso.
   - **Alternativa:** um captcha, como o Cloudflare Turnstile. Ele é mais eficaz, mas é um serviço externo novo e precisa de decisão e de aviso de privacidade. Proponho começar sem ele e ligar se houver abuso.
4. **Ranking e métricas:** a anônima só conta depois de liberada pela equipe, como a sigilosa. Proponho que fique fora do ranking público no piloto, porque é a parte mais exposta a manipulação.

### 5. O que o trabalhador perde ao escolher a anônima

Isto precisa estar escrito na tela antes do envio:
- **sem aviso por e-mail:** precisa voltar ao site e consultar com protocolo e chave;
- **sem recuperação:** perdeu a chave, perdeu o acesso ao caso;
- **sem contato da equipe:** em risco imediato, a equipe recebe o alerta, mas não tem como falar com a pessoa. A tela precisa mostrar CVV 188, SAMU 192 e 190 antes do envio, e isso é mais importante aqui do que na sigilosa;
- **o conteúdo ainda pode identificar:** o relato pode citar fatos, datas e pessoas que a empresa reconhece (R-004). A plataforma não prometerá anonimato absoluto (PRODUCT_PRINCIPLES).

### 6. Ponto jurídico (para o Gabriel e a Michele)

O texto atual diz que o trabalhador "realiza sua manifestação sem fornecer informações que permitam" identificá-lo. Isso é verdade sobre o que ele **fornece**. Mesmo assim, a infraestrutura registra o IP de toda requisição nos logs do Supabase e do provedor de hospedagem, por um prazo que não controlamos totalmente. Também há o HMAC de IP por 48 h do item 4.

O texto não deve sugerir que a plataforma é tecnicamente incapaz de identificar ninguém. Proposta de acréscimo, a validar com o jurídico: "Registros técnicos de acesso, como o endereço IP, podem ser mantidos pelos provedores de infraestrutura pelo prazo legal."

## Ajustes na implementação (2026-11-29, Back)

- **Chave com SHA-256, sem bloqueio por tentativas.** A chave tem cerca de 99 bits aleatórios, então adivinhar não é viável nem com muitas tentativas por segundo. O desenho pedia bcrypt e bloqueio de 1 hora depois de 5 erros. Os dois foram retirados porque criavam riscos novos:
  - o bloqueio deixaria quem conhece o protocolo (a empresa vê o protocolo) trancar o trabalhador fora do próprio caso;
  - o bloqueio, aparecendo só em protocolo anônimo, revelaria o modo do caso;
  - o bcrypt a cada consulta abriria caminho para sobrecarregar o banco.
- **Estatísticas de resposta:** a anônima fica fora de `private.company_response_stats`. Ela some do ranking público e também dos números de responsividade que a própria empresa vê.
- **Respostas a caso anônimo também não vão para a IA**, além do próprio caso.
- **Contatos indicados não aparecem no acompanhamento anônimo.** `anon_get_complaint` não traz os contatos da empresa indicados pelo trabalhador (e-mail e telefone de terceiros), porque quem tiver protocolo e chave os veria. Na conta, a seção "Contatos que você indicou" continua igual. Mudar isso exige revisar esta ADR.
- **Limites:** 3 envios por IP por hora, 30 no total por hora e 5 por empresa por dia. Contam só os envios aceitos.
- **Envio só pela Edge Function `anon-complaint`** (service_role), que faz o HMAC do IP com o secret `ANON_IP_SECRET` e o dia. O acompanhamento e as ações (`anon_get_complaint`, `anon_share_complaint`, `anon_close_complaint`, `anon_rate_response`, `anon_set_immediate_risk`, `anon_submit_survey`) são chamados direto pelo site.
- **Migration:** `20261129220000_manifestacao_anonima.sql`, com rollback e teste tx `anonima_checks.sql`.

## Prazo (estimativa, não compromisso)

| Parte | Esforço |
|---|---|
| Back: migration, ajustes nas funções de hoje, `anon_*`, Edge Function de limite, rollback, testes tx e lote do SQL Editor | 2 a 3 dias |
| Front: envio sem conta, tela da chave (já existe como demonstração), consulta por protocolo e chave (idem) e textos do que se perde | 2 dias, em paralelo |
| Revisão da ADR-0029 (anônima nunca liberada pela IA) e textos jurídicos | depende do Gabriel e da Michele |

**No total:** 3 a 5 dias úteis de desenvolvimento até o lote ficar pronto para aplicar, mais o tempo da revisão jurídica. O maior risco ao prazo é o jurídico, não o código.

## Rollback

- Desligar `anonymousReportEnabled` no front.
- `anon_create_complaint` passa a recusar com o piloto pausado ou por uma chave própria (`private.platform_settings`).
- As anônimas já abertas continuam acompanháveis.
- O rollback da migration só é possível sem nenhum caso anônimo gravado.

## Decisões pedidas ao responsável

1. Aprovar o modelo: `worker_id` nulo com `mode`, chave com hash e sem recuperação.
2. Empresa **não** vê o modo do caso.
3. Anônima sempre com revisão humana, nunca liberada pela IA (revisão da ADR-0029).
4. Cota por empresa de 5 por dia e limite por IP sem captcha no começo.
5. Anônima fora do ranking público no piloto.
6. Levar ao jurídico o acréscimo sobre registros técnicos de acesso.
