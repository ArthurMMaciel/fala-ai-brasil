// Pesquisa "Escuta sobre o Ambiente de Trabalho" (ADR-0028, lote 8; questionário da Michele, decisões do responsável
// em 2026-11-29). Respostas ligadas só à empresa, sem vínculo com a manifestação nem com o trabalhador: a tela só manda
// o id da manifestação para o banco achar a empresa e marcar que a pesquisa foi respondida.
export const surveyFormVersion = 'v1-2026-11';
export const surveyTitle = 'Escuta sobre o Ambiente de Trabalho';
export const surveyButtonLabel = 'Pesquisa sobre ambiente de trabalho (opcional)';
export const surveyIntro = [
  'Queremos entender como foi sua experiência com a rotina, as relações e as condições de trabalho. Leva cerca de 3 minutos.',
  'Se você trabalha na empresa, considere os últimos três meses. Se você já saiu da empresa, considere os três meses anteriores ao desligamento. Se você esteve na empresa por menos de três meses, considere todo o período.',
];
// Frase de confidencialidade do questionário: a validar com o jurídico (ADR-0028).
export const surveyConfidentiality = 'Sua participação é voluntária e você pode pular qualquer pergunta. Suas respostas são usadas apenas de forma agrupada, sem identificar você e sem ligação com o seu registro. Se quiser comentar, evite nomes e detalhes que identifiquem pessoas.';
export const surveyConfidentialityInReview = true;

export type SurveySituation = 'active' | 'former' | 'undisclosed';
export const situationLabels: Record<SurveySituation, string> = { active: 'Trabalho atualmente na empresa', former: 'Já trabalhei na empresa', undisclosed: 'Prefiro não responder' };

export const scaleLabels = ['Nunca', 'Raramente', 'Às vezes', 'Frequentemente', 'Sempre'] as const; // 1 a 5
export const notApplicableLabel = 'Não se aplica';

export interface SurveyItem { key: string; number: number; text: string; allowsNotApplicable: boolean }
export const surveyGroups: { title: string; items: SurveyItem[] }[] = [
  { title: 'Liderança', items: [
    { key: 'q01', number: 1, text: 'Minha liderança me tratou com respeito.', allowsNotApplicable: false },
    { key: 'q02', number: 2, text: 'Recebi apoio da liderança quando tive dificuldades no trabalho.', allowsNotApplicable: false },
  ] },
  { title: 'Carga e organização do trabalho', items: [
    { key: 'q03', number: 3, text: 'Ficou claro o que esperavam de mim no trabalho.', allowsNotApplicable: false },
    { key: 'q04', number: 4, text: 'Tive tempo suficiente para realizar minhas atividades.', allowsNotApplicable: false },
    { key: 'q05', number: 5, text: 'As metas que recebi foram realistas.', allowsNotApplicable: false },
  ] },
  { title: 'Respeito e conflitos', items: [
    { key: 'q06', number: 6, text: 'Fui tratado(a) com respeito pelos colegas.', allowsNotApplicable: false },
    { key: 'q07', number: 7, text: 'Trabalhei em um ambiente livre de humilhação, intimidação ou discriminação.', allowsNotApplicable: false },
    { key: 'q08', number: 8, text: 'Me senti seguro(a) para falar sobre problemas sem medo de represálias.', allowsNotApplicable: false },
  ] },
  { title: 'Valorização', items: [{ key: 'q09', number: 9, text: 'Meu trabalho foi reconhecido.', allowsNotApplicable: false }] },
  { title: 'Confiança na empresa', items: [{ key: 'q10', number: 10, text: 'A empresa levou a sério as preocupações dos trabalhadores.', allowsNotApplicable: false }] },
  { title: 'Bem-estar', items: [
    { key: 'q11', number: 11, text: 'As condições de trabalho favoreceram meu bem-estar.', allowsNotApplicable: false },
    { key: 'q12', number: 12, text: 'As exigências do trabalho dificultaram minha vida pessoal.', allowsNotApplicable: false },
  ] },
  { title: 'Segurança ocupacional', items: [
    { key: 'q13', number: 13, text: 'Recebi orientações claras sobre os riscos das minhas atividades.', allowsNotApplicable: true },
    { key: 'q14', number: 14, text: 'A empresa disponibilizou os equipamentos de proteção de que precisei.', allowsNotApplicable: true },
  ] },
];
export const surveyItems = surveyGroups.flatMap(group => group.items);

export const recommendQuestion = 'Considerando sua experiência, você recomendaria a empresa como um bom lugar para trabalhar?';
export const recommendLabels = { yes: 'Sim', maybe: 'Talvez', no: 'Não' } as const;
export type Recommend = keyof typeof recommendLabels;
export const exitQuestion = 'As condições do ambiente de trabalho influenciaram sua saída?';
export const exitLabels = { significantly: 'Significativamente', partially: 'Parcialmente', no: 'Não', undisclosed: 'Prefiro não responder' } as const;
export type ExitAnswer = keyof typeof exitLabels;
export const commentQuestion = 'Que mudança nas condições ou na rotina de trabalho teria melhorado sua experiência na empresa?';
export const commentHelp = 'Se quiser, acrescente algo sobre sua experiência. Evite nomes e detalhes que identifiquem pessoas.';
export const commentMax = 1000;

export interface SurveyAnswers {
  situation: SurveySituation | '';
  items: Record<string, number | null>; // 1..5; 0 = N/A (13 e 14); null = pulou
  recommend: Recommend | '';
  exit: ExitAnswer | '';
  comment: string;
}
export const emptySurvey = (): SurveyAnswers => ({ situation: '', items: {}, recommend: '', exit: '', comment: '' });

// Monta o p jsonb do contrato (submit_workplace_survey). Pergunta pulada vai como null; Q16 só para ex-trabalhador.
export function surveyPayload(answers: SurveyAnswers): Record<string, unknown> {
  const p: Record<string, unknown> = { form_version: surveyFormVersion, situation: answers.situation || 'undisclosed' };
  for (const item of surveyItems) {
    const value = answers.items[item.key];
    p[item.key] = value === undefined || value === null ? null : value;
  }
  p.q15 = answers.recommend || null;
  p.q16 = answers.situation === 'former' && answers.exit ? answers.exit : null;
  const comment = answers.comment.trim();
  p.comment = comment ? comment.slice(0, commentMax) : null;
  return p;
}

// Tudo é opcional, mas a resposta totalmente vazia é recusada (o banco também recusa).
export function validateSurvey(answers: SurveyAnswers): string | null {
  for (const item of surveyItems) {
    const value = answers.items[item.key];
    if (value === undefined || value === null) continue;
    const min = item.allowsNotApplicable ? 0 : 1;
    if (!Number.isInteger(value) || value < min || value > 5) return 'Há uma resposta fora da escala.';
  }
  if (answers.comment.trim().length > commentMax) return `O comentário pode ter até ${commentMax} caracteres.`;
  const answered = Boolean(answers.situation) || surveyItems.some(item => answers.items[item.key] !== undefined && answers.items[item.key] !== null)
    || Boolean(answers.recommend) || (answers.situation === 'former' && Boolean(answers.exit)) || Boolean(answers.comment.trim());
  return answered ? null : 'Responda pelo menos uma pergunta ou feche a pesquisa.';
}

// Resultado para a empresa (company_survey_summary): só trimestres fechados, grupo com 5 ou mais respostas.
export const dimensionLabels: Record<string, string> = {
  leadership: 'Liderança', workload: 'Carga e organização do trabalho', respect: 'Respeito e conflitos', recognition: 'Valorização',
  trust: 'Confiança na empresa', wellbeing: 'Bem-estar', safety: 'Segurança ocupacional',
};
export const groupLabels: Record<string, string> = { active: 'Trabalhadores ativos', former: 'Ex-trabalhadores' };
export const insufficientText = 'Resultados disponíveis ao fechar o trimestre, com no mínimo 5 respostas.';
export const surveyBiasNote = 'Quem responde logo depois de registrar uma manifestação tende a avaliar de forma mais negativa. Os resultados não representam necessariamente o clima de toda a empresa.';
export const safetyNote = 'Segurança ocupacional é uma dimensão própria e não é classificada como risco psicossocial.';

export interface SurveySummaryRow { quarter: string; situation: string; metric: string; value: number | null; respondents: number | null; noAnswerRate: number | null }
export interface SurveyGroupSummary {
  quarter: string; situation: string; insufficient: boolean; respondents: number | null;
  dimensions: { metric: string; label: string; value: number; noAnswerRate: number | null }[];
  recommend: Partial<Record<Recommend, number>>; exit: Partial<Record<'significantly' | 'partially' | 'no', number>>;
}

export function groupSurveySummary(rows: SurveySummaryRow[]): SurveyGroupSummary[] {
  const groups = new Map<string, SurveyGroupSummary>();
  for (const row of rows) {
    const id = `${row.quarter}|${row.situation}`;
    let group = groups.get(id);
    if (!group) { group = { quarter: row.quarter, situation: row.situation, insufficient: false, respondents: null, dimensions: [], recommend: {}, exit: {} }; groups.set(id, group); }
    if (row.metric === 'insufficient') { group.insufficient = true; continue; }
    if (row.respondents !== null) group.respondents = row.respondents;
    if (row.value === null) continue;
    if (row.metric.startsWith('recommend_')) group.recommend[row.metric.slice(10) as Recommend] = row.value;
    else if (row.metric.startsWith('exit_')) group.exit[row.metric.slice(5) as 'significantly' | 'partially' | 'no'] = row.value;
    else if (dimensionLabels[row.metric]) group.dimensions.push({ metric: row.metric, label: dimensionLabels[row.metric], value: row.value, noAnswerRate: row.noAnswerRate });
  }
  const order = Object.keys(dimensionLabels);
  return [...groups.values()]
    .map(group => ({ ...group, dimensions: group.dimensions.sort((a, b) => order.indexOf(a.metric) - order.indexOf(b.metric)) }))
    .sort((a, b) => b.quarter.localeCompare(a.quarter) || a.situation.localeCompare(b.situation));
}

// "2026-T3" → "3º trimestre de 2026".
export function quarterLabel(quarter: string): string {
  const match = /^(\d{4})-T([1-4])$/.exec(quarter);
  return match ? `${match[2]}º trimestre de ${match[1]}` : quarter;
}
