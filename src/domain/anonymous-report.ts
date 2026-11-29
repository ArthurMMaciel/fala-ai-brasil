import { brandName } from './brand';

// Manifestação anônima, sem conta (ADR-0030, aprovada pelo responsável em 2026-11-29; lote 12 do Back).
// As telas só aparecem com anonymousReportEnabled (report-modes.ts), que fica desligada até o texto jurídico.

// Chave de acompanhamento: 20 caracteres deste alfabeto (sem 0, O, 1, I e L). Na conferência, o banco ignora
// maiúsculas, minúsculas, espaços e traços; a tela faz o mesmo antes de enviar.
export const anonKeyAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
export const anonKeyLength = 20;

export function normalizeAnonKey(value: string): string {
  return String(value ?? '').toUpperCase().replace(/[\s-]+/g, '');
}

export function isValidAnonKey(value: string): boolean {
  const key = normalizeAnonKey(value);
  return key.length === anonKeyLength && [...key].every(char => anonKeyAlphabet.includes(char));
}

// Exibição agrupada 5-5-5-5, para ler e copiar com menos erro.
export function formatAnonKey(value: string): string {
  return normalizeAnonKey(value).match(/.{1,5}/g)?.join('-') ?? '';
}

export function normalizeProtocol(value: string): string {
  return String(value ?? '').trim().toUpperCase();
}

export function validateAnonAccess(protocol: string, key: string): string | null {
  if (!normalizeProtocol(protocol)) return 'Informe o protocolo.';
  if (!isValidAnonKey(key)) return 'Confira a chave: são 20 letras e números, como aparecem na tela do envio.';
  return null;
}

// O que a pessoa perde ao escolher a anônima (ADR-0030, item 5). Aparece antes do envio.
export const anonymousLosses: { title: string; text: string }[] = [
  { title: 'Sem aviso por e-mail', text: 'Você não recebe avisos. Para saber do andamento, volte a este site e consulte com o protocolo e a chave.' },
  { title: 'Sem recuperação da chave', text: `Se perder a chave, você perde o acesso à manifestação. Ninguém consegue recuperá-la, nem a equipe da ${brandName}.` },
  { title: 'Sem contato da equipe', text: 'Se você indicar risco imediato, a equipe recebe o alerta, mas não tem como falar com você.' },
  { title: 'O conteúdo ainda pode identificar', text: 'Fatos, datas, setores e nomes citados no relato podem permitir que a empresa reconheça quem escreveu.' },
];
export const anonymousEmergency = 'Em perigo agora, procure ajuda: CVV 188 (apoio emocional, 24 horas), SAMU 192 ou Polícia Militar 190.';
// Acréscimo sobre registros técnicos de acesso (ADR-0030, item 6): aguarda o texto do Gabriel e da Michele.
export const anonymousLegalInReview = true;
// Risco imediato na anônima: o alerta chega à equipe, mas ela não consegue falar com a pessoa (item 5).
export const anonymousRiskNoContact = 'Na manifestação anônima, a equipe recebe o alerta, mas não tem como falar com você. Em perigo agora, ligue para CVV 188, SAMU 192 ou 190.';
export const anonymousLossesConfirm = 'Li e entendi o que muda na manifestação anônima.';
export const anonymousConfidentialAlternative = 'Se preferir receber avisos e poder recuperar o acesso, faça uma manifestação sigilosa, com conta. Sua identidade continua protegida e não vai para a empresa.';

// Tela da chave, mostrada uma única vez depois do envio.
export const anonymousKeyWarning = 'Guarde o protocolo e a chave agora. Esta é a única vez que a chave aparece. Sem ela, ninguém recupera o acesso, nem a equipe.';
export const anonymousKeyConfirm = 'Guardei o protocolo e a chave em um lugar seguro.';
export const anonymousKeyLeaveWarning = 'A chave não aparece de novo. Saia só depois de guardá-la.';

export function anonymousCredentialsText(protocol: string, key: string): string {
  return `${brandName}: manifestação anônima\nProtocolo: ${protocol}\nChave: ${formatAnonKey(key)}\nSem a chave não há recuperação. Não compartilhe.`;
}

// Operação: selo no detalhe do caso (ops_complaint_is_anonymous).
export const anonymousOpsBadge = 'Anônima, sem contato possível';
export const anonymousOpsNote = 'Quem relatou não tem conta. A equipe não consegue falar com a pessoa; ela acompanha só pelo site, com protocolo e chave.';
