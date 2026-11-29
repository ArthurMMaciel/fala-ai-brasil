# ADR-0009 — Supabase Auth e PostgreSQL gerenciado como fundação do MVP

> Nota (2026-11-29): desde 2026-11-27 o produto se chama RH Escuta.Aí. Este registro mantém o nome usado na época.

- Estado: Aceita para o MVP de demonstração
- Data: 2026-10-26
- Tarefa: [TASK-0022](../tasks/TASK-0022-mvp-supabase-cadastro-e-confirmacao.md)
- Relacionadas: TASK-0005, TASK-0006, TASK-0007, TASK-0008; ADR-0002, ADR-0005

## Contexto

O responsável técnico definiu um MVP para apresentação em 2026-10-30 com cadastro real das personas Trabalhador, Empresa, Parceiro e Patrocinador, confirmação de senha e confirmação de conta por e-mail, sem backend próprio e com custo mínimo (planos gratuitos). Intelligence/Estudos ficam fora do cadastro nesta etapa.

## Problema

Persistir contas e organizações com autenticação real sem construir e operar uma API agora, mantendo isolamento por usuário/organização e sem expor dados pessoais a outros usuários.

## Opções

1. API própria (monólito modular, ADR-0002) + PostgreSQL: maior controle, inviável no prazo.
2. Supabase (Auth + PostgreSQL + RLS) acessado direto pelo front com chave pública: rápido, gratuito, segurança concentrada em RLS e triggers.
3. Firebase/Auth0 + outro banco: duas plataformas, sem PostgreSQL relacional.

## Decisão

Opção 2, em projeto Supabase na região `sa-east-1` (São Paulo):

- Supabase Auth com e-mail/senha, confirmação de e-mail obrigatória e SMTP próprio via Resend configurado no painel.
- Esquema versionado em `supabase/migrations/`, aplicado com a CLI (`supabase db push`).
- RLS habilitado em todas as tabelas expostas; nenhum insert direto do cliente em perfis, organizações, vínculos ou assinaturas.
- Criação de perfil, organização, vínculo e assinatura inicial feita por trigger `security definer` em `auth.users`, numa única transação, validando persona, plano e modalidade.
- CPF e endereço são removidos de `raw_user_meta_data` após a cópia para `profiles`, para não circularem no JWT.
- Cliente usa somente a publishable/anon key. `service_role` e senha do banco nunca entram no repositório nem no front.
- Contas demo `@escutaai.demo` continuam locais para preservar a demonstração dos portais com dados fictícios.

## Revisão v2 (2026-10-27, aprovada pelo responsável)

O modelo inicial com tabela única `profiles` e coluna `persona` foi substituído pela migration `20261027002812_mvp_entidades_por_tipo.sql`, antes de haver dados reais:

- Entidades por tipo: `workers`, `companies` + `company_users` (vários usuários de RH por empresa; quem cadastra é owner), `partners` (nome profissional, CPF ou CNPJ, especialidade em texto livre, descrição, foto) e `sponsors` (nome e CNPJ).
- `addresses` como entidade própria (zip_code, street_type, street_name, number, complement, neighborhood, city, state), referenciada por `address_id` em cada entidade.
- Uma conta pode ter vários perfis; `current_profiles()` lista os perfis e o front mostra seletor quando há mais de um. Perfis adicionais entram por `add_profile()` (RPC autenticada); a tela para isso fica para depois do MVP.
- Criação centralizada em `private.create_profile()` (schema não exposto), chamada pelo trigger de cadastro e por `add_profile()`.
- `media`: imagens no bucket público `partner-media` (até 5 MB, JPG/PNG/WebP, escrita só na pasta do próprio parceiro); vídeos apenas por link externo, para não estourar o Storage gratuito.
- `subscriptions` liga a exatamente uma entre empresa, parceiro e patrocinador.
- `list_partner_directory()` entrega às empresas nome, especialidade, descrição, foto e cidade/UF, sem documento nem endereço completo.
- CNPJ de empresa é único: um segundo RH da mesma empresa recebe orientação para pedir acesso (convite ainda não implementado). Sem verificação de titularidade (TASK-0011).
- Teste de fumaça de trigger e RLS em `supabase/tests/rls_smoke.sql` (executa e desfaz).

## Campanhas de patrocinador (2026-10-27, aprovado pelo responsável)

- Tabela `campaigns` ligada a `sponsors` e à assinatura que a autoriza; tipo (`content`, `event`, `study`) definido pelo plano (Conteúdo, Evento, Estudo público).
- Criação e envio só por `create_campaign()` e `submit_campaign()`: exigem assinatura em trial ou ativa e permitem uma campanha ativa por vez (rascunho, em revisão ou aprovada, até o fim do período). Datas pelo calendário de São Paulo.
- Toda campanha passa por revisão da plataforma antes de publicar; o patrocinador não aprova a própria campanha e só descarta rascunhos. Ainda não há perfil de revisor: aprovação manual pelo banco na demo.
- Sem campo de segmentação de público e sem acesso a relatos.
- Teste de fumaça: `supabase/tests/campaigns_smoke.sql` (8 verificações).

## Manifestações e Hub no banco (modelo v3, 2026-10-27, aprovado pelo responsável)

- `complaints` com `complaint_originals` (só o trabalhador lê), `complaint_shared_versions` (versão revisada e confirmada pelo próprio trabalhador; única que a empresa recebe), `complaint_events` e `company_responses`. Protocolo `EAB-AAAA-NNNN`.
- Empresa não lê as tabelas: acessa por `list_company_complaints()` e `get_company_complaint_timeline()`, que omitem original e identificador do trabalhador; responde por `respond_complaint()`. Manifestação guardada sem compartilhar nunca chega à empresa.
- Ranking calculado por `company_ranking()` apenas para empresas com 3 ou mais manifestações compartilhadas.
- `partner_connections` (interesse da empresa, contato do parceiro, cliente) via `company_request_partner()` e `partner_set_connection()`.
- Landing pública lista patrocinadores com campanha aprovada e vigente (`list_public_sponsors()`, único acesso anônimo além do catálogo).
- Contas `@escutaai.demo` em memória removidas; dados de demonstração vivem no banco (`scripts/seed-demo-data.mjs`). Painel interno "Operação" e "IA / Supervisão" ocultos no MVP.
- Teste de fumaça: `supabase/tests/complaints_smoke.sql` (13 verificações).

## Envio por Gmail e fluxo de confirmação (2026-10-29, pedido do responsável)

- SMTP do Auth trocado do Resend (sem domínio verificado) para o Gmail do responsável com senha de app (TASK-0023). Pendência antes do piloto: domínio próprio e provedor transacional; o Gmail é aceito só para a demonstração.
- Após o cadastro, a tela mostra "confirme seu e-mail" com reenvio, sem formulário de login. O link de confirmação encerra a sessão aberta pelo Supabase e leva ao login com o e-mail preenchido: a pessoa entra com a senha criada.
- Senha do cadastro: mínimo de 8 caracteres, maiúscula, minúscula, número e caractere especial, com checklist ao vivo. A regra é aplicada no cliente; espelhar na política de senha do Supabase Auth é recomendado.
- `VITE_SITE_URL` de localhost é ignorado fora do localhost; na Vercel a chave pública pode se chamar `VITE_SUPABASE_PUBLISHABLE`.

## Conteúdos do parceiro e contato da empresa (2026-10-29, aprovado pelo responsável)

- `media` ganha `title`, `caption` e `published_at`; linha com título é conteúdo publicado, sem título é foto de perfil. Fotos no bucket `partner-media` (até 5 MB); vídeos só por link https do YouTube/Vimeo, sem upload, por custo do plano gratuito.
- Publicar conteúdo exige plano Profissional ou Nacional vigente, verificado no banco (`partner_has_content_plan` na política de inserção e atualização). Empresas leem por `list_partner_contents`; trabalhadores não.
- `companies` ganha `contact_email` e `contact_phone` opcionais, editados só pelo dono da conta. O parceiro recebe esses dados apenas de empresas que demonstraram interesse nele ou que são clientes dele (`list_partner_companies`). O e-mail de login nunca é exposto.
- Diretório marca `featured` (planos Profissional e Nacional) para a aba Destaques.
- Teste de fumaça: `supabase/tests/content_contact_smoke.sql`.

## Telefone do trabalhador e CNPJ alfanumérico (2026-11-05, pedido do responsável)

- `workers.phone` (DDD + 8 dígitos fixo ou 9 celular, só números), exigido no cadastro novo pelo app e opcional no banco para contas antigas. Não é exposto à empresa; uso restrito a contato sobre as manifestações.
- CNPJ aceita o formato alfanumérico da Receita (12 posições 0-9/A-Z + 2 dígitos verificadores, valor do caractere = código ASCII − 48); numéricos seguem válidos. Restrições de `companies`, `sponsors` e `partners` e a função `private.create_profile` atualizadas (migration 20261106120000).

## Motivo

Atende ao prazo e ao custo, entrega autenticação e isolamento reais em PostgreSQL e preserva o caminho para uma API própria: o esquema e as políticas podem migrar para uma API que use o mesmo banco.

## Consequências

- Toda regra de acesso precisa estar em RLS/grants; uma tabela sem RLS fica pública via API REST.
- Assinatura e pagamento continuam simulados; a assinatura persistida é somente leitura para o cliente.
- Projeto gratuito pausa após 7 dias sem uso e não tem backup point-in-time.
- Dependência nova: `@supabase/supabase-js` (mantida pelo fornecedor, MIT, sem custo).

## Riscos

- Cadastro aberto permite contas automatizadas: sem CAPTCHA nem rate limit próprio nesta etapa.
- CPF/CNPJ sem unicidade nem verificação de titularidade (TASK-0011 continua pendente).
- Sem trilha de auditoria de acesso (TASK-0009) nem base legal/retenção formalizadas (TASK-0007).
- Fotos de parceiros são públicas por URL (perfil público do Hub).
- Endereço órfão permanece se a conta for excluída (exclusão/retenção ainda pendentes).

## Limites

Não autoriza relatos reais, piloto com dados reais ou promessa pública de anonimato. O gate do `docs/ROADMAP.md` continua válido. Manifestações seguem voláteis no front.

## Rollback

Desativar as chamadas Supabase no front (contas demo continuam funcionando) e, se necessário, aplicar migration de reversão `drop` das tabelas `public.*`, funções, schema `private`, políticas do bucket `partner-media` e do trigger em `auth.users`.

## Alternativas rejeitadas

API própria agora (prazo); Firebase (modelo não relacional, divergente da direção PostgreSQL).

## Revisão de 2026-11-17: SMTP do Gmail estendido ao piloto fechado

Decisão do responsável, comunicada pelo Gestor: o piloto fechado de 30/11 continua enviando os e-mails do Auth (confirmação de cadastro e recuperação de senha) pelo Gmail atual do responsável, com senha de app. A pendência anterior, "domínio próprio e provedor transacional antes do piloto", fica adiada. Nenhuma configuração foi alterada.

Riscos aceitos:
- **Limite de envio:**
  - A ajuda do Gmail para contas pessoais cita o erro de limite ao enviar "more than 500 emails sent in a day" ou uma mensagem com mais de 500 destinatários ([support.google.com/mail/answer/22839](https://support.google.com/mail/answer/22839)).
  - A mesma página diz que o envio volta "within 1 to 24 hours".
  - Ela não informa um limite específico para SMTP (`smtp.gmail.com`), e esse limite fica "a confirmar".
  - Com 3 empresas, o volume esperado do piloto fica muito abaixo de 500 por dia.
  - Se o limite for atingido, cadastros e recuperações de senha param até a liberação.
- **Remetente pessoal:** os e-mails saem de um endereço que não é da plataforma. O usuário pode desconfiar, marcar como spam ou responder para a conta pessoal do responsável.
- **Dependência de uma conta pessoal:**
  - A senha de app exige verificação em duas etapas, e o Google "revoke[s] your app passwords when you change your Google Account password" ([support.google.com/mail/answer/185833](https://support.google.com/mail/answer/185833)).
  - **Trocar a senha da conta Google derruba o envio sem aviso.** Depois de qualquer troca, é preciso gerar uma nova senha de app e colá-la no painel do Supabase.
  - Suspensão, bloqueio ou perda de acesso à conta também param o envio.
- O Supabase também limita os envios de e-mail do Auth. O valor configurado no projeto é "a confirmar" no painel.

Troca da senha de app: ver o inventário de segredos em [PILOT_SUSPENSION](../runbooks/PILOT_SUSPENSION.md). A troca para um provedor transacional com domínio próprio continua como pendência pós-piloto, sem data.

## Revisão de 2026-11-18: avisos às empresas pela mesma conta

Decisão do responsável, comunicada pelo Gestor: "mesma caixa, mesma conta". Os avisos às empresas não cadastradas (ADR-0017) são enviados **à mão** pelo operador, da mesma conta Gmail usada no SMTP do Auth. Nenhuma Edge Function nem SMTP novo envia esses avisos. Nenhuma configuração foi alterada.

Riscos aceitos, além dos da revisão de 2026-11-17:
- **Limite diário compartilhado:** os avisos manuais e os e-mails do Auth contam para a mesma conta. Se o limite do envio pela interface do Gmail é o mesmo do SMTP é "a confirmar". No volume de referência do piloto (até 5 casos novos por dia), o risco de atingir o limite é baixo.
- **Bloqueio por denúncia:** o aviso vai a uma empresa que nunca pediu contato com a plataforma. Uma denúncia de spam ou uma suspensão da conta derrubam **juntas** a confirmação de cadastro e a recuperação de senha de todo o piloto.
- **Exposição da conta pessoal:** as respostas das empresas chegam à caixa pessoal do responsável, e o endereço pessoal dele fica conhecido por terceiros.
- **Sem alternativa imediata:** sem SMTP próprio, o Supabase só entrega e-mail do Auth a endereços da equipe da organização ("Email address not authorized" para os demais, segundo a [documentação de SMTP do Auth](https://supabase.com/docs/guides/auth/auth-smtp)). Desligar o SMTP próprio, portanto, não substitui a conta bloqueada.

Mitigações dentro da decisão:
- O aviso só sai depois da revisão humana do caso (ADR-0010), com texto curto, institucional e sem conteúdo do relato. Cada envio fica registrado no caso, com quem enviou e quando.
- Não enviar avisos em sequência para muitos destinatários no mesmo dia.
- O procedimento de conta bloqueada está no [PILOT_SUSPENSION](../runbooks/PILOT_SUSPENSION.md#conta-gmail-do-auth-bloqueada).

**Recomendação:** migrar o SMTP do Auth e os avisos para a conta da empresa assim que ela existir. Se a conta tiver domínio próprio, configurar SPF, DKIM e DMARC no DNS antes. Depois:
1. trocar host, usuário, remetente e senha de app em Authentication > SMTP;
2. testar a confirmação de cadastro e a recuperação de senha;
3. só então revogar a senha de app da conta pessoal;
4. atualizar o inventário de segredos.
A troca entra como nova revisão desta ADR.
