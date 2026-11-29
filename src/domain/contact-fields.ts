import { brazilianStates } from './account-rules';

// Campos novos do formulário de contato (lote 7 do Back, aprovado pelo responsável em 2026-11-29; revisão da Michele).
// O banco aceita sem eles; a obrigatoriedade é da tela. Campo de outro perfil faz a RPC recusar (22023).
export type ContactSubject = 'contact' | 'report_request' | 'proposal_request' | 'specialists_hub' | 'continuous_management';
export const contactSubjectLabels: Record<ContactSubject, string> = { contact: 'Contato', report_request: 'Solicitação de relatório', proposal_request: 'Solicitação de proposta', specialists_hub: 'Hub de serviços especializados', continuous_management: 'Gestão continuada de riscos psicossociais' };
export const employeeRanges = ['1-9', '10-49', '50-99', '100-499', '500+'] as const;
export type EmployeeRange = typeof employeeRanges[number];
export const serviceModeLabels = { in_person: 'Presencial', remote: 'Remoto', both: 'Presencial e remoto' } as const;
export type ServiceMode = keyof typeof serviceModeLabels;
export const planInterestLabels = { 'partner-presence': 'Presença no Hub', 'partner-highlight': 'Destaque no Hub' } as const;
export type PlanInterest = keyof typeof planInterestLabels;

export interface ContactExtra {
  subject?: ContactSubject;
  city?: string;
  state?: string;
  jobTitle?: string;
  employeeRange?: string;
  specialty?: string;
  serviceMode?: string;
  planInterest?: string;
}

const between = (value: string | undefined, min: number, max: number) => { const v = (value ?? '').trim(); return v.length >= min && v.length <= max; };

// Empresa: organização, cidade e cargo obrigatórios; nº de colaboradores opcional.
// Parceiro: área, cidade, UF, modalidade e plano de interesse obrigatórios; empresa opcional.
export function validateContactExtra(profile: string, organization: string, extra: ContactExtra): string | null {
  if (profile === 'company') {
    if (!between(organization, 2, 120)) return 'Informe o nome da organização.';
    if (!between(extra.city, 2, 80)) return 'Informe a cidade (de 2 a 80 caracteres).';
    if (!between(extra.jobTitle, 2, 80)) return 'Informe o cargo ou a função (de 2 a 80 caracteres).';
    if (extra.employeeRange && !(employeeRanges as readonly string[]).includes(extra.employeeRange)) return 'Escolha uma faixa de número de colaboradores.';
    if (extra.specialty || extra.serviceMode || extra.planInterest) return 'Dados de contato inválidos.';
  } else if (profile === 'partner') {
    if (!between(extra.specialty, 2, 80)) return 'Informe a área de especialização (de 2 a 80 caracteres).';
    if (!between(extra.city, 2, 80)) return 'Informe a cidade (de 2 a 80 caracteres).';
    if (!brazilianStates.includes((extra.state ?? '').trim().toUpperCase())) return 'Escolha a UF.';
    if (!Object.prototype.hasOwnProperty.call(serviceModeLabels, extra.serviceMode ?? '')) return 'Escolha a modalidade de atendimento.';
    if (!Object.prototype.hasOwnProperty.call(planInterestLabels, extra.planInterest ?? '')) return 'Escolha o plano de interesse.';
    if (extra.jobTitle || extra.employeeRange) return 'Dados de contato inválidos.';
  } else if (extra.city || extra.state || extra.jobTitle || extra.employeeRange || extra.specialty || extra.serviceMode || extra.planInterest) {
    return 'Dados de contato inválidos.';
  }
  if (extra.subject && !Object.prototype.hasOwnProperty.call(contactSubjectLabels, extra.subject)) return 'Dados de contato inválidos.';
  return null;
}

// Parâmetros por nome da RPC, só os preenchidos (vazio não vai). Nomes do contrato do lote 7.
export function contactExtraParams(extra: ContactExtra): Record<string, string> {
  const params: Record<string, string> = {};
  const put = (key: string, value: string | undefined) => { const v = (value ?? '').trim(); if (v) params[key] = v; };
  put('p_subject', extra.subject);
  put('p_city', extra.city);
  put('p_state', extra.state?.toUpperCase());
  put('p_job_title', extra.jobTitle);
  put('p_employee_range', extra.employeeRange);
  put('p_specialty', extra.specialty);
  put('p_service_mode', extra.serviceMode);
  put('p_plan_interest', extra.planInterest);
  return params;
}
