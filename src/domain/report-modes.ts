import { brandName } from './brand';

// Modalidades de manifestação (revisão da Michele, decisão do responsável em 2026-11-29): o site terá as duas.
// A sigilosa é a que existe hoje. A anônima ainda não existe no sistema: o texto fica pronto e só aparece quando
// anonymousReportEnabled for ligada, junto com o fluxo anônimo.
export const anonymousReportEnabled = false;

export const reportModes = {
  confidential: {
    title: 'Manifestação sigilosa',
    text: `O trabalhador informa seu nome e seus dados pessoais ao ${brandName}, mas sua identidade é protegida e não é compartilhada com a empresa denunciada, ressalvadas as hipóteses legais aplicáveis.`,
  },
  anonymous: {
    title: 'Manifestação anônima',
    text: `O trabalhador realiza sua manifestação sem fornecer informações que permitam ao ${brandName} ou à empresa identificá-lo.`,
  },
} as const;

export function visibleReportModes() {
  return anonymousReportEnabled ? [reportModes.confidential, reportModes.anonymous] : [reportModes.confidential];
}
