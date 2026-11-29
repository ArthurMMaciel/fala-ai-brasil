import { useEffect, useState } from 'react';
import { anonymousOpsBadge, anonymousOpsNote } from '../domain/anonymous-report';
import { opsComplaintIsAnonymous } from '../services/anonymous-report';

// Operação: selo no detalhe do caso anônimo (ADR-0030). Sem o lote 12, a função não existe e nada aparece.
export function OpsAnonymousBadge({ complaintId }: { complaintId: string }) {
  const [anonymous, setAnonymous] = useState(false);
  useEffect(() => { let active = true; opsComplaintIsAnonymous(complaintId).then(value => { if (active) setAnonymous(value); }); return () => { active = false; }; }, [complaintId]);
  if (!anonymous) return null;
  return <div className="notice warn small anon-ops-badge" role="note"><strong>{anonymousOpsBadge}.</strong> {anonymousOpsNote}</div>;
}
