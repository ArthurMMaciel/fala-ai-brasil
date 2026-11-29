// Triagem por IA (ADR-0029, lote 9). A tela fica atrás de aiTriageUiEnabled e tolera as funções ausentes (PGRST202)
// enquanto o lote 9 não for aplicado. Textos de emergência e avisos: final com o responsável.
export const aiTriageUiEnabled = true;

// Risco imediato: pergunta da etapa 3 do assistente (substitui a antiga, que não era gravada). "Não tenho certeza" é
// gravado como sim: na dúvida, o caso fica com a equipe.
export const immediateRiskQuestion = 'Existe risco imediato à sua segurança ou à de alguém?';
export const immediateRiskOptions = ['Sim', 'Não', 'Não tenho certeza'] as const;
export function immediateRiskFromAnswer(answer: unknown): boolean | null {
  if (answer === 'Não') return false;
  if (answer === 'Sim' || answer === 'Não tenho certeza') return true;
  return null;
}
export const womenHotline = 'Central de Atendimento à Mulher: 180.';
export const immediateRiskTeamNotice = 'Sua manifestação será vista pela equipe antes de qualquer envio à empresa.';
export const immediateRiskButton = 'Estou em risco agora';

export type AiAutomation = 'off' | 'assist' | 'on';

// Textos que acompanham a chave (decisão do responsável, repassada pelo Gestor em 2026-11-29). Em off e assist ficam os
// de hoje; em on, os novos, marcados "em revisão jurídica" na ADR-0029. Se a leitura do modo falhar, vale off.
export const automaticTextsInReview = true;
export const isAutomaticMode = (mode: AiAutomation) => mode === 'on';
export const flowTexts = {
  manual: 'A equipe confere e libera para a empresa.',
  automatic: 'Uma análise automática confere o texto e libera para a empresa. Casos de risco ficam com a equipe.',
};
export const flowText = (mode: AiAutomation) => (isAutomaticMode(mode) ? flowTexts.automatic : flowTexts.manual);
// Última frase do aviso de risco da etapa 3 (a frase da auditoria B1 continua igual antes dela).
export const riskNoticeLastSentence = {
  manual: 'Nenhum contato com a empresa é feito de forma automática.',
  automatic: 'Se você indicar risco imediato, sua manifestação não vai automaticamente à empresa: nossa equipe analisa antes.',
};
export const riskNoticeLast = (mode: AiAutomation) => (isAutomaticMode(mode) ? riskNoticeLastSentence.automatic : riskNoticeLastSentence.manual);
export const automationLabels: Record<AiAutomation, string> = { off: 'Desligada', assist: 'Assistida (só sugere)', on: 'Ligada (libera sozinha)' };
export const automationHelp: Record<AiAutomation, string> = {
  off: 'A IA não classifica nem libera. Tudo fica com a equipe.',
  assist: 'A IA classifica e sugere; a equipe decide e libera.',
  on: 'A IA libera sozinha o que passar pelos critérios da ADR-0029; o que ela retém fica com a equipe, na fila da IA.',
};
export const automationReasonMin = 10;
export const automationReasonMax = 500;
export function validateAutomationChange(state: string, reason: string, minConfidence: string): string | null {
  if (!Object.prototype.hasOwnProperty.call(automationLabels, state)) return 'Escolha o estado da IA.';
  const length = reason.trim().length;
  if (length < automationReasonMin || length > automationReasonMax) return `Explique o motivo (de ${automationReasonMin} a ${automationReasonMax} caracteres).`;
  if (minConfidence.trim()) {
    const value = Number(minConfidence.replace(',', '.'));
    if (!Number.isFinite(value) || value < 0 || value > 1) return 'A confiança mínima vai de 0 a 1 (ex.: 0,70).';
  }
  return null;
}

export const outcomeLabels: Record<string, string> = {
  released: 'Liberada pela IA', kept_high_risk: 'Retida: possível risco alto', kept_low_confidence: 'Retida: baixa confiança',
  kept_out_of_scope: 'Retida: fora do escopo', kept_flagged: 'Retida: ponto de atenção', kept_assist: 'Sugestão (modo assistido)',
  kept_switched_off: 'IA desligada', superseded: 'Decidida pela equipe', error: 'Falha da IA',
};
export const priorityLabels: Record<string, string> = { high: 'Alta', medium: 'Média', low: 'Baixa' };
// Colunas conhecidas da trilha da chave (ops_ai_automation_log); outras aparecem com o nome do banco.
export const automationLogLabels: Record<string, string> = { state: 'Estado', automation: 'Estado', min_confidence: 'Confiança mínima', reason: 'Motivo', changed_at: 'Quando', created_at: 'Quando', changed_by: 'Quem', actor: 'Quem', actor_name: 'Quem' };
export const kindLabels: Record<string, string> = { classify_complaint: 'Manifestação', check_response: 'Resposta da empresa' };
export function localFlagLabel(flag: string): string {
  if (flag === 'risk_immediate') return 'Risco imediato informado';
  if (flag === 'no_risk_answer') return 'Sem resposta sobre risco imediato';
  // Lote 12 (ADR-0030): manifestação anônima nunca é liberada pela IA (Gestor, 2026-11-29).
  if (flag === 'anonymous_case') return 'Manifestação anônima: só a equipe';
  if (flag.startsWith('pii_')) return 'Dado pessoal no texto';
  if (flag.startsWith('risk_')) return 'Sinal de risco no texto';
  return flag;
}
// Rótulos únicos, na ordem em que aparecem ("pii_email" e "pii_phone" viram um só "Dado pessoal no texto").
export function localFlagLabels(flags: string[]): string[] {
  return [...new Set(flags.map(localFlagLabel))];
}
// Categorias de risco alto (lote 11, lista final repassada pelo Gestor em 2026-11-29). Código desconhecido aparece como veio.
export const riskCategoryLabels: Record<string, string> = {
  ameaca: 'Ameaça', risco_de_vida: 'Risco de vida', violencia: 'Violência', assedio_sexual: 'Assédio sexual', autolesao: 'Autolesão',
  evento_traumatico: 'Evento traumático (acidente grave, morte, assalto)',
};
export function riskCategoryLabel(category: string): string {
  return Object.prototype.hasOwnProperty.call(riskCategoryLabels, category) ? riskCategoryLabels[category] : category;
}
export const mteFactorsLabel = 'Fator do Guia MTE';
export const immediateRiskQueueLabel = 'Risco imediato informado pelo trabalhador';
export const rpFactorsTitle = 'Indícios a verificar (fatores de risco psicossociais, com referência ao Guia MTE 2025)';
export const aiSummaryLabel = 'Descrição gerada automaticamente';
