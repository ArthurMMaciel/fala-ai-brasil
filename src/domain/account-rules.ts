// Regras puras do cadastro real (ADR-0009 v2); sem dependência de rede para permitir testes.
export type ProfileType = "worker" | "company" | "partner" | "sponsor";
export const registrableProfiles: ProfileType[] = ["worker", "company", "partner", "sponsor"];
export const minPasswordLength = 8;

// Regras de senha do cadastro, na ordem exibida ao usuário. "match" compara com a confirmação.
export type PasswordRuleId = "length" | "upper" | "lower" | "number" | "special" | "match";
export const passwordRules: { id: PasswordRuleId; label: string }[] = [
  { id: "length", label: `Pelo menos ${minPasswordLength} caracteres` },
  { id: "upper", label: "Uma letra maiúscula" },
  { id: "lower", label: "Uma letra minúscula" },
  { id: "number", label: "Um número" },
  { id: "special", label: "Um caractere especial (! @ # $ %)" },
  { id: "match", label: "Senha e confirmação iguais" },
];

export function passwordChecks(password: string, confirm: string): Record<PasswordRuleId, boolean> {
  return {
    length: password.length >= minPasswordLength,
    upper: /[A-Z]/.test(password),
    lower: /[a-z]/.test(password),
    number: /\d/.test(password),
    special: /[^A-Za-z0-9\s]/.test(password),
    match: password.length > 0 && password === confirm,
  };
}

export type StreetType = "street" | "avenue" | "alley" | "boulevard" | "square" | "road" | "highway" | "other";
export const streetTypeLabels: Record<StreetType, string> = {
  street: "Rua",
  avenue: "Avenida",
  alley: "Travessa",
  boulevard: "Alameda",
  square: "Praça",
  road: "Estrada",
  highway: "Rodovia",
  other: "Outro",
};

export const brazilianStates = ["AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO"];

export function onlyDigits(value: string): string {
  return value.replace(/\D/g, "");
}

// Máscara progressiva para digitação: aceita colagem com ou sem pontuação.
export function maskCpf(value: string): string {
  const d = onlyDigits(value).slice(0, 11);
  return d.replace(/^(\d{3})(\d)/, "$1.$2").replace(/^(\d{3})\.(\d{3})(\d)/, "$1.$2.$3").replace(/\.(\d{3})(\d{1,2})$/, ".$1-$2");
}

// CNPJ alfanumérico (Receita Federal, a partir de julho de 2026): 12 posições de 0-9/A-Z e 2 dígitos verificadores.
// CNPJs só numéricos continuam válidos. Guardamos sem pontuação e em maiúsculas.
export function normalizeCnpj(value: string): string {
  return value.toUpperCase().replace(/[^0-9A-Z]/g, "");
}

export function maskCnpj(value: string): string {
  const raw = normalizeCnpj(value);
  const base = raw.slice(0, 12);
  const dv = raw.slice(12).replace(/\D/g, "").slice(0, 2);
  const c = base + dv;
  const parts = [c.slice(0, 2), c.slice(2, 5), c.slice(5, 8), c.slice(8, 12), c.slice(12, 14)];
  let out = parts[0];
  if (parts[1]) out += "." + parts[1];
  if (parts[2]) out += "." + parts[2];
  if (parts[3]) out += "/" + parts[3];
  if (parts[4]) out += "-" + parts[4];
  return out;
}

// Telefones brasileiros: DDD válido + 8 dígitos (fixo, começa com 2 a 5) ou 9 dígitos (celular, começa com 9).
const validDdds = new Set([11, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 24, 27, 28, 31, 32, 33, 34, 35, 37, 38, 41, 42, 43, 44, 45, 46, 47, 48, 49, 51, 53, 54, 55, 61, 62, 63, 64, 65, 66, 67, 68, 69, 71, 73, 74, 75, 77, 79, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92, 93, 94, 95, 96, 97, 98, 99]);

export function normalizePhone(value: string): string {
  let digits = onlyDigits(value);
  if ((digits.length === 12 || digits.length === 13) && digits.startsWith("55")) digits = digits.slice(2);
  return digits;
}

export function phoneKind(value: string): "mobile" | "landline" | null {
  const digits = normalizePhone(value);
  if (!validDdds.has(Number(digits.slice(0, 2)))) return null;
  const local = digits.slice(2);
  if (/^(\d)\1+$/.test(local)) return null;
  if (local.length === 9 && local[0] === "9") return "mobile";
  if (local.length === 8 && /^[2-5]/.test(local)) return "landline";
  return null;
}

export function isValidPhone(value: string, kind: "mobile" | "landline" | "any" = "any"): boolean {
  const found = phoneKind(value);
  return found !== null && (kind === "any" || found === kind);
}

export function maskPhone(value: string): string {
  const d = normalizePhone(value).slice(0, 11);
  if (d.length <= 2) return d.length ? `(${d}` : "";
  const ddd = d.slice(0, 2), local = d.slice(2);
  const mobile = local[0] === "9";
  const head = mobile ? local.slice(0, 5) : local.slice(0, 4);
  const tail = mobile ? local.slice(5, 9) : local.slice(4, 8);
  return `(${ddd}) ${head}${tail ? "-" + tail : ""}`;
}

function allSameDigit(digits: string): boolean {
  return /^(\d)\1+$/.test(digits);
}

export function isValidCpf(value: string): boolean {
  const cpf = onlyDigits(value);
  if (cpf.length !== 11 || allSameDigit(cpf)) return false;
  const check = (length: number) => {
    let sum = 0;
    for (let i = 0; i < length; i++) sum += Number(cpf[i]) * (length + 1 - i);
    const rest = (sum * 10) % 11;
    return rest === 10 ? 0 : rest;
  };
  return check(9) === Number(cpf[9]) && check(10) === Number(cpf[10]);
}

export function isValidCnpj(value: string): boolean {
  const cnpj = normalizeCnpj(value);
  if (!/^[0-9A-Z]{12}\d{2}$/.test(cnpj) || /^(.)\1+$/.test(cnpj)) return false;
  // Cada caractere vale o código ASCII menos 48 (0-9 → 0-9, A → 17, ..., Z → 42), como no cálculo da Receita.
  const charValue = (char: string) => char.charCodeAt(0) - 48;
  const check = (length: number) => {
    const weights = length === 12 ? [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2] : [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    const sum = weights.reduce((total, weight, i) => total + charValue(cnpj[i]) * weight, 0);
    const rest = sum % 11;
    return rest < 2 ? 0 : 11 - rest;
  };
  return check(12) === Number(cnpj[12]) && check(13) === Number(cnpj[13]);
}

// ViaCEP devolve "Avenida Paulista"; o banco guarda tipo e nome separados.
const streetPrefixes: [RegExp, StreetType][] = [
  [/^(rua|r\.)\s+/i, "street"],
  [/^(avenida|av\.?)\s+/i, "avenue"],
  [/^(travessa|tv\.?)\s+/i, "alley"],
  [/^(alameda|al\.?)\s+/i, "boulevard"],
  [/^(praça|praca|pç\.?)\s+/i, "square"],
  [/^(estrada|est\.?)\s+/i, "road"],
  [/^(rodovia|rod\.?)\s+/i, "highway"],
];

export function splitStreet(value: string): { streetType: StreetType; streetName: string } | null {
  const text = value.trim();
  for (const [pattern, streetType] of streetPrefixes) {
    if (pattern.test(text)) return { streetType, streetName: text.replace(pattern, "").trim() };
  }
  return null;
}

export interface AddressInput {
  zipCode: string;
  streetType: string;
  streetName: string;
  number: string;
  complement?: string;
  neighborhood?: string;
  city: string;
  state: string;
}

export interface RegistrationInput {
  type: ProfileType;
  email: string;
  password: string;
  confirm: string;
  name: string;
  tradeName?: string;
  cpf?: string;
  phone?: string;
  cnpj?: string;
  documentType?: string;
  document?: string;
  specialty?: string;
  description?: string;
  // Parceiro: contato público obrigatório (decisão do responsável, 2026-11-18). Ver partnerContactKeys.
  contactEmail?: string;
  contactPhone?: string;
  planId?: string;
  subscriptionMode?: string;
  address: AddressInput;
}

export function validateAddress(address: AddressInput): string | null {
  if (onlyDigits(address.zipCode).length !== 8) return "Informe um CEP com 8 dígitos.";
  if (!Object.prototype.hasOwnProperty.call(streetTypeLabels, address.streetType)) return "Selecione o tipo de logradouro.";
  if (!address.streetName.trim() || !address.number.trim()) return "Preencha o nome do logradouro e o número. Somente complemento e bairro são opcionais.";
  if (!address.city.trim()) return "Informe a cidade.";
  if (!brazilianStates.includes(address.state.trim().toUpperCase())) return "Selecione a UF.";
  return null;
}

// Contato público do parceiro (e-mail e telefone), obrigatório no cadastro e editável no Meu perfil.
// Contrato final do Back (96bf1c3, migration 20261118150000): contact_email e contact_phone obrigatórios no signup de parceiro.
// Sempre enviados: antes da migration, o create_profile atual (20261109140000) lê cada campo pelo nome e ignora as duas chaves.
// No perfil, a tela esconde os campos enquanto as colunas não existirem.
export const partnerContactKeys = { email: "contact_email", phone: "contact_phone" } as const;

export function validatePartnerContact(email: string, phone: string): string | null {
  if (email.trim().length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email.trim())) return "Informe um e-mail de contato válido.";
  if (!isValidPhone(phone)) return "Informe um telefone de contato com DDD: celular com 9 dígitos ou fixo com 8.";
  return null;
}

export function partnerContactPayload(email: string, phone: string): Record<string, string> {
  return { [partnerContactKeys.email]: email.trim().toLowerCase(), [partnerContactKeys.phone]: normalizePhone(phone) };
}

// Retorna a primeira mensagem de erro para exibir ao usuário, ou null se válido.
export function validateRegistration(input: RegistrationInput): string | null {
  if (!registrableProfiles.includes(input.type)) return "Este tipo de conta ainda não está disponível para cadastro.";
  if (!input.name.trim()) return input.type === "company" ? "Informe a razão social." : "Informe o nome.";
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(input.email.trim())) return "Informe um e-mail válido.";
  if (input.type === "worker" && !isValidCpf(input.cpf ?? "")) return "Informe um CPF válido.";
  if (input.type === "worker" && !isValidPhone(input.phone ?? "")) return "Informe um telefone com DDD: celular com 9 dígitos ou fixo com 8.";
  if ((input.type === "company" || input.type === "sponsor") && !isValidCnpj(input.cnpj ?? "")) return "Informe um CNPJ válido.";
  if (input.type === "partner") {
    if (input.documentType === "cpf" ? !isValidCpf(input.document ?? "") : input.documentType === "cnpj" ? !isValidCnpj(input.document ?? "") : true) {
      return "Informe um CPF ou CNPJ válido.";
    }
    if (!input.specialty?.trim()) return "Informe sua especialidade.";
    if ((input.description ?? "").length > 2000) return "A descrição pode ter até 2.000 caracteres.";
    const contact = validatePartnerContact(input.contactEmail ?? "", input.contactPhone ?? "");
    if (contact) return contact;
  }
  const addressError = validateAddress(input.address);
  if (addressError) return addressError;
  if (signupAsksPlan(input.type) && (!input.planId || !input.subscriptionMode)) return "Selecione um plano e uma modalidade.";
  const checks = passwordChecks(input.password, input.confirm);
  if (input.password.length < minPasswordLength) return `A senha precisa ter pelo menos ${minPasswordLength} caracteres.`;
  const missing = passwordRules.filter(rule => rule.id !== "match" && !checks[rule.id]).map(rule => rule.label.toLowerCase());
  if (missing.length) return `A senha precisa ter: ${missing.join(", ")}.`;
  if (!checks.match) return "A confirmação de senha precisa ser igual à senha informada.";
  return null;
}

// Conta da empresa gratuita (decisão do responsável em 2026-11-27): o cadastro da empresa deixa de pedir plano e
// modalidade e não manda plan_id/subscription_mode. Só ligar junto com a migration do Back em que create_profile deixa
// de criar assinatura para 'company' (aplicada em produção); antes disso o banco recusa o cadastro sem plano.
export const companySignupWithoutPlan = true;
export function signupAsksPlan(type: RegistrationInput["type"]): boolean {
  return type !== "worker" && !(companySignupWithoutPlan && type === "company");
}

// Monta o payload esperado por private.create_profile (nomes de banco em inglês).
export function buildProfilePayload(input: RegistrationInput): Record<string, unknown> {
  const address = {
    zip_code: onlyDigits(input.address.zipCode),
    street_type: input.address.streetType,
    street_name: input.address.streetName.trim(),
    number: input.address.number.trim(),
    complement: input.address.complement?.trim() || undefined,
    neighborhood: input.address.neighborhood?.trim() || undefined,
    city: input.address.city.trim(),
    state: input.address.state.trim().toUpperCase(),
  };
  const plan = signupAsksPlan(input.type) ? { plan_id: input.planId, subscription_mode: input.subscriptionMode } : {};
  switch (input.type) {
    case "worker":
      return { full_name: input.name.trim(), cpf: onlyDigits(input.cpf ?? ""), phone: normalizePhone(input.phone ?? ""), address };
    case "company":
      return { legal_name: input.name.trim(), trade_name: input.tradeName?.trim() || undefined, cnpj: normalizeCnpj(input.cnpj ?? ""), address, ...plan };
    case "partner":
      return {
        display_name: input.name.trim(),
        document_type: input.documentType,
        document: input.documentType === "cnpj" ? normalizeCnpj(input.document ?? "") : onlyDigits(input.document ?? ""),
        specialty: input.specialty?.trim(),
        description: input.description?.trim() || undefined,
        ...partnerContactPayload(input.contactEmail ?? "", input.contactPhone ?? ""),
        address,
        ...plan,
      };
    case "sponsor":
      return { name: input.name.trim(), cnpj: normalizeCnpj(input.cnpj ?? ""), address, ...plan };
  }
}

const authMessages: Record<string, string> = {
  email_not_confirmed: "Confirme seu e-mail antes de entrar. Procure a mensagem de confirmação na sua caixa de entrada.",
  invalid_credentials: "E-mail ou senha incorretos.",
  user_already_exists: "Já existe uma conta com este e-mail. Entre e adicione este perfil pela sua conta.",
  email_exists: "Já existe uma conta com este e-mail. Entre e adicione este perfil pela sua conta.",
  weak_password: "Escolha uma senha mais forte: maiúscula, minúscula, número e caractere especial.",
  over_email_send_rate_limit: "Muitos e-mails enviados em pouco tempo. Aguarde alguns minutos e tente de novo.",
  over_request_rate_limit: "Muitas tentativas em pouco tempo. Aguarde alguns minutos e tente de novo.",
  email_send_failed: "Não conseguimos enviar o e-mail de confirmação agora. Nenhuma conta foi criada; tente novamente em alguns minutos.",
  signup_disabled: "O cadastro está temporariamente indisponível.",
  // O gatilho de cadastro recusou os dados (CPF/CNPJ com dígito inválido, entre outros): o Auth devolve 500 sem a mensagem do banco.
  profile_rejected: "Não foi possível concluir o cadastro. Confira o CPF/CNPJ e os demais dados.",
  unexpected_failure: "Não foi possível concluir o cadastro. Confira os dados e tente novamente.",
};

/** Código do erro do signUp: separa falha de SMTP e recusa do gatilho de cadastro, que chegam como 500 genérico. */
export function signUpErrorCode(error: { code?: string; message: string }): string | undefined {
  if (/sending confirmation email/i.test(error.message)) return "email_send_failed";
  if (/database error saving new user/i.test(error.message)) return "profile_rejected";
  return error.code;
}

export function authErrorMessage(code: string | undefined): string {
  return (code && authMessages[code]) || "Não foi possível concluir agora. Tente novamente em instantes.";
}

export function appRoleFor(type: ProfileType): "worker" | "admin" | "commercial" {
  if (type === "worker") return "worker";
  // No portal legado, a conta de empresa usa o papel "admin" do painel empresarial.
  return type === "company" ? "admin" : "commercial";
}

export const profileLabels: Record<ProfileType, string> = {
  worker: "Trabalhador",
  company: "Empresa",
  partner: "Parceiro",
  sponsor: "Patrocinador",
};

export function isDemoEmail(email: string): boolean {
  return email.trim().toLowerCase().endsWith("@escutaai.demo");
}

// Campanhas de patrocínio: o tipo vem do plano contratado (migration mvp_campanhas_patrocinador).
export type CampaignKind = "content" | "event" | "study";
export type CampaignStatus = "draft" | "submitted" | "approved" | "rejected";
export const campaignKindLabels: Record<CampaignKind, string> = { content: "Conteúdo patrocinado", event: "Evento", study: "Estudo público" };
export const campaignStatusLabels: Record<CampaignStatus, string> = { draft: "Rascunho", submitted: "Em revisão", approved: "Aprovada", rejected: "Recusada" };

export function campaignKindForPlan(planId: string | undefined): CampaignKind | null {
  return planId === "sponsor-content" ? "content" : planId === "sponsor-event" ? "event" : planId === "sponsor-study" ? "study" : null;
}

export interface CampaignInput {
  title: string;
  description: string;
  ctaUrl?: string;
  startsAt: string;
  endsAt: string;
}

export function isActiveCampaign(campaign: { status: CampaignStatus; endsAt: string }, today: string): boolean {
  return campaign.status !== "rejected" && campaign.endsAt >= today;
}

export function validateCampaign(input: CampaignInput, today: string): string | null {
  if (input.title.trim().length < 3) return "Dê um título com pelo menos 3 caracteres.";
  if (input.description.trim().length < 10) return "Descreva a campanha com pelo menos 10 caracteres.";
  if (input.description.length > 2000) return "A descrição pode ter até 2.000 caracteres.";
  if (input.ctaUrl?.trim() && !/^https:\/\/\S+$/.test(input.ctaUrl.trim())) return "O link precisa começar com https://.";
  if (!/^\d{4}-\d{2}-\d{2}$/.test(input.startsAt) || !/^\d{4}-\d{2}-\d{2}$/.test(input.endsAt)) return "Informe início e fim da campanha.";
  if (input.startsAt < today) return "O início precisa ser hoje ou depois.";
  if (input.endsAt < input.startsAt) return "O fim precisa ser igual ou posterior ao início.";
  return null;
}

// Conteúdos do parceiro (planos Profissional e Nacional): foto no Storage ou vídeo por link do YouTube/Vimeo.
// Destaque no Hub libera o que Profissional e Nacional liberavam (lote 7); os antigos ficam para dados antigos.
export const contentPlanIds = ["partner-highlight", "partner-professional", "partner-national"];
export function planIncludesContent(planId: string | null | undefined): boolean {
  return Boolean(planId && contentPlanIds.includes(planId));
}

export function isAllowedVideoUrl(value: string): boolean {
  try {
    const url = new URL(value.trim());
    return url.protocol === "https:" && /(^|\.)(youtube\.com|youtu\.be|vimeo\.com)$/.test(url.hostname);
  } catch {
    return false;
  }
}

export interface ContentInput { kind: "image" | "video"; title: string; caption: string; videoUrl?: string; hasFile?: boolean }
export function validateContent(input: ContentInput): string | null {
  const title = input.title.trim();
  if (!title) return "Dê um título ao conteúdo.";
  if (title.length > 120) return "O título pode ter até 120 caracteres.";
  if (input.caption.length > 1000) return "A descrição pode ter até 1.000 caracteres.";
  if (input.kind === "image" && !input.hasFile) return "Escolha uma foto.";
  if (input.kind === "video" && !isAllowedVideoUrl(input.videoUrl ?? "")) return "Use um link https do YouTube ou do Vimeo.";
  return null;
}

// Contato da empresa: opcional; telefone com DDD (10 ou 11 dígitos).
export function validateCompanyContact(email: string, phone: string): string | null {
  const mail = email.trim();
  if (mail && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(mail)) return "Informe um e-mail válido ou deixe em branco.";
  if (phone.trim() && !isValidPhone(phone)) return "Confira o telefone: DDD + celular com 9 dígitos (começando com 9) ou fixo com 8. Ou deixe em branco.";
  return null;
}

export function whatsappLink(phone: string): string {
  return `https://wa.me/55${onlyDigits(phone)}`;
}

export function formatPhone(phone: string): string {
  return maskPhone(phone);
}
