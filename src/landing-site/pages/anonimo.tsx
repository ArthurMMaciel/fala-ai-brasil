import { AnonymousReportFlow, AnonymousTracking } from '../../portals/anonymous-report';

// Manifestação anônima, sem conta (ADR-0030). As rotas só existem com anonymousReportEnabled (site-pages.ts).
export function AnonimoPage() {
  return <section className="anon-page"><div className="anon-shell legacy-editorial worker-portal-content"><AnonymousReportFlow /></div></section>;
}

export function AcompanharPage() {
  return <section className="anon-page"><div className="anon-shell legacy-editorial worker-portal-content"><AnonymousTracking /></div></section>;
}
