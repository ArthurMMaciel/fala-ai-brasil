import { brazilianStates } from './account-rules';
import { brandName } from './brand';

// ADR-0023: relato contra empresa não cadastrada e aviso à empresa, sem conteúdo, aprovado e enviado à mão pela equipe.
// Textos marcados "em revisão jurídica" até o advogado (prazo 24/11). Mudar aqui muda todas as telas.
export const noticeTextsInReview = true;
// O aviso não escreve endereço (decisão do responsável em 2026-11-29, repassada pelo Gestor): só o nome do produto.
// Endereço em texto vira link no Gmail ("www.", ".com.br"), e a ADR-0023 proíbe link no aviso à empresa não
// cadastrada, contra phishing. Substitui a decisão de 2026-11-19 (endereço como texto).
export const noticeTexts = {
  field: 'E-mail da empresa para o aviso',
  help: 'Prefira um canal institucional, como RH, ouvidoria ou o contato do site. Não indique o e-mail pessoal de alguém.',
  question: 'A pessoa desse contato pode estar envolvida no que você relata?',
  // Consentimento do contato: só o uso como segundo canal (contrato do Back 40417ac, em revisão jurídica).
  // A autorização do aviso é a pergunta separada (noticeConsentQuestion).
  consent: `Concordo que a equipe da ${brandName} use este contato como segundo canal com a empresa nesta manifestação. A empresa não vê este contato.`,
  involvedWarning: 'Com essa resposta, o aviso não será enviado a esse e-mail.',
  notSharedWarning: 'O e-mail para o aviso só é guardado quando você solicita a revisão. Ao guardar sem compartilhar, ele não é enviado.',
  // Texto que a equipe copia e envia da conta da plataforma. Sem link clicável (ADR-0023, mitigação do Gmail).
  emailSubject: `${brandName}: existe um relato sobre a sua empresa`,
  emailBody: [
    'Olá,',
    `A ${brandName} é uma plataforma de escuta psicossocial no trabalho. Informamos que existe um relato na plataforma relacionado à sua empresa.`,
    'Este aviso não traz o conteúdo do relato, a identidade de quem relatou nem a data.',
    `Para saber mais, acesse o site oficial da ${brandName} e cadastre a empresa com o CNPJ. Não enviamos links por e-mail.`,
    'Se não quiser receber novos avisos, responda a este e-mail pedindo a exclusão.',
    `Equipe ${brandName}`,
  ].join('\n\n'),
};

// Autorização do aviso (revisão do DevOps; contrato do Back 40417ac): p.notice_consent boolean, separado do contato.
// Para empresa vinda da busca por CNPJ (não cadastrada) a pergunta aparece sempre; nunca vai para empresa do diretório.
// Sem "Sim", nenhum aviso sai, nem pelo e-mail da Receita. Na fila da Operação o campo se chama notice_consented.
export const noticeConsentKey = 'notice_consent';
export const noticeConsentQuestion = 'Autorizo a equipe a avisar a empresa, se ela ainda não estiver na plataforma, de que existe um relato, sem o conteúdo, sem o meu nome e sem a data.';
export const noticeConsentMissing = 'Responda se autoriza o aviso à empresa.';
export type NoticeConsent = 'yes' | 'no' | '';

export type Involvement = 'yes' | 'no' | 'unknown' | '';
export const involvementLabels: Record<Exclude<Involvement, ''>, string> = { yes: 'Sim', no: 'Não', unknown: 'Não sei' };

// Contato na empresa em TODA manifestação (decisão do responsável, 2026-11-19; contrato do Back e0f43bd):
// p.notice_contact = { email?, phone?, possibly_involved, consent: true }, pelo menos um entre e-mail e telefone, só com p_share.
export const companyContactPhoneEnabled = true;

// Empresa cadastrada: o contato fica só com a equipe, como segundo canal; a empresa não vê.
// Contato utilizável obrigatório (piloto de 2026-11-30, decisão do responsável repassada pelo Gestor): pelo menos 1
// contato com e-mail ou telefone válido e envolvimento "Não". Para empresa NÃO cadastrada vale sempre (sem contato, a
// manifestação não tem para onde ir; no CNPJ preenchido à mão, provavelmente não há e-mail da Receita). Para empresa
// cadastrada, que recebe pela própria conta, a regra depende desta constante: DESLIGADA por decisão do responsável
// ("contato obrigatório só para não cadastrada", 2026-11-30). Desligada, o contato da cadastrada é opcional.
export const usableContactRequiredForRegistered = false;
export const usableContactRequired = (registered: boolean) => !registered || usableContactRequiredForRegistered;

export const registeredContactTexts = {
  intro: usableContactRequiredForRegistered
    ? `Indique pelo menos um contato da empresa que não esteja envolvido no que você relata, como o RH ou outra área, com e-mail ou telefone. Esse contato fica só com a equipe da ${brandName}, como segundo canal desta manifestação. A empresa não vê o contato que você indicar.`
    : `Se quiser, indique um contato da empresa, como o RH. Esse contato fica só com a equipe da ${brandName}, como segundo canal desta manifestação. A empresa não vê o contato que você indicar. É opcional.`,
  email: usableContactRequiredForRegistered ? 'E-mail de contato na empresa' : 'E-mail de contato na empresa (opcional)',
  phone: usableContactRequiredForRegistered ? 'Telefone de contato na empresa' : 'Telefone de contato na empresa (opcional)',
  consent: noticeTexts.consent,
  missingConsent: 'Para indicar um contato, confirme o uso dele pela equipe.',
};

export interface NoticeContactInput { email: string; phone?: string; involvement: Involvement; consent: boolean }
export interface NoticeContactPayload { email?: string; phone?: string; possibly_involved: boolean; consent: true }

const emailPattern = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const phoneDigits = (value: string) => value.replace(/\D/g, '');
const hasPhone = (input: NoticeContactInput) => companyContactPhoneEnabled && Boolean(phoneDigits(input.phone ?? ''));

// Sem contato, nada a validar (é opcional). Com e-mail ou telefone, pergunta e consentimento são obrigatórios.
export function validateNoticeContact(input: NoticeContactInput, registered = false): string | null {
  const email = input.email.trim();
  if (!email && !hasPhone(input)) return null;
  // Mesmas mensagens do create_complaint (contrato e0f43bd).
  if (email && (email.length > 254 || !emailPattern.test(email))) return 'Informe um e-mail de contato válido.';
  if (hasPhone(input) && !/^\d{10,11}$/.test(phoneDigits(input.phone ?? ''))) return 'Informe um telefone de contato com DDD (10 ou 11 dígitos).';
  if (!input.involvement) return 'Responda se a pessoa desse contato pode estar envolvida no que você relata.';
  if (!input.consent) return registeredContactTexts.missingConsent;
  return null;
}

// "Não sei" conta como possivelmente envolvido (decisão do Gestor em 18/11, coerente com a ADR-0012 D4).
export function noticeContactPayload(input: NoticeContactInput, registered = false): NoticeContactPayload | null {
  const email = input.email.trim();
  if ((!email && !hasPhone(input)) || validateNoticeContact(input, registered)) return null;
  return { ...(email ? { email: email.toLowerCase() } : {}), ...(hasPhone(input) ? { phone: phoneDigits(input.phone ?? '') } : {}), possibly_involved: input.involvement !== 'no', consent: true };
}

export function validateManualCompany(name: string, city: string, state: string): string | null {
  if (name.trim().length < 2 || name.trim().length > 160) return 'Informe o nome da empresa (2 a 160 caracteres).';
  if (city.trim().length < 2 || city.trim().length > 80) return 'Informe o município da empresa.';
  if (!brazilianStates.includes(state.trim().toUpperCase())) return 'Informe a UF da empresa.';
  return null;
}

export interface LookupCompany { name: string; city: string; state: string }
export type LookupOutcome = { kind: 'found'; company: LookupCompany } | { kind: 'manual' };

const text = (value: unknown) => typeof value === 'string' ? value.trim() : '';
const pick = (row: Record<string, unknown>, keys: string[]) => keys.map(key => text(row[key])).find(Boolean) ?? '';

// Contrato da cnpj-lookup (ADR-0017): 200 com status "found" e a lista branca, ou "manual". Qualquer outra coisa vira preenchimento manual.
export function lookupOutcome(status: number, body: unknown): LookupOutcome {
  if (status !== 200 || !body || typeof body !== 'object') return { kind: 'manual' };
  const data = body as Record<string, unknown>;
  if (data.status !== 'found' || !data.company || typeof data.company !== 'object') return { kind: 'manual' };
  const row = data.company as Record<string, unknown>;
  const name = pick(row, ['trade_name', 'nome_fantasia', 'legal_name', 'razao_social', 'name']);
  const city = pick(row, ['city', 'municipio']);
  const state = pick(row, ['state', 'uf']).toUpperCase();
  return name && city && brazilianStates.includes(state) ? { kind: 'found', company: { name, city, state } } : { kind: 'manual' };
}

// Operação
export const opsNoticeReasonLimits = { min: 10, max: 300 };
export function validateOpsReason(reason: string): string | null {
  const length = reason.trim().length;
  return length < opsNoticeReasonLimits.min || length > opsNoticeReasonLimits.max ? 'Informe o motivo (10 a 300 caracteres, sem conteúdo de relato).' : null;
}

export type NoticeStatus = 'approved' | 'sent' | 'rejected' | 'bounced';
// Aviso automático (decisão do responsável em 2026-11-27; contrato do Back 5ddf9ad, migration 20261126130000, lote 5):
// depois da aprovação, o aviso entra na fila e sai pela conta da plataforma, com o texto do Back. O banco marca 'sent'
// ao enviar e 'bounced' na falha definitiva do envio. Um e-mail que volta DEPOIS de enviado o banco não detecta: a
// equipe ainda registra "O e-mail voltou". Com a chave em false, volta o fluxo manual (copiar texto e marcar enviado).
export const automaticNoticeSendEnabled = true;
export const noticeStatusLabels: Record<NoticeStatus, string> = automaticNoticeSendEnabled
  ? { approved: 'Na fila para envio', sent: 'Enviado', rejected: 'Recusado', bounced: 'Voltou' }
  : { approved: 'Aprovado, a enviar', sent: 'Enviado', rejected: 'Recusado', bounced: 'E-mail voltou' };
export const noticeSendStateText: Record<'approved' | 'sent' | 'bounced', string> = {
  approved: 'Na fila para envio. O aviso sai automaticamente pela conta da plataforma; esta tela mostra quando for enviado.',
  sent: 'Enviado pela conta da plataforma.',
  bounced: 'Voltou: o envio falhou de vez ou o e-mail foi devolvido.',
};
export type NoticeTab = 'decide' | 'approved' | 'sent' | 'rejected';
export interface NoticeCandidateState { contactStatus: string; noticeStatus: NoticeStatus | null }

export function noticeTab(row: NoticeCandidateState): NoticeTab {
  if (row.noticeStatus === 'approved') return 'approved';
  if (row.noticeStatus === 'sent' || row.noticeStatus === 'bounced') return 'sent';
  if (row.noticeStatus === 'rejected' || row.contactStatus === 'rejected') return 'rejected';
  return 'decide';
}

export const registrationLabels: Record<string, string> = { pending_check: 'A conferir', pre_registered: 'Pré-cadastrada', registered: 'Cadastrada' };
export const dataSourceLabels: Record<string, string> = { manual: 'Preenchida pelo trabalhador', cnpj_api: 'Consulta de CNPJ', signup: 'Cadastro da empresa' };

// Até 3 contatos da empresa por manifestação (decisão do responsável, 2026-11-26). Cada contato tem e-mail e/ou
// telefone e a própria pergunta de envolvimento ("Não sei" conta como envolvido); o consentimento de uso vale para
// todos; a autorização do aviso continua uma pergunta só. A tela com a lista fica DESLIGADA até o contrato do Back
// (p.notice_contacts): com ela desligada, vale o contrato atual, um contato em p.notice_contact.
export const maxNoticeContacts = 3;
export const multipleNoticeContactsEnabled = true; // ligado em 2026-11-27: lote 5 (20261126120000) aplicado em produção
export interface ExtraNoticeContact { email: string; phone: string; involvement: Involvement }
export const emptyExtraContact = (): ExtraNoticeContact => ({ email: '', phone: '', involvement: '' });
export const contactFilled = (contact: { email: string; phone?: string }) => Boolean(contact.email.trim() || (companyContactPhoneEnabled && phoneDigits(contact.phone ?? '')));

// Mensagens do contato obrigatório. "Sim" e "Não sei" contam como possivelmente envolvido: o contato fica registrado
// para a equipe, que não o usa, e não conta como o contato utilizável.
export const noticeContactRequired = 'Indique pelo menos um contato da empresa, com e-mail ou telefone.';
export const noticeContactUninvolvedRequired = 'Indique ao menos um contato da empresa que não esteja envolvido no que você relata, como o RH ou outra área.';

// Contatos repetidos entre si: e-mail sem diferença de maiúsculas e espaços; telefone só pelos dígitos.
export function duplicateNoticeContact(contacts: { email: string; phone?: string }[]): string | null {
  const seen: { number: number; email: string; phone: string }[] = [];
  for (const [index, contact] of contacts.entries()) {
    if (!contactFilled(contact)) continue;
    const number = index + 1;
    const email = contact.email.trim().toLowerCase();
    const phone = companyContactPhoneEnabled ? phoneDigits(contact.phone ?? '') : '';
    const sameEmail = email ? seen.find(item => item.email === email) : undefined;
    if (sameEmail) return `Contato ${number}: o e-mail é o mesmo do contato ${sameEmail.number}.`;
    const samePhone = phone ? seen.find(item => item.phone === phone) : undefined;
    if (samePhone) return `Contato ${number}: o telefone é o mesmo do contato ${samePhone.number}.`;
    seen.push({ number, email, phone });
  }
  return null;
}

/** Valida o primeiro contato (regra atual) e os adicionais, com o número do contato na mensagem. */
export function validateNoticeContacts(first: NoticeContactInput, extras: ExtraNoticeContact[], registered = false): string | null {
  const required = usableContactRequired(registered);
  if (!contactFilled(first) && !extras.some(contactFilled)) return required ? noticeContactRequired : null;
  const firstProblem = validateNoticeContact(first, registered);
  if (firstProblem) return extras.some(contactFilled) && firstProblem !== registeredContactTexts.missingConsent ? `Contato 1: ${firstProblem}` : firstProblem;
  for (const [index, extra] of extras.entries()) {
    if (!contactFilled(extra)) continue;
    const problem = validateNoticeContact({ ...extra, consent: first.consent }, registered);
    if (problem) return problem === registeredContactTexts.missingConsent ? problem : `Contato ${index + 2}: ${problem}`;
  }
  const duplicate = duplicateNoticeContact([first, ...extras]);
  if (duplicate) return duplicate;
  if (required && ![first, ...extras].some(contact => contactFilled(contact) && contact.involvement === 'no')) return noticeContactUninvolvedRequired;
  return null;
}

/** Lista para p.notice_contacts (contrato futuro): só os contatos preenchidos e válidos, até 3, na ordem da tela. */
export function noticeContactsPayload(first: NoticeContactInput, extras: ExtraNoticeContact[], registered = false): NoticeContactPayload[] {
  if (validateNoticeContacts(first, extras, registered)) return [];
  return [first, ...extras.map(extra => ({ ...extra, consent: first.consent }))]
    .map(contact => noticeContactPayload(contact, registered))
    .filter((contact): contact is NoticeContactPayload => Boolean(contact))
    .slice(0, maxNoticeContacts);
}
// Consentimento com 2 ou 3 contatos: mesma regra no plural (texto passado pelo Gestor em 2026-11-26; em revisão jurídica).
export const noticeContactsConsentPlural = `Concordo que a equipe da ${brandName} use estes contatos como segundo canal com a empresa nesta manifestação. A empresa não vê estes contatos.`;
export const contactsConsentText = (filledCount: number) => filledCount > 1 ? noticeContactsConsentPlural : noticeTexts.consent;