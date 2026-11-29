// Gerado a partir de patrocinio.html (landing oficial); textos, imagens e classes iguais aos da página estática.
import type { CSSProperties } from 'react';
import { Caminhos, ContactForm } from '../site-parts';
import { brandName } from '../../domain/brand';

export function PatrocinioPage() {
  return (
    <>


<section className="hero">
  <div className="wrap">
    <div className="rv">
      <span className="eyebrow">Para patrocinadores</span>
      <h1>Apoie <em>a conversa.</em></h1>
      <p className="lead">Contribua para conteúdos, encontros e estudos públicos sobre o trabalho e suas relações.</p>
      <div className="hero-ctas"><a className="btn btn-pri" href="#planos">Ver soluções e planos <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></a><a className="btn btn-sec" href="#apoiadores">Conhecer os apoiadores</a></div>
      <div className="trust"><div><i><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L3 13V3h10l7.6 7.6a2 2 0 0 1 0 2.8z" /><circle cx="7.5" cy="7.5" r="1.5" /></svg></i>Marca identificada</div><div><i><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z" /><path d="M14 3v6h6M8 13h8M8 17h5" /></svg></i>Separação editorial</div><div><i><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><rect x="5" y="10" width="14" height="10" rx="2" /><path d="M8 10V7a4 4 0 0 1 8 0v3" /></svg></i>Sem acesso a dados individuais</div></div>
      
    </div>
    <div className="hero-art rv" aria-hidden="true">
      <div className="ha-blob"></div>
      <img className="ha-main" src="/landing/img/photo-1529070538774-1843cb3265df-1100xx.jpg" alt="" />
      <img className="ha-sec" src="/landing/img/photo-1515187029135-18ee286d815b-600x600.jpg" alt="" />
      <div className="ha-dot"></div>
      <div className="ha-card"><span className="ok" style={{ background: "var(--verde)" }}><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round"><path d="M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L3 13V3h10l7.6 7.6a2 2 0 0 1 0 2.8z" /><circle cx="7.5" cy="7.5" r="1.5" /></svg></span><div><b>Apoio identificado</b><small>Conteúdo patrocinado, com a sua marca em destaque.</small></div></div>
      <div className="ha-card ha-card2"><span className="ok" style={{ background: "var(--azul)" }}><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round"><path d="M4 20V10M10 20V4M16 20v-7M22 20H2" /></svg></span><div><b>Relatório de entrega</b><small>Resultados agregados da iniciativa.</small></div></div>
    </div>
  </div>
</section>
<Caminhos active="patrocinio" />


<section className="sobre pad">
  <div className="wrap">
    <div className="sobre-art rv">
      <img src="/landing/img/photo-1757085242641-d829ddde7191-900x1125.jpg" alt="Pessoas em oficina colaborativa" />
      <div className="sobre-quote">Sua marca perto de um tema que importa.<small>Apoio com fronteiras claras</small></div>
    </div>
    <div className="rv">
      <span className="eyebrow">Quem somos · Nosso objetivo</span>
      <h2>Apoio com fronteiras claras.</h2>
      <p className="lead">Patrocínios podem apoiar iniciativas educativas identificadas como tal. A marca apoiadora não participa do tratamento dos relatos nem acessa relatos ou identidades.</p>
      <div className="valores"><div className="valor"><i style={{ background: "var(--azul)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L3 13V3h10l7.6 7.6a2 2 0 0 1 0 2.8z" /><circle cx="7.5" cy="7.5" r="1.5" /></svg></i><b>Marca identificada</b><p>Sempre clara como apoiadora.</p></div><div className="valor"><i style={{ background: "var(--verde)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z" /><path d="M14 3v6h6M8 13h8M8 17h5" /></svg></i><b>Separação editorial</b><p>O conteúdo segue independente.</p></div><div className="valor"><i style={{ background: "var(--amarelo)", color: "var(--tinta)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M4 20V10M10 20V4M16 20v-7M22 20H2" /></svg></i><b>Relatório agregado</b><p>Você vê as entregas da iniciativa.</p></div><div className="valor"><i style={{ background: "var(--profundo)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><rect x="5" y="10" width="14" height="10" rx="2" /><path d="M8 10V7a4 4 0 0 1 8 0v3" /></svg></i><b>Sem dados individuais</b><p>Nenhum acesso a relatos ou identidades.</p></div></div>
      
    </div>
  </div>
</section>

<section className="pad" style={{ paddingTop: "0" }}>
  <div className="wrap">
    <div className="rv"><span className="eyebrow">Formatos de apoio</span><h2>3 jeitos de apoiar a conversa.</h2>
    <p className="lead">Toda iniciativa patrocinada é identificada como tal. A sua marca aparece com transparência, e a escuta segue independente.</p></div>
    <div className="front">
      <div className="fr rv"><img src="/landing/img/photo-1627931539006-d5c4677e05ea-700x420.jpg" alt="Palestra com público" /><div className="fr-b"><span>Conteúdo</span><h3>Pautas educativas</h3><p>Guias, séries e materiais sobre saúde e relações no trabalho, com distribuição contextual.</p></div></div>
      <div className="fr rv"><img src="/landing/img/photo-1515187029135-18ee286d815b-700x420.jpg" alt="Grupo conversando em roda" /><div className="fr-b"><span>Evento</span><h3>Encontros e rodas</h3><p>Uma agenda de encontros com contrapartidas definidas e separação editorial.</p></div></div>
      <div className="fr rv"><img src="/landing/img/photo-1711097383282-28097ae16b1d-700x420.jpg" alt="Gráficos impressos sobre a mesa" /><div className="fr-b"><span>Estudo público</span><h3>Conhecimento aberto</h3><p>Apoio a estudos com método independente e resultados públicos agregados.</p></div></div>
    </div>
  </div>
</section>

<section className="percurso pad">
  <div className="wrap">
    <div className="rv"><span className="eyebrow">O percurso</span><h2>Como o apoio se apresenta.</h2><p className="lead">Do formato escolhido ao relatório de entregas.</p></div>
    <div className="steps"><article className="step rv"><div className="step-img"><img src="/landing/img/photo-1627931539006-d5c4677e05ea-700x400.jpg" alt="Palestra com público" /><span className="step-n" style={{ background: "var(--azul)", color: "#fff" }}>1</span></div>
        <div className="step-body"><h3>Escolha</h3><p>Defina o formato de apoio.</p></div><span className="arrow"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></span></article><article className="step rv"><div className="step-img"><img src="/landing/img/photo-1529070538774-1843cb3265df-700x400.jpg" alt="Público em evento" /><span className="step-n" style={{ background: "var(--verde)", color: "#fff" }}>2</span></div>
        <div className="step-body"><h3>Identifique</h3><p>A marca aparece com transparência.</p></div><span className="arrow"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></span></article><article className="step rv"><div className="step-img"><img src="/landing/img/photo-1608222351212-18fe0ec7b13b-700x400.jpg" alt="Relatório em notebook" /><span className="step-n" style={{ background: "var(--amarelo)", color: "var(--tinta)" }}>3</span></div>
        <div className="step-body"><h3>Acompanhe</h3><p>Veja entregas agregadas.</p></div></article></div>
  </div>
</section>

<section className="banner pad" style={{ paddingBottom: "0" }}>
  <div className="wrap">
    <div className="banner-box rv">
      <img src="/landing/img/photo-1627931539006-d5c4677e05ea-1600xx.jpg" alt="" />
      <div className="banner-in">
        <span className="eyebrow">Próximo passo</span>
        <h2>Apoie um tema que importa.</h2>
        <p>Conteúdo, evento ou estudo: escolha o formato que combina com a sua marca.</p>
        <div className="aviso"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="12" cy="12" r="9" /><path d="M12 8v5M12 16h.01" /></svg>Formatos e valores são hipóteses comerciais em validação.</div>
        <a className="btn btn-ama" href="#planos">Ver soluções e planos <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></a>
      </div>
    </div>
  </div>
</section>

<section className="planos pad" id="planos">
  <div className="wrap">
    <div className="planos-head rv">
      <div><span className="eyebrow">Planos para patrocínio</span><h2>Soluções, planos e acesso à conta</h2>
      <p className="trial"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><rect x="3" y="5" width="18" height="16" rx="2" /><path d="M3 10h18M8 3v4M16 3v4" /></svg><span><b>1º mês de calendário grátis.</b> Depois, mensal ou anual com 5% de desconto.</span></p></div>
      
    </div>
    <div className="pl-grid" style={{ "--n": "3" } as CSSProperties}><div className="pl rv"><h3>Conteúdo</h3><p className="para">Para apoiar uma pauta educativa.</p><div className="val sob">Sob proposta</div><div className="per">preço e escopo sob proposta</div><ul><li>Marca identificada como apoiadora</li><li>Distribuição contextual</li><li>Relatório agregado</li></ul><a className="btn btn-sec" href="/#cadastrar-plano-sponsor-content">Escolher Conteúdo</a></div><div className="pl rv"><h3>Evento</h3><p className="para">Para apoiar uma agenda de encontros.</p><div className="val sob">Sob proposta</div><div className="per">preço e escopo sob proposta</div><ul><li>Contrapartidas definidas</li><li>Separação editorial</li><li>Sem acesso a dados individuais</li></ul><a className="btn btn-sec" href="/#cadastrar-plano-sponsor-event">Escolher Evento</a></div><div className="pl rv"><h3>Estudo público</h3><p className="para">Para apoiar a publicação de um estudo.</p><div className="val sob">Sob proposta</div><div className="per">preço e escopo sob proposta</div><ul><li>Método independente</li><li>Resultados públicos agregados</li><li>Apoio claramente identificado</li></ul><a className="btn btn-sec" href="/#cadastrar-plano-sponsor-study">Escolher Estudo público</a></div></div>
    <div className="pl-nota"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="12" cy="12" r="9" /><path d="M12 8v5M12 16h.01" /></svg>Demonstração comercial: preços e funcionalidades são hipóteses para validação. Não há cobrança real. Ofertas sob proposta dependem de preço e escopo aprovados.</div>
  </div>
</section>

<section className="patro pad" id="apoiadores">
  <div className="wrap">
    <div className="patro-head rv">
      <div><span className="eyebrow">Quem já apoia</span><h2>Nossos patrocinadores</h2><p className="lead">Patrocínios financiam conteúdo, eventos e estudos.</p></div>
      <div className="selo"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M12 3l8 4v5c0 4.5-3.4 8.3-8 9-4.6-.7-8-4.5-8-9V7z" /><path d="M9 12l2 2 4-4" /></svg>Nenhum patrocinador acessa relatos, identidades ou influencia o tratamento dos relatos.</div>
    </div>
    <div className="patro-feat">
      <a className="feat rv" href="#apoiadores"><img src="/landing/img/photo-1555069855-e580a9adbf43-1200x800.jpg" alt="Roda de conversa ao ar livre" /><div className="feat-in"><span className="tipo">Evento · Instituto Vila Serena</span><h3>Semana do cuidado no trabalho</h3><p>Rodas de conversa e conteúdo aberto para quem trabalha.</p></div></a>
      <div className="patro-list"><a className="pt rv" href="#apoiadores"><span className="pt-logo"><img src="/sponsors/lumen.svg" alt="Lumen Saúde Ocupacional" /></span><div><span className="tipo">Conteúdo</span><b>Lumen Saúde Ocupacional</b><small>Guia prático de ergonomia no home office</small></div></a><a className="pt rv" href="#apoiadores"><span className="pt-logo"><img src="/sponsors/aurora-beneficios.svg" alt="Aurora Benefícios" /></span><div><span className="tipo">Evento</span><b>Aurora Benefícios</b><small>Roda de conversa sobre benefícios e saúde</small></div></a><a className="pt rv" href="#apoiadores"><span className="pt-logo"><img src="/sponsors/pontal.svg" alt="Rede Pontal" /></span><div><span className="tipo">Conteúdo</span><b>Rede Pontal</b><small>Série: como pedir ajuda no trabalho</small></div></a><a className="pt rv" href="#apoiadores"><span className="pt-logo"><img src="/sponsors/mirante.svg" alt="Fundação Mirante" /></span><div><span className="tipo">Estudo público</span><b>Fundação Mirante</b><small>Estudo aberto: rotina e descanso no trabalho</small></div></a></div>
    </div>
    <p className="patro-nota">Patrocinadores com campanha aprovada pela {brandName}.</p>
  </div>
</section>

<section className="contato pad" id="contato" style={{ paddingBottom: "110px" }}>
  <div className="wrap">
    <div className="contato-box rv">
      <div className="contato-art">
        <img src="/landing/img/photo-1555069855-e580a9adbf43-900x1100.jpg" alt="" />
        <div className="tag"><b>Vamos desenhar o apoio</b><span>Formato, contrapartidas e entregas definidos juntos.</span></div>
      </div>
      <ContactForm pagina="patrocinio" perfil="Patrocinador" organizacao />
    </div>
  </div>
</section>
    </>
  );
}
