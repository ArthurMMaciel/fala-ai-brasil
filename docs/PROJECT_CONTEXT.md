# Contexto do projeto

## Produto

RH Escuta.Aí é a identidade oficial (desde 2026-11-27; antes, Escuta Aí Brasil) da plataforma de escuta psicossocial que conecta pessoas trabalhadoras e empresas com proteção de identidade, acompanhamento, resposta institucional e indicadores de responsividade.

## Estágio real em 2026-09-30

- POC front-end local e navegável.
- Dados, credenciais, análises e respostas são mocks em memória.
- Não há backend, API, banco, autenticação real, autorização, multi-tenancy, integrações, telemetria, CI/CD ou deploy configurado.
- Atualização 2026-10-26 (ADR-0009/TASK-0022): autenticação real e cadastro persistido via Supabase (Auth + PostgreSQL com RLS); manifestações continuam voláteis; sem API própria.
- O build de produção compila com TypeScript estrito e Vite.
- O repositório Git foi inicializado em `main` e conectado a `https://github.com/ArthurMMaciel/fala-ai-brasil.git`.
- A baseline, incluindo as alterações de landing por persona e meios de comunicação, foi publicada no remoto.

## Personas e fluxos existentes

Atualização da POC em 2026-10-08: trabalhador gratuito; cadastro das cinco personas comerciais com seleção de plano/modalidade; área de assinatura e upgrade demonstrativos, com confirmação de pagamento simulada. Endereço separado em CEP, Rua/Avenida, número e complemento opcional em todos os cadastros. Consulta pontual ViaCEP no blur (ADR-0006), com recuperação manual. Nenhuma cobrança real, backend ou persistência adicionados.

1. Empregado/ex-empregado: landing, login/cadastro demo, onboarding, busca de empresa, manifestação, revisão simulada e acompanhamento.
2. Empresa/admin: painel operacional, casos, empresas, supervisão de IA e ranking; hoje empresa e administração ainda estão conceitualmente misturadas.
3. Operação humana: prevista nos diagramas e simulada no mesmo front-end.

## Restrições

- Equipe atual: responsável técnico + Codex.
- Prioridade em base simples, segura e sustentável.
- Não antecipar escala nem IA sofisticada.
- Segurança, privacidade, trilha de auditoria e isolamento organizacional são fundamentos do MVP, não acabamento.

## Fontes de verdade

Atualização da POC em 2026-10-21 (TASK-0021): landing e percursos editoriais do Figma em React/CSS local, integrados ao renderer HTML existente. Manifestação, consulta, complemento com revisão e fila empresarial funcionam com exemplos voláteis separados dos mocks legados. Há testes automatizados de regras/navegação e roteiro de navegador reproduzível. Isso não implementa backend, autenticação, revisão humana, publicação empresarial ou persistência reais.

- Estado atual: código em `src/` e este documento.
- Direção arquitetural: `docs/TECHNICAL_VISION.md` e ADRs aceitos.
- Prioridade: `docs/ROADMAP.md` e `docs/tasks/BACKLOG.md`.
- Memória: `docs/PROJECT_MEMORY.md`.
- Material legado útil: `README.md`, `docs/ENGENHARIA.md`, `docs/arquitetura/diagramas/` e `docs/apresentacoes/`.
