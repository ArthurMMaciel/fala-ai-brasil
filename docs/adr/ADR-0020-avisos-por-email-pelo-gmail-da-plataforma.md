# ADR-0020 — Avisos por e-mail pelo Gmail da plataforma

> Nota (2026-11-29): desde 2026-11-27 o produto se chama RH Escuta.Aí. Este registro mantém o nome usado na época.

- Estado: **Aceita em parte** em 2026-11-23 (ver "Revisão de 2026-11-23"): escopo das notificações por mudança de situação e teste da porta 465. Os lembretes de 7 e 15 dias (D5) continuam como proposta. **Envio ligado em produção em 2026-11-24:** fila `20261123130000` aplicada, `send-notifications` publicada e agendamento a cada 5 minutos ativo (ver "Envio ligado em 2026-11-24"). **Revisão de 2026-11-26 aceita pelo responsável em 2026-11-27** (texto por evento, aviso automático depois da aprovação, flexibilização da D7); migration `20261126130000` aplicada em produção em 2026-11-27 (lote 5, passo 02). **Revisão de 2026-12-14 aceita pelo responsável** ("Sim, pede", na sessão do Gestor): os avisos saem pelo Resend, com domínio próprio, no lugar do Gmail (ver "Revisão de 2026-12-14").
- Data: 2026-11-09
- Tarefa: [TASK-0042](../tasks/TASK-0042-avisos-por-email.md)
- Relacionadas: ADR-0010 (revisão humana), ADR-0012 (representante verificado, D7 risco e D12 marcos de 7 e 15 dias), TASK-0023 (SMTP do Gmail), TASK-0007 (base legal e retenção), parecer de plataforma (seção 2 e R4.2, fora do Git)

## Contexto
- Hoje só o Supabase Auth envia e-mail (confirmação de cadastro), pelo SMTP do Gmail. A aplicação não envia nenhum aviso. O trabalhador só descobre que a manifestação mudou de situação se entrar na plataforma, e a empresa só descobre que há caso aguardando resposta se abrir o portal.
- O responsável decidiu (2026-11-08) manter o Gmail e não contratar provedor. A meta do MVP é 30/11 e o custo precisa ser zero.
- A documentação das Edge Functions diz que conexões de saída para as portas 25 e 587 não são permitidas. A porta 465 (SMTP com TLS direto), que o Gmail aceita, não é citada. **Ela precisa ser testada no projeto antes de qualquer implementação.**
- O Gmail pessoal tem limite de 500 envios por dia; ao estourar, a conta fica bloqueada para envio de 1 a 24 horas. Se o Auth usar a mesma conta, o limite é compartilhado.
- A ADR-0012 ainda é proposta: não existem `risk_level` (D7) nem representante verificado (D2 a D6). O AGENTS.md proíbe contato externo automático em caso de alto risco.

## Decisões propostas

**D1. Conta Gmail dedicada da plataforma.** Criada pelo responsável, com verificação em duas etapas e senha de app só para SMTP. Não usar a conta pessoal: a senha de app dá acesso SMTP à caixa inteira. A senha fica nos Secrets da Edge Function, definida pelo responsável no painel, e nunca no Git, no Vault ou em log. Recomendação: o SMTP do Auth passa para a mesma conta, que vira o único remetente da plataforma.

**D2. Teste da porta 465 antes de tudo.** Uma Edge Function descartável abre TLS em `smtp.gmail.com:465`, lê a saudação `220` e encerra, sem autenticar nem enviar. É publicada e apagada pelo responsável, ou com a autorização dele. Resultado:
- 465 aberta: segue o desenho abaixo;
- 465 fechada: a alternativa sem custo é a API do Gmail por HTTPS (porta 443) com OAuth e token de atualização da conta dedicada. É mais trabalho e a credencial é mais poderosa, então volta para decisão. Até lá, envio manual pela Operação (D9).

**D3. Fila no banco (outbox), sem dado pessoal copiado.** Tabela `private.notification_outbox`, com RLS ligado, sem política e sem grant para `anon` e `authenticated`:
`id`, `kind` (`worker_update`, `company_reminder_7`, `company_reminder_15`), `worker_id` ou `company_id`, `dedupe_key` única, `status` (`pending`, `sending`, `sent`, `failed`, `suppressed`), `attempts`, `next_attempt_at`, `last_error_code` (código curto, sem texto do servidor), `sent_at`, `created_at`.
Não guarda e-mail, nome, corpo, protocolo nem conteúdo do caso. O e-mail é resolvido no momento do envio, a partir do `user_id`.

**D4. Aviso ao trabalhador, sem a situação no e-mail.** Um gatilho em `complaint_events` grava uma linha `worker_update` quando o evento não foi gerado pelo próprio trabalhador (`actor <> 'worker'`), com `dedupe_key = 'worker_update:' || event_id`. No envio, todas as linhas pendentes do mesmo trabalhador viram **um único e-mail**. O texto é fixo e não diz a situação nem a empresa (ver D7). Motivo: o e-mail pode cair numa caixa compartilhada, e "liberada para a empresa" ou "retida" já revela que existe uma manifestação.

**D5. Lembretes de 7 e 15 dias à empresa (ADR-0012 D12).** Um job diário do `pg_cron`, às 9h de Brasília, roda só SQL:
1. Acha manifestações em `shared` sem `company_responses`, contando os dias a partir do primeiro evento `shared`. Tema e categoria não entram no critério.
2. Grava cada marco uma única vez por manifestação em `private.complaint_reminder_marks (complaint_id, level)`, com chave única.
3. Agrupa os marcos novos por empresa e cria **uma linha por empresa e nível**, com `dedupe_key = kind || ':' || company_id || ':' || data`.

Destinatário e risco:
- **O lembrete automático só liga quando existirem o representante verificado e o `risk_level` da ADR-0012**. Antes disso, a linha nasce `suppressed` e aparece na Operação como tarefa manual (D9).
- Caso com risco `high` nunca gera envio automático: nasce `suppressed`, como manda a D7.
- A alternativa interina, enviar à conta dona da empresa (`company_users.role = 'owner'`), é **decisão do responsável**. O texto é genérico, mas a dona não é verificada e não há como suprimir o alto risco.

**D6. Envio pela Edge Function `send-notifications`.**
- O `pg_cron` a chama via `pg_net` a cada 5 minutos, com um segredo próprio do agendador guardado no Vault. Nunca a chave de serviço, porque o valor descriptografado fica em `net.http_request_queue` até o envio.
- Ela reserva um lote pequeno com `for update skip locked`, marca `sending`, envia e marca `sent`.
- Em caso de falha, faz nova tentativa com espera crescente (5 min, 30 min, 2 h, 6 h, 24 h). Na sexta falha (depois da espera de 24 h), a linha fica `failed` (decisão do DevOps, 2026-11-24) e aparece na Operação.
- Erro de autenticação no SMTP interrompe o lote sem gastar tentativas e gera alerta, porque é a senha revogada ou a conta bloqueada.
- **Teto diário de 300 avisos**, contados pelos `sent` do dia, deixando folga para o Auth dentro dos 500 do Gmail. O excedente fica para o dia seguinte.
- SMTP não tem chave de idempotência. Uma queda entre o envio e a marcação pode gerar uma duplicata rara. É aceitável, porque o texto é genérico.

**D7. Textos fixos, sem conteúdo do relato.** Nenhum e-mail leva relato, título, categoria, protocolo, nome da empresa, situação, datas ou quantidade de casos. O link aponta só para a página de login, sem token e sem identificador.
- Trabalhador. Assunto: "Há uma atualização na sua conta Escuta Aí Brasil". Corpo: "Olá. Há uma atualização na sua conta. Para ver, entre na plataforma: [Entrar]. Você recebe este aviso porque tem uma conta de trabalhador na Escuta Aí Brasil. Para não receber mais, desligue os avisos em Meu perfil."
- Empresa, 7 dias. Assunto: "Há manifestações aguardando resposta no portal da sua organização". Corpo genérico, com link para o portal.
- Empresa, 15 dias. Assunto: "Lembrete: manifestações aguardam resposta há mais de 15 dias". Mesmo corpo, sem tom de ameaça.

Os textos finais passam por produto e jurídico.

**D8. Opt-out do trabalhador.** Uma preferência `workers.email_updates` (padrão ligado), alterada em Meu perfil pela RPC `update_worker_profile`. Desligada, a linha nasce `suppressed`. A base legal e o padrão (ligado ou desligado) são decisão do responsável, ligada à TASK-0007.

**D9. Envio manual pela Operação, que já funciona no primeiro dia.** Uma RPC de leitura `ops_notifications_due`, só para `platform_admins`, lista as linhas `suppressed` e `failed` com o destinatário resolvido. A equipe envia o texto fixo a partir da conta da plataforma e marca `sent_manual`, com autor e data. Cobre o período até a porta 465 ser testada e até a ADR-0012 ficar pronta.

**D10. Observabilidade e retenção.**
- Os logs da função trazem só o `id` da linha, o `kind` e o resultado, sem e-mail nem conteúdo.
- A Operação mostra, por status, o total de pendentes, enviados no dia e falhas.
- Linhas `sent` e `suppressed` são apagadas 90 dias depois por um job do `pg_cron`. O prazo é proposta, a definir na TASK-0007.

### Parte de dados da revisão de 2026-11-23 (Back): fila adiantada

Decisão do responsável ("Aprovo", repassado pelo Gestor):
- **Destinatários:** os avisos vão só para contas da plataforma, o trabalhador dono do relato e os usuários verificados da empresa.
- **Texto:** genérico (D7).
- **Sem contato externo automático:** e-mail fora da plataforma não recebe aviso automático. O aviso à empresa não cadastrada continua manual (ADR-0023).

O que foi feito, em `supabase/pending/20261123130000_fila_de_avisos_da_plataforma.sql`, não aplicado:
- **A fila:** `private.notification_outbox`, sem e-mail, nome, texto, protocolo, empresa ou categoria, só tipo, destinatário por id e chave de deduplicação.
- **O gatilho em `complaint_events`:**
  - `worker_update`: um por evento que não foi feito pelo próprio trabalhador;
  - `company_update`: só nos eventos visíveis à empresa do item 1 da revisão abaixo: liberação, devolução da resposta (gatilho em `company_responses`, porque a devolução não gera evento) e encerramento pelo trabalhador.
- **Destinatário resolvido no envio:** empresa sem usuário verificado vira `suppressed` no envio.
- **Teste:** `supabase/tests/tx/avisos_checks.sql`.

O que não foi feito:
- **A função de envio (D6):** depende do teste da porta 465 (D2), que o DevOps prepara para 2026-11-24. Até ela existir, a fila só acumula linhas `pending` e nada é enviado.
- **Lembretes de 7 e 15 dias (D5) e opt-out do trabalhador (D8):** ficam para depois.
- **Retenção (D10):** proposta de 90 dias para `sent` e `suppressed`, a cargo da rotina de envio.
- **Ordem de aplicação:** a fila pode ser aplicada antes da função, porque só acumula. Recomendo aplicar junto com a função, para a fila não crescer sem consumo.

### Função de envio e opt-out (Back, 2026-11-24, depois do teste da 465)

A porta 465 abriu no teste de 2026-11-24 (`{"tls":true,"code":"220","open":true}`), e a `smtp-probe` foi apagada. O que foi escrito, sem deploy e sem nada aplicado:

- **`supabase/functions/send-notifications`:**
  - chamada pelo Cron com `x-cron-secret`, comparado em tempo constante com `NOTIFY_CRON_SECRET`, sem JWT;
  - cliente SMTP próprio, sem dependência, em TLS na porta 465, com `GMAIL_USER` e `GMAIL_APP_PASSWORD`;
  - um e-mail por destinatário por rodada, com texto fixo e link em texto para https://fala-ai-brasil.vercel.app;
  - teto de 300 por dia;
  - erro de autenticação SMTP para o lote sem gastar tentativa;
  - logs só com id, tipo, resultado e tempo;
  - testes com SMTP simulado em `scripts/test-send-notifications.mjs`.
- **Na migration `20261123130000` (fila):**
  - `notification_claim(p_limit)` reserva com `for update skip locked`, resolve os e-mails na hora (trabalhador e vínculos `verified`), aplica o teto do dia (de Brasília), devolve a `pending` a reserva parada há mais de 30 minutos e apaga `sent` e `suppressed` com mais de 90 dias;
  - `notification_mark(p_id, p_result, p_error_code, p_messages)` grava o resultado. Novas tentativas em 5 min, 30 min, 2 h, 6 h e 24 h; na falha seguinte, a 6ª, a linha fica `failed`. Decisão do DevOps na revisão de 2026-11-24, já refletida na D6.
- **Opt-out do trabalhador (D8), no mínimo:**
  - coluna `workers.email_updates` (padrão ligado);
  - `set_worker_email_updates(p_enabled)` e `my_email_updates()` para Meu perfil;
  - com os avisos desligados, a linha nasce `suppressed`.

  A base legal e o padrão continuam com o responsável e o advogado (pendência 5).
- **Revisão do DevOps (2026-11-24), aplicada:**
  - o e-mail não traz mais a frase "Nenhuma informação foi enviada a terceiros", que era promessa de proteção e não exata, porque o e-mail passa pelo Gmail; fica "Por segurança, este e-mail não traz detalhes.";
  - orçamento de tempo de cerca de 20 s por rodada, lote de 20 e timeout de 30 s no Cron;
  - 421 e códigos estendidos de cota (4.7.x, 5.4.5) param o lote sem gastar tentativa (`smtp_421`, `smtp_quota`), como o `smtp_auth`;
  - prazo de operação com timer limpo e conexão fechada no estouro;
  - cabeçalho `Auto-Submitted: auto-generated`;
  - `ops_notification_stats()`, só para a equipe, com as contagens da fila para a Operação.
- **SQL Editor, lote 4:** extensões, fila, e o agendamento (`cron.schedule` com `net.http_post`, lendo `project_url` e `notify_cron_secret` do Vault pelo nome), mais conferências e o desligamento (`cron.unschedule`).

### Envio ligado em 2026-11-24

Feito pelo responsável em produção (lote 4 do SQL Editor e runbook EMAIL_NOTIFICATIONS):
- **Lote 4:** passo 00 (extensões `pg_cron`, `pg_net` e Vault) conferido; passo 01 (fila `20261123130000`) aplicado e conferido.
- **Secrets da função, pelo painel:**
  - `GMAIL_USER`;
  - `GMAIL_APP_PASSWORD`, uma senha de app **nova e só para as notificações**, separada da do SMTP do Auth;
  - `NOTIFY_CRON_SECRET`.

  Segredos no Vault, pela tela: `project_url` e `notify_cron_secret`.
- **`send-notifications` publicada** com `--no-verify-jwt`. POST sem segredo responde 401.
- **Passo 02 (agendar) rodado.** A conferência deu tudo verdadeiro: job ativo a cada 5 minutos, rodada `succeeded` às 03:10 UTC e resposta 200.
- **Conferido em leitura pelo Back:** `*/5 * * * *` ativo, 2 rodadas com sucesso e nenhuma com erro, 2 respostas 200 em `net._http_response` e fila vazia.
- **Desligar já:** `supabase/sql-editor/lote4/02_desligar_envio.sql` (`cron.unschedule`).

## Alternativas consideradas
- **Provedor transacional (Resend, SES):** tem domínio próprio e idempotência. Foi descartado em 2026-11 pela decisão de custo e pela transferência internacional. **Escolhido em 2026-12-14** (Resend, plano gratuito): ver "Revisão de 2026-12-14".
- **Gatilho com `pg_net` chamando o SMTP ou a API direto:** rejeitado. A fila do `pg_net` é *unlogged*, se perde numa queda e não tem nova tentativa, e a credencial ficaria no banco.
- **Front chama a função depois da decisão:** rejeitado. Se a aba fechar, o aviso se perde, e a decisão e o aviso não ficam na mesma transação.
- **`pgmq`:** viável, mas para dezenas de envios por dia uma tabela é mais simples de auditar.

## Consequências
- O trabalhador fica sabendo que há novidade sem que o e-mail exponha a manifestação.
- A empresa recebe lembretes por tempo, nunca por tema. Só com representante verificado e fora do alto risco.
- Custo zero: Gmail gratuito, mais `pg_cron`, `pg_net` e Edge Functions dentro do plano atual. O consumo de invocações (cerca de 9 mil por mês, a cada 5 minutos) precisa ser conferido na cota do plano.
- Riscos:
  - Bloqueio da conta Gmail por volume ou denúncia de spam. Mitigado pelo teto diário e pelos textos genéricos.
  - A senha de app é uma credencial forte. Mitigada pela conta dedicada e pela troca da senha em incidente.

## Pendências de decisão humana
1. Criar a conta Gmail dedicada, com verificação em duas etapas, e definir quem guarda o acesso.
2. Autorizar o teste da porta 465 (D2), que publica e apaga uma função em produção.
3. Passar o SMTP do Auth para a conta dedicada (recomendado).
4. Destinatário dos lembretes até a ADR-0012 (D5): esperar o representante verificado (recomendado) ou usar a conta dona da empresa.
5. Opt-out do trabalhador e a base legal (D8).
6. Textos finais (D7), com produto e jurídico.
7. Retenção da outbox (D10).

## Testes necessários
- **SQL de fumaça** (rodando e desfazendo tudo):
  - evento da equipe ou da empresa gera `worker_update`, e evento do trabalhador não gera;
  - o marco de 7 e o de 15 dias são criados uma vez só por manifestação;
  - os lembretes são agrupados por empresa;
  - a resposta da empresa cancela marcos futuros;
  - risco `high` e destinatário não verificado geram `suppressed`;
  - opt-out gera `suppressed`;
  - `anon` e `authenticated` não leem a outbox.
- **Edge Function**, no local contra o servidor de e-mail do Supabase local (Inbucket): lote com `skip locked`, nova tentativa com espera crescente, `failed` na quinta falha, teto diário e logs sem e-mail.
- **Teste da porta 465** no projeto (D2) e um envio real para uma caixa da equipe, conferindo assunto, corpo e remetente.

## Rollback
`cron.unschedule` dos jobs de envio e de lembretes. A outbox continua acumulando, e a Operação assume pelo envio manual (D9). Para remover de vez: apagar a função, a outbox e o gatilho numa migration nova. Nenhum dado de negócio depende dos avisos.

## Revisão de 2026-11-23: escopo aprovado e teste da porta 465

Decisão do responsável, comunicada pelo Gestor ("Aprovo"):

1. **Quem recebe.** Notificação automática por e-mail quando a situação da manifestação muda, **só para contas da plataforma**:
   - o trabalhador dono do relato, em todo evento que não foi gerado por ele (D4);
   - os usuários da empresa com vínculo verificado (`is_verified_company_user`, depois da 20261117130000), só nos eventos visíveis à empresa: liberação, devolução da resposta, encerramento pelo trabalhador. Nunca nos eventos de `received`, `in_review`, `held` ou `answer_in_review`.
2. **Quem não recebe.** O contato indicado pelo trabalhador (`complaint_contacts`) e o e-mail da Receita não recebem nada automático. Motivos:
   - o contato pode ser a pessoa envolvida;
   - o consentimento do trabalhador cobre um único aviso revisado pela equipe (ADR-0023);
   - o AGENTS.md proíbe contato externo automático em caso de alto risco.

   Para esses endereços, vale só o aviso manual da ADR-0023.
3. **Remetente.** A mesma conta Gmail do Auth (ADR-0009, revisão de 2026-11-18). Isso substitui a D1 (conta dedicada) enquanto a conta da empresa não existir. O teto de 300 por dia (D6) fica mantido para proteger o Auth.
4. **Teste da porta 465 em 2026-11-24** (D2), com a função descartável `smtp-probe`. Ela não autentica, não envia e-mail e não usa segredo. Roteiro: [EMAIL_NOTIFICATIONS](../runbooks/EMAIL_NOTIFICATIONS.md).
   - **465 aberta:** segue a função `send-notifications` com fila, Cron, segredo do agendador no Vault, teto diário, novas tentativas e logs sem conteúdo, conforme o runbook.
   - **465 fechada:** o piloto começa sem notificação automática. A API do Gmail com OAuth volta para decisão, sem prazo.
5. **Prazo.** Mesmo com a porta aberta, a função entra depois do go/no-go de 25/11 e é tratada como mudança pós-go/no-go.
6. **Pendências de dados (Back):** fila, gatilho, destinatários verificados e opt-out do trabalhador, a registrar na parte de dados desta ADR e em migration própria.

## Revisão de 2026-11-26: texto por evento e aviso à empresa não cadastrada (aceita em 2026-11-27)

**Decisões do responsável em 2026-11-27**, repassadas pelo Gestor:
- aviso automático ao contato ou à Receita depois da aprovação humana: "Confirmo". Isso substitui o item 2 da revisão de 2026-11-23;
- e-mail da empresa cadastrada citar o evento (liberação, devolução, encerramento), sem conteúdo do relato: "Pode citar o evento". Isso flexibiliza a D7 para a conta verificada da empresa; o e-mail do trabalhador continua sem a situação;
- quem atende os pedidos de exclusão: o próprio responsável ("Eu mesmo"), pelo script `supabase/sql-editor/manutencao/05_opt_out_aviso.sql`;
- os assuntos escolhidos pelo Back ficam valendo.

Aplicar o passo 02 e publicar a função nova continuam dependendo da liberação escrita do responsável na sessão do Back.

Pedido do Gestor em 2026-11-26. Migration `20261126130000`, não aplicada (lote 5, passo 02), e versão nova da `send-notifications`, não publicada.

1. **Texto por evento.**
   - A fila ganha `reason`, um código fixo: `update` (trabalhador e linhas antigas), `released`, `response_returned` e `closed` (empresa).
   - A função escolhe um texto curto por motivo:
     - trabalhador: "Há uma novidade na sua manifestação na Escuta Aí Brasil", com link para `/#entrar`;
     - empresa: liberação ("Sua empresa acabou de receber uma nova manifestação"), devolução ("pediu um ajuste em uma resposta") e encerramento ("Uma manifestação da sua empresa foi encerrada"), com link para `/#entrar-empresa`.
   - Todos os textos mantêm "Por segurança, este e-mail não traz detalhes." e nenhum traz protocolo, categoria, situação de revisão ou conteúdo.
   - O agrupamento passa a ser por tipo e endereço: vários motivos da mesma empresa saem num e-mail só, com uma frase por motivo.
   - A D7 ("texto genérico, sem a situação") fica flexibilizada, por decisão do responsável em 2026-11-27: o e-mail da empresa diz que houve liberação, devolução ou encerramento. Isso revela, a quem lê a caixa, que existe uma manifestação; nunca traz conteúdo do relato.
2. **Aviso à empresa não cadastrada** (`kind = 'company_notice'`), depois da aprovação humana da ADR-0023. Detalhes na ADR-0023, "Revisão de 2026-11-26: envio automático do aviso depois da aprovação".
   - **Muda o item 2 da revisão de 2026-11-23:** o contato indicado ou o e-mail da Receita passa a receber um e-mail automático, mas só depois que a equipe aprova aquele aviso, com as mesmas travas.
   - Aceito pelo responsável em 2026-11-27 ("Confirmo"); a aprovação humana do aviso continua obrigatória.
3. **Compatibilidade e ordem.**
   - `notification_claim` ganha `p_include_notices` (padrão `false`). A função publicada hoje não recebe avisos de empresa, que esperam na fila.
   - A versão nova pede `true` e, se o banco ainda não tiver a migration, cai na chamada antiga.
   - Ordem: aplicar o passo 02 e depois publicar a função.
   - Rollback: `supabase/tests/rollback/20261126130000_rollback.sql`.

## Revisão de 2026-12-14: troca do Gmail pelo Resend (aceita)

- **Decisão do responsável:** "Sim, pede", em 2026-12-14, na sessão do Gestor. Ele criou a conta no Resend e adicionou o domínio `rhescutaai.com.br`.
- **Por que mudou:** a proposta de 2026-11-27 (rascunho R1 a R7, sem commit, resumido aqui) apontava a entrega a partir de um Gmail pessoal como causa provável de os e-mails só chegarem ao responsável. Com domínio próprio, SPF e DKIM, o remetente deixa de ser pessoal. Custo e transferência internacional, que tinham descartado o Resend, ficam assim:
  - **custo:** plano gratuito, sem cobrança;
  - **transferência internacional:** os servidores do Resend ficam fora do Brasil. Ele passa a ser operador dos e-mails dos destinatários e do texto dos avisos, que nunca levam conteúdo de relato, empresa ou identidade além do endereço. O aviso de privacidade precisa citar o Resend no trecho de transferência internacional, que já está em revisão jurídica. **Pendente:** jurídico.

### Decisões

1. **Provedor:** Resend, com o domínio verificado (SPF e DKIM; DMARC recomendado). O responsável escolhe o remetente no domínio, por exemplo `nao-responda@rhescutaai.com.br`, e o nome que aparece continua "RH Escuta.Aí".
2. **Função `send-notifications`:** o cliente SMTP continua o mesmo, com TLS direto. Servidor, porta, usuário, senha e remetente passam a vir dos secrets `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD` e `MAIL_FROM` (`config.ts`). Valores do Resend, conferidos na [página de SMTP](https://resend.com/docs/send-with-smtp) em 2026-12-14:
   - host `smtp.resend.com`;
   - porta 465 (ou 2465), as de TLS direto; as Edge Functions bloqueiam 25 e 587;
   - usuário `resend`;
   - senha = chave de API.
   O remetente do envelope (`MAIL FROM`) passa a ser `MAIL_FROM`, porque no Resend o usuário de login não é um endereço.
3. **Compatibilidade:** sem `SMTP_PASSWORD`, a função continua no Gmail com `GMAIL_USER` e `GMAIL_APP_PASSWORD`. Com `SMTP_PASSWORD` e o resto incompleto ou inválido, ela não cai no Gmail: responde `not_configured` e não envia, para o erro aparecer em vez de mandar pelo canal antigo sem ninguém saber.
4. **Chaves separadas:** uma chave de API para o Auth e outra para a função, cada uma só com permissão de envio. Revogar uma não derruba a outra.
5. **Teto diário** (migration `20261214120000`, lote 14). O plano gratuito permite 100 e-mails por dia e 3.000 por mês, contando enviados e recebidos, com o dia virando à meia-noite UTC ([cotas](https://resend.com/docs/knowledge-base/account-quotas-and-limits), conferido em 2026-12-14). Por isso:
   - a fila passa de 300 para **60 por dia**, e sobram 40 para os e-mails do Auth (confirmação, senha, troca de e-mail) e para respostas recebidas;
   - o dia do teto passa a ser o **dia UTC**, igual ao do Resend.
   Cada destinatário conta como um e-mail, inclusive o alerta de risco imediato, que vai a cada pessoa da equipe. Se o volume passar disso, a decisão é contratar o plano pago, e não subir o teto.
6. **Respostas ao aviso** (proposta R6 de 2026-11-27): o aviso à empresa não cadastrada pede resposta para exclusão. Um `Reply-To` para uma caixa da equipe fica **pendente**, porque essa caixa ainda não existe. Até lá, as respostas vão para o remetente e contam na cota do Resend.
7. **Limite atingido:** a documentação do Resend descreve o erro de cota só para a API (429 `daily_quota_exceeded`) e não diz qual resposta SMTP sai. Com o teto de 60 na fila, a função não deve chegar ao limite. Se chegar, o envio falha e a linha volta para nova tentativa, como qualquer erro SMTP.

### Ordem de troca

Detalhada no [EMAIL_NOTIFICATIONS](../runbooks/EMAIL_NOTIFICATIONS.md#troca-para-o-resend-2026-12-14):
1. aplicar o lote 14 (teto);
2. gravar os secrets do Resend;
3. publicar a função;
4. testar o envio;
5. depois de uma semana sem falha, remover os secrets `GMAIL_*` e revogar a senha de app.

### Rollback

- Remover `SMTP_PASSWORD` dos secrets: a função volta ao Gmail na próxima rodada, sem novo deploy, enquanto os `GMAIL_*` existirem.
- Teto: `supabase/tests/rollback/20261214120000_rollback.sql` volta a 300 no dia de Brasília. Só faz sentido de volta ao Gmail.
