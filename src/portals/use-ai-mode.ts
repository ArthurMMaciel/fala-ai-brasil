import { useEffect, useState } from 'react';
import { aiTriageUiEnabled, type AiAutomation } from '../domain/ai-triage';
import { loadPublicAiMode } from '../services/ai-triage';

// Modo da chave da IA para escolher os textos do fluxo (ADR-0029). Começa em 'off' (textos de hoje) e troca quando a
// leitura pública responde.
export function useAiMode(): AiAutomation {
  const [mode, setMode] = useState<AiAutomation>('off');
  useEffect(() => { if (!aiTriageUiEnabled) return; let active = true; loadPublicAiMode().then(value => { if (active) setMode(value); }).catch(() => undefined); return () => { active = false; }; }, []);
  return mode;
}
