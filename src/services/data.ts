import { isAccountServiceConfigured, supabase, type AuthResult } from "./account";
import type { VerificationStatus } from "../domain/representatives";
import { normalizeCnpj, onlyDigits, partnerContactKeys, partnerContactPayload, validatePartnerContact, type CampaignKind, type ContentInput } from "../domain/account-rules";
import { partnerMediaBucket } from "./account";
import { compareTimeline } from "../domain/complaint-status";
import { noticeConsentKey } from "../domain/company-notice";

// Acesso aos dados do modelo v3 (manifestações, Hub, landing). Regras e privacidade ficam no banco (RLS e funções).
// "shared" = liberada para a empresa após revisão da equipe (ADR-0010).
export type ComplaintStatusDb = "received" | "in_review" | "adjustment_requested" | "held" | "shared" | "answer_in_review" | "answered" | "closed" | "canceled";
export type ComplaintFeedback = "yes" | "partial" | "no";

export function rpcError(error: { code?: string; message: string }, fallback: string): string {
  return error.code === "P0001" ? error.message : fallback;
}

export interface DirectoryCompany { id: string; name: string; city: string; state: string }

export async function listCompanyDirectory(): Promise<DirectoryCompany[]> {
  const { data } = await supabase().rpc("list_company_directory");
  return (data ?? []) as DirectoryCompany[];
}

// Empresas das manifestações do próprio trabalhador, inclusive pré-cadastradas, que não estão no diretório
// (my_complaint_companies, migration 20261118130000). Sem a função, ou com erro, devolve [] e vale só o diretório.
export async function listMyComplaintCompanies(): Promise<DirectoryCompany[]> {
  const { data, error } = await supabase().rpc("my_complaint_companies");
  if (error) return [];
  return (data ?? []).map((row: { company_id: string; name: string; city: string | null; state: string | null }) => ({ id: row.company_id, name: row.name, city: row.city ?? "", state: row.state ?? "" }));
}

// Diretório + empresas das próprias manifestações; a da manifestação prevalece (traz o nome que o trabalhador informou).
export function mergeCompanies(directory: DirectoryCompany[], mine: DirectoryCompany[]): Map<string, DirectoryCompany> {
  const map = new Map(directory.map(company => [company.id, company]));
  for (const company of mine) map.set(company.id, company);
  return map;
}

export interface WorkerComplaint {
  id: string; protocol: string; companyId: string; category: string; title: string; status: ComplaintStatusDb;
  feedback: ComplaintFeedback | null; createdAt: string; incidentPeriod: string | null; recurrence: string | null; expectedOutcomes: string[];
  // Risco imediato informado (ADR-0029, lote 9). Ausente quando o banco ainda não tem a coluna.
  immediateRisk?: boolean;
}

export async function listWorkerComplaints(): Promise<WorkerComplaint[]> {
  const base = "id, protocol, company_id, category, title, status, worker_feedback, created_at, incident_period, recurrence, expected_outcomes";
  // immediate_risk vem com o lote 9 (ADR-0029); sem a coluna, a lista sai como antes e o botão de risco não aparece.
  const withRisk = await supabase().from("complaints").select(`${base}, immediate_risk`).order("created_at", { ascending: false });
  const rows = withRisk.error && missingColumn(withRisk.error) ? (await supabase().from("complaints").select(base).order("created_at", { ascending: false })).data : withRisk.data;
  return ((rows ?? []) as Record<string, any>[]).map(row => ({ id: row.id, protocol: row.protocol, companyId: row.company_id, category: row.category, title: row.title, status: row.status, feedback: row.worker_feedback, createdAt: row.created_at, incidentPeriod: row.incident_period, recurrence: row.recurrence, expectedOutcomes: row.expected_outcomes ?? [], ...("immediate_risk" in row ? { immediateRisk: row.immediate_risk === true } : {}) }));
}

export interface TimelineItem { summarySource?: "team" | "ai" | null; workerSummary?: string | null; releasedAt?: string | null; summaryCorrectedAt?: string | null; id?: string; kind: "event" | "response" | "response_review"; status: ComplaintStatusDb | null; actor: "worker" | "company" | "platform"; content: string; createdAt: string }
export interface WorkerComplaintDetail { original: string; shared: string | null; timeline: TimelineItem[] }

export async function loadWorkerComplaintDetail(id: string): Promise<WorkerComplaintDetail> {
  const db = supabase();
  const [original, shared, events, responses] = await Promise.all([
    db.from("complaint_originals").select("original_content").eq("complaint_id", id).maybeSingle(),
    db.from("complaint_shared_versions").select("shared_content").eq("complaint_id", id).maybeSingle(),
    db.from("complaint_events").select("id, status, actor, note, created_at").eq("complaint_id", id),
    db.from("company_responses").select("id, content, created_at, review_status, worker_summary, released_at, summary_corrected_at, summary_source").eq("complaint_id", id),
  ]);
  // summary_source vem com o lote 9 (ADR-0029); sem a coluna, lê como antes.
  const responseRows = responses.error && missingColumn(responses.error)
    ? (await db.from("company_responses").select("id, content, created_at, review_status, worker_summary, released_at, summary_corrected_at").eq("complaint_id", id)).data
    : responses.data;
  return { original: original.data?.original_content ?? "", shared: shared.data?.shared_content ?? null, timeline: workerTimeline(events.data ?? [], (responseRows ?? []) as Record<string, any>[]) };
}

// Linha do tempo do trabalhador: eventos e respostas liberadas, em ordem. Também usada no acompanhamento anônimo.
export function workerTimeline(events: Record<string, any>[], responses: Record<string, any>[]): TimelineItem[] {
  return [
    ...events.map(row => ({ id: row.id, kind: "event" as const, status: row.status, actor: row.actor, content: row.note, createdAt: row.created_at })),
    // Só respostas liberadas ao trabalhador (ADR-0013); antes da 20261109180000 todas chegam como released.
    // Para o trabalhador, a resposta entra na linha do tempo quando a equipe libera.
    ...responses.filter(row => !row.review_status || row.review_status === "released").map(row => ({ id: row.id, kind: "response" as const, status: null, actor: "company" as const, content: row.content, createdAt: row.released_at ?? row.created_at, workerSummary: row.worker_summary ?? null, releasedAt: row.released_at ?? null, summaryCorrectedAt: row.summary_corrected_at ?? null, summarySource: row.summary_source === "ai" ? "ai" as const : row.summary_source === "team" ? "team" as const : null })),
  ].sort(compareTimeline);
}

export interface NewComplaintInput {
  companyId: string; category: string; title: string; original: string; shared: string;
  incidentPeriod?: string; recurrence?: string; expectedOutcomes: string[];
  // ADR-0023 (contrato final): empresa fora da base vai por CNPJ; company_manual quando a cnpj-lookup não respondeu found.
  companyCnpj?: string; companyManual?: { name: string; city: string; state: string } | null;
  // E-mail para o aviso; só vai com a versão compartilhável.
  noticeContact?: { email?: string; phone?: string; possibly_involved: boolean; consent: true } | null;
  // Até 3 contatos (contrato 03847ae): vai em notice_contacts e, nesse caso, notice_contact não vai (o banco recusa os dois).
  noticeContacts?: { email?: string; phone?: string; possibly_involved: boolean; consent: true }[] | null;
  // Aceite do aviso, só para empresa não cadastrada (chave provisória em noticeConsentKey).
  noticeConsent?: boolean | null;
}

// company_id (cadastrada) OU company_cnpj (+ company_manual), nunca os dois.
export function complaintCompanyPayload(input: Pick<NewComplaintInput, "companyId" | "companyCnpj" | "companyManual">): Record<string, unknown> {
  if (input.companyId) return { company_id: input.companyId };
  const manual = input.companyManual ? { company_manual: { name: input.companyManual.name.trim(), city: input.companyManual.city.trim(), state: input.companyManual.state.trim().toUpperCase() } } : {};
  return { company_cnpj: normalizeCnpj(input.companyCnpj ?? ""), ...manual };
}

// Corpo "p" do create_complaint. O envio anônimo (ADR-0030) manda o mesmo corpo à Edge Function anon-complaint.
export function complaintPayload(input: NewComplaintInput, share: boolean): Record<string, unknown> {
  return { ...complaintCompanyPayload(input), category: input.category, title: input.title.trim(), original_content: input.original.trim(), shared_content: share ? input.shared.trim() : null, incident_period: input.incidentPeriod, recurrence: input.recurrence, expected_outcomes: input.expectedOutcomes, ...(share && input.noticeContacts?.length ? { notice_contacts: input.noticeContacts } : share && input.noticeContact ? { notice_contact: input.noticeContact } : {}), ...(share && typeof input.noticeConsent === "boolean" ? { [noticeConsentKey]: input.noticeConsent } : {}) };
}

export async function createWorkerComplaint(input: NewComplaintInput, share: boolean): Promise<AuthResult<string>> {
  const { data, error } = await supabase().rpc("create_complaint", { p: complaintPayload(input, share), p_share: share });
  return error ? { ok: false, message: rpcError(error, "Não foi possível registrar a manifestação. Tente novamente.") } : { ok: true, value: data as string };
}

export async function shareWorkerComplaint(id: string, shared: string): Promise<AuthResult<null>> {
  const { error } = await supabase().rpc("share_complaint", { p_id: id, p_shared: shared.trim() });
  return error ? { ok: false, message: rpcError(error, "Não foi possível compartilhar agora.") } : { ok: true, value: null };
}

export async function closeWorkerComplaint(id: string, feedback: ComplaintFeedback | null): Promise<AuthResult<null>> {
  const { error } = await supabase().rpc("close_complaint", { p_id: id, p_feedback: feedback });
  return error ? { ok: false, message: rpcError(error, "Não foi possível encerrar agora.") } : { ok: true, value: null };
}

export interface CompanyComplaint {
  id: string; protocol: string; category: string; title: string; status: ComplaintStatusDb; shared: string;
  createdAt: string; responses: number; lastResponseAt: string | null; feedback: ComplaintFeedback | null;
}

export async function listCompanyComplaints(): Promise<CompanyComplaint[]> {
  const { data } = await supabase().rpc("list_company_complaints");
  return (data ?? []).map((row: { id: string; protocol: string; category: string; title: string; status: ComplaintStatusDb; shared_content: string; created_at: string; responses: number; last_response_at: string | null; worker_feedback: ComplaintFeedback | null }) => ({ id: row.id, protocol: row.protocol, category: row.category, title: row.title, status: row.status, shared: row.shared_content, createdAt: row.created_at, responses: row.responses, lastResponseAt: row.last_response_at, feedback: row.worker_feedback }));
}

export async function loadCompanyTimeline(id: string): Promise<TimelineItem[]> {
  const { data } = await supabase().rpc("get_company_complaint_timeline", { p_id: id });
  return (data ?? []).map((row: { kind: TimelineItem["kind"]; status: ComplaintStatusDb | null; actor: TimelineItem["actor"]; content: string; created_at: string }) => ({ kind: row.kind, status: row.status, actor: row.actor, content: row.content, createdAt: row.created_at }));
}

export async function respondCompanyComplaint(id: string, content: string): Promise<AuthResult<null>> {
  const { error } = await supabase().rpc("respond_complaint", { p_id: id, p_content: content.trim() });
  return error ? { ok: false, message: rpcError(error, "Não foi possível enviar a resposta.") } : { ok: true, value: null };
}

// Responsividade (TASK-0036): faixas, em ordem de nome, sem contagem nem posição. Substitui company_ranking.
export interface ResponsivenessRow { companyId: string; name: string; city: string; state: string; responseBand: string | null; responseTimeBand: string | null; satisfactionBand: string | null; isMine: boolean }

export async function listCompanyResponsiveness(): Promise<ResponsivenessRow[]> {
  const { data } = await supabase().rpc("company_responsiveness");
  return (data ?? []).map((row: { company_id: string; name: string; city: string; state: string; response_band: string | null; response_time_band: string | null; satisfaction_band: string | null; is_mine: boolean }) => ({ companyId: row.company_id, name: row.name, city: row.city, state: row.state, responseBand: row.response_band, responseTimeBand: row.response_time_band, satisfactionBand: row.satisfaction_band, isMine: row.is_mine }));
}

// Números exatos só da própria empresa (my_company_responsiveness); vazio para quem não é de empresa.
export interface MyResponsiveness { companyId: string; name: string; released: number; answered: number; responseRate: number | null; avgFirstResponseHours: number | null; responseBand: string | null; responseTimeBand: string | null; listed: boolean }

export async function loadMyCompanyResponsiveness(): Promise<MyResponsiveness[]> {
  const { data } = await supabase().rpc("my_company_responsiveness");
  return (data ?? []).map((row: { company_id: string; name: string; released: number; answered: number; response_rate: number | null; avg_first_response_hours: number | null; response_band: string | null; response_time_band: string | null; listed: boolean }) => ({ companyId: row.company_id, name: row.name, released: row.released, answered: row.answered, responseRate: row.response_rate, avgFirstResponseHours: row.avg_first_response_hours, responseBand: row.response_band, responseTimeBand: row.response_time_band, listed: row.listed }));
}

export async function requestPartner(partnerId: string): Promise<AuthResult<null>> {
  const { error } = await supabase().rpc("company_request_partner", { p_partner: partnerId });
  return error ? { ok: false, message: rpcError(error, "Não foi possível registrar o interesse.") } : { ok: true, value: null };
}

export type ConnectionStage = "company_interest" | "partner_contacted" | "client";
export interface PartnerCompany { id: string; name: string; legalName: string; city: string; state: string; stage: ConnectionStage | null; contactEmail: string | null; contactPhone: string | null }

export async function listPartnerCompanies(): Promise<PartnerCompany[]> {
  const { data } = await supabase().rpc("list_partner_companies");
  return (data ?? []).map((row: { id: string; name: string; legal_name: string; city: string; state: string; stage: ConnectionStage | null; contact_email: string | null; contact_phone: string | null }) => ({ id: row.id, name: row.name, legalName: row.legal_name, city: row.city, state: row.state, stage: row.stage, contactEmail: row.contact_email, contactPhone: row.contact_phone }));
}

export async function setPartnerConnection(companyId: string, stage: Exclude<ConnectionStage, "company_interest">): Promise<AuthResult<null>> {
  const { error } = await supabase().rpc("partner_set_connection", { p_company: companyId, p_stage: stage });
  return error ? { ok: false, message: rpcError(error, "Não foi possível atualizar agora.") } : { ok: true, value: null };
}

export interface PartnerProfileData { displayName: string; specialty: string; description: string | null; city: string; state: string; contactEmail?: string; contactPhone?: string }

// Contato público do parceiro (contrato final do Back, 96bf1c3): lido da própria linha em partners e gravado só pela
// RPC update_partner_contact (as duas obrigatórias). Sem a migration 20261118150000, as colunas e a RPC não existem:
// o perfil carrega sem o contato e os campos não aparecem (contactEmail fica undefined).
const missingColumn = (error: { code?: string; message?: string }) => error.code === "42703" || error.code === "PGRST204" || /column .* does not exist/i.test(error.message ?? "");

export async function updatePartnerProfile(partnerId: string, input: { displayName: string; specialty: string; description: string; contactEmail?: string; contactPhone?: string }): Promise<AuthResult<null>> {
  const displayName = input.displayName.trim(), specialty = input.specialty.trim(), description = input.description.trim();
  if (!displayName || displayName.length > 160) return { ok: false, message: "Informe o nome profissional (até 160 caracteres)." };
  if (!specialty || specialty.length > 120) return { ok: false, message: "Informe a especialidade (até 120 caracteres)." };
  if (description.length > 2000) return { ok: false, message: "A descrição pode ter até 2.000 caracteres." };
  const withContact = input.contactEmail !== undefined;
  if (withContact) {
    const problem = validatePartnerContact(input.contactEmail ?? "", input.contactPhone ?? "");
    if (problem) return { ok: false, message: problem };
  }
  const db = supabase();
  const { error } = await db.from("partners").update({ display_name: displayName, specialty, description: description || null }).eq("id", partnerId);
  if (error) return { ok: false, message: "Não foi possível salvar o perfil. Tente novamente." };
  if (!withContact) return { ok: true, value: null };
  const contact = partnerContactPayload(input.contactEmail ?? "", input.contactPhone ?? "");
  const { error: contactError } = await db.rpc("update_partner_contact", { p_contact_email: contact[partnerContactKeys.email], p_contact_phone: contact[partnerContactKeys.phone] });
  if (!contactError) return { ok: true, value: null };
  if (contactError.code === "PGRST202" || contactError.code === "42883") return { ok: false, message: "Os dados públicos foram salvos. O contato ainda não pode ser alterado; tente mais tarde." };
  return { ok: false, message: rpcError(contactError, "Os dados públicos foram salvos, mas não foi possível salvar o contato. Tente novamente.") };
}

export async function loadPartnerProfile(partnerId: string): Promise<PartnerProfileData | null> {
  const db = supabase();
  const base = "display_name, specialty, description, address:address_id (city, state)";
  const contactColumns = `${partnerContactKeys.email}, ${partnerContactKeys.phone}, `;
  let result = await db.from("partners").select(contactColumns + base).eq("id", partnerId).maybeSingle();
  let hasContact = true;
  if (result.error && missingColumn(result.error)) { hasContact = false; result = await db.from("partners").select(base).eq("id", partnerId).maybeSingle(); }
  if (!result.data) return null;
  const row = result.data as unknown as Record<string, unknown> & { display_name: string; specialty: string; description: string | null; address: unknown };
  const address = (Array.isArray(row.address) ? row.address[0] : row.address) as { city?: string; state?: string } | null;
  return {
    displayName: row.display_name, specialty: row.specialty, description: row.description, city: address?.city ?? "", state: address?.state ?? "",
    ...(hasContact ? { contactEmail: String(row[partnerContactKeys.email] ?? ""), contactPhone: String(row[partnerContactKeys.phone] ?? "") } : {}),
  };
}

export interface PublicSponsor { id: string; name: string; campaignTitle: string; campaignKind: CampaignKind }

export async function listPublicSponsors(): Promise<PublicSponsor[]> {
  if (!isAccountServiceConfigured()) return [];
  const { data } = await supabase().rpc("list_public_sponsors");
  return (data ?? []).map((row: { id: string; name: string; campaign_title: string; campaign_kind: CampaignKind }) => ({ id: row.id, name: row.name, campaignTitle: row.campaign_title, campaignKind: row.campaign_kind }));
}


// Conteúdos do parceiro: linhas de media com título. Fotos no bucket público, vídeos por link.
export interface PartnerContent { id: string; kind: "image" | "video"; url: string; title: string; caption: string | null; publishedAt: string | null; storagePath: string | null }

function toContent(row: { id: string; kind: "image" | "video"; storage_path: string | null; external_url: string | null; title: string; caption: string | null; published_at: string | null }): PartnerContent {
  const url = row.kind === "image" && row.storage_path ? supabase().storage.from(partnerMediaBucket).getPublicUrl(row.storage_path).data.publicUrl : row.external_url ?? "";
  return { id: row.id, kind: row.kind, url, title: row.title, caption: row.caption, publishedAt: row.published_at, storagePath: row.storage_path };
}

export async function loadPartnerPlan(partnerId: string): Promise<string | null> {
  const { data } = await supabase().from("subscriptions").select("plan_id").eq("partner_id", partnerId).order("created_at", { ascending: false }).limit(1);
  return data?.[0]?.plan_id ?? null;
}

export async function listMyContents(partnerId: string): Promise<PartnerContent[]> {
  const { data } = await supabase().from("media").select("id, kind, storage_path, external_url, title, caption, published_at").eq("partner_id", partnerId).not("title", "is", null).order("published_at", { ascending: false });
  return (data ?? []).map(toContent);
}

export async function listPartnerContents(partnerId: string): Promise<PartnerContent[]> {
  const { data } = await supabase().rpc("list_partner_contents", { p_partner: partnerId });
  return (data ?? []).map(toContent);
}

export async function createPartnerContent(partnerId: string, input: ContentInput, file?: File): Promise<AuthResult<null>> {
  const db = supabase();
  const base = { partner_id: partnerId, kind: input.kind, title: input.title.trim(), caption: input.caption.trim() || null, published_at: new Date().toISOString() };
  if (input.kind === "video") {
    const { error } = await db.from("media").insert({ ...base, external_url: (input.videoUrl ?? "").trim() });
    return error ? { ok: false, message: "Não foi possível publicar o vídeo. Confira se seu plano inclui conteúdos." } : { ok: true, value: null };
  }
  if (!file) return { ok: false, message: "Escolha uma foto." };
  if (!["image/jpeg", "image/png", "image/webp"].includes(file.type)) return { ok: false, message: "Use uma imagem JPG, PNG ou WebP." };
  if (file.size > 5 * 1024 * 1024) return { ok: false, message: "A imagem pode ter até 5 MB." };
  const extension = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
  const path = `${partnerId}/conteudo-${Date.now()}.${extension}`;
  const upload = await db.storage.from(partnerMediaBucket).upload(path, file, { contentType: file.type, upsert: false });
  if (upload.error) return { ok: false, message: "Não foi possível enviar a imagem. Tente novamente." };
  const { error } = await db.from("media").insert({ ...base, storage_path: path, mime_type: file.type, size_bytes: file.size });
  if (error) { await db.storage.from(partnerMediaBucket).remove([path]); return { ok: false, message: "Não foi possível publicar a foto. Confira se seu plano inclui conteúdos." }; }
  return { ok: true, value: null };
}

export async function deletePartnerContent(content: PartnerContent): Promise<AuthResult<null>> {
  const db = supabase();
  const { error } = await db.from("media").delete().eq("id", content.id);
  if (error) return { ok: false, message: "Não foi possível remover o conteúdo." };
  if (content.storagePath) await db.storage.from(partnerMediaBucket).remove([content.storagePath]);
  return { ok: true, value: null };
}

// Avaliação de cada resposta liberada (ADR-0013): o comentário opcional só a equipe lê.
export interface ResponseRating { responseId: string; rating: ComplaintFeedback; createdAt: string }

export async function loadMyResponseRatings(complaintId: string): Promise<ResponseRating[]> {
  const { data } = await supabase().rpc("my_response_ratings", { p_complaint: complaintId });
  return (data ?? []).map((row: { response_id: string; rating: ComplaintFeedback; created_at: string }) => ({ responseId: row.response_id, rating: row.rating, createdAt: row.created_at }));
}

export async function rateResponse(responseId: string, rating: ComplaintFeedback, comment: string): Promise<AuthResult<null>> {
  const { error } = await supabase().rpc("rate_response", { p_response: responseId, p_rating: rating, p_comment: comment.trim() || null });
  return error ? { ok: false, message: rpcError(error, "Não foi possível registrar a avaliação.") } : { ok: true, value: null };
}

// Satisfação só da própria empresa; contagem e faixa nulas abaixo de 3 avaliações (fora do ranking no piloto).
export interface CompanySatisfaction { companyId: string; ratings: number | null; band: string | null }

export async function loadMyCompanySatisfaction(): Promise<CompanySatisfaction[]> {
  const { data } = await supabase().rpc("my_company_satisfaction");
  return (data ?? []).map((row: { company_id: string; ratings: number | null; satisfaction_band: string | null }) => ({ companyId: row.company_id, ratings: row.ratings, band: row.satisfaction_band }));
}

// Representante verificado (ADR-0012). Sem a coluna (migration 20261117120000 ausente) devolve null e o portal segue como hoje.
export async function loadMyVerificationStatus(companyId: string): Promise<VerificationStatus | null> {
  const db = supabase();
  const { data: auth } = await db.auth.getUser();
  if (!auth.user) return null;
  const { data, error } = await db.from("company_users").select("verification_status").eq("company_id", companyId).eq("user_id", auth.user.id).maybeSingle();
  if (error || !data) return null;
  const status = (data as { verification_status?: string }).verification_status;
  return status === "pending" || status === "verified" || status === "rejected" || status === "revoked" ? status : null;
}
