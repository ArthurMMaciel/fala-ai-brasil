# Diretrizes para agentes — RH Escuta.Aí

## Missão

Evoluir a plataforma com pragmatismo, segurança, privacidade e rastreabilidade. O repositório está em transição de POC para MVP; não descreva capacidades planejadas como se já estivessem implementadas.

## Ordem de trabalho

1. Ler `docs/PROJECT_CONTEXT.md`, `docs/PROJECT_MEMORY.md`, `docs/ROADMAP.md` e a tarefa ativa em `docs/tasks/`.
2. Inspecionar o código e o estado do Git antes de alterar.
3. Classificar riscos de segurança, privacidade, dados, operação e custo.
4. Registrar trabalho relevante em tarefa; decisões estruturais em ADR.
5. Fazer a menor mudança coerente, testar e atualizar a documentação afetada.

## Regras obrigatórias

- Não introduzir IA, serviços externos, persistência de dados pessoais ou infraestrutura paga sem tarefa e decisão registradas.
- Nunca enviar relatos, identidade ou dados psicossociais a terceiros sem avaliação de privacidade, base legal e controles documentados.
- Não misturar relato original com versão compartilhável. O acesso ao original deve ser excepcional e auditável.
- Empresa não acessa identidade do manifestante nem dados de outra organização.
- Casos de alto risco não geram contato externo automático.
- Exceção registrada (ADR-0029, 2026-11-29): com a chave da IA em `on`, a manifestação e a resposta da empresa podem ser liberadas sem operador, só pelas funções `ai_apply_*` do banco e só com as salvaguardas da ADR (risco alto, falha da IA, dúvida ou reprovação ficam com a equipe; auditoria imutável). Base legal, DPA com a OpenAI e aviso de privacidade continuam pendentes: não ligar `on` com relatos reais antes disso sem nova decisão do responsável. Mudar as instruções da IA ou as salvaguardas exige revisão da ADR-0029.
- Não registrar conteúdo sensível, tokens ou credenciais em logs.
- Secrets ficam fora do código e do Git.
- Mudanças de autenticação, autorização, tenancy, retenção, IA ou arquitetura exigem ADR.
- Evitar novas dependências sem justificar manutenção, segurança e custo.
- Preservar a POC enquanto a fundação do MVP não estiver pronta; evitar refatoração massiva.
- Antes de criar, alterar ou priorizar tarefas, consultar o ClickUp para verificar duplicidade, contexto e destino; quando houver documento local em `docs/tasks/`, manter referência cruzada entre ele e a tarefa no ClickUp.

## Qualidade mínima

- Critérios de aceite e testes proporcionais ao risco.
- Estados de erro e validação explícitos.
- Acessibilidade básica em fluxos críticos.
- Plano de rollback para mudanças operacionais.
- Atualizar `docs/PROJECT_MEMORY.md` quando houver decisão ou mudança relevante.

## Convenções

- Tarefas: `docs/tasks/TASK-NNNN-titulo.md`.
- ADRs: `docs/adr/ADR-NNNN-titulo.md`.
- Prioridades: P0 crítico/bloqueio, P1 essencial ao MVP, P2 importante, P3 melhoria, P4 futuro.
- Status de tarefa: proposta, pronta, em-andamento, bloqueada, concluída, cancelada.
- Skills locais ficam em `.codex/skills/<nome>/SKILL.md` e complementam, sem substituir, estas regras.

## Bloqueios que exigem decisão humana

- Nome oficial do produto e domínio.
- Provedor de nuvem, identidade, comunicação ou IA.
- Base legal, prazos de retenção e política de exclusão.
- Promessas públicas de anonimato/proteção.
- Abertura de remoto, deploy público ou uso de credenciais.
## Diretriz de frontend

- Para solicitações de melhoria visual, redesign, novas telas ou componentes, aplicar a Skill global `frontend-skill` quando disponível.
- Adaptar seus princípios ao SaaS e aos fluxos operacionais existentes: preservar regras de negócio, integrações, identidade e padrões consistentes do design system.
- Antes de implementar, registrar uma tese visual, plano de conteúdo e tese de interação; apresentar auditoria e plano de melhorias quando a solicitação exigir aprovação prévia.
- Em dashboards e ferramentas operacionais, priorizar texto utilitário, orientação, status e ação; não transformar telas de produto em páginas de marketing.
