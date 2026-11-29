// Gerado a partir de empresa.html (landing oficial). Textos revisados pela Michele em 2026-11-29 (Revisão Page RH Escuta Aí).
import type { CSSProperties } from 'react';
import { Caminhos, ContactForm } from '../site-parts';
import { brandName } from '../../domain/brand';

export function EmpresaPage() {
  return (
    <>


<section className="hero">
  <div className="wrap">
    <div className="rv">
      <span className="eyebrow">Para empresas</span>
      <h1>Escutar é só <em>o começo.</em></h1>
      <p className="lead">Uma solução para receber manifestações dos trabalhadores, gerenciar tratativas e promover a gestão preventiva dos riscos psicossociais.</p>
      <div className="hero-ctas"><a className="btn btn-pri" href="/#cadastrar-empresa">Criar conta da empresa <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></a><a className="btn btn-sec" href="#planos">Ver serviços</a></div>
      <div className="trust"><div><i><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z" /><circle cx="12" cy="12" r="3" /></svg></i>Acesso controlado às informações</div><div><i><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.8-3.6 3.4-5.5 6.5-5.5s5.7 1.9 6.5 5.5" /><path d="M16 4.6a3.5 3.5 0 0 1 0 6.8M18 14.8c1.8.7 3 2.5 3.5 5.2" /></svg></i>Integração entre RH e Compliance</div><div><i><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="12" cy="12" r="9" /><circle cx="12" cy="12" r="4" /><path d="M12 12l6-6" /></svg></i>Identificação preventiva de riscos</div></div>
      
    </div>
    <div className="hero-art rv" aria-hidden="true">
      <div className="ha-blob"></div>
      <img className="ha-main" src="/landing/img/photo-1713947506934-c0b6519e069d-1100xx.jpg" alt="" />
      <img className="ha-sec" src="/landing/img/photo-1622675363311-3e1904dc1885-600x600.jpg" alt="" />
      <div className="ha-dot"></div>
      <div className="ha-card"><span className="ok" style={{ background: "var(--azul)" }}><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round"><path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z" /><path d="M14 3v6h6M8 13h8M8 17h5" /></svg></span><div><b>Nova manifestação recebida</b><small>Informe como a empresa conduzirá a tratativa.</small></div></div>
      <div className="ha-card ha-card2"><span className="ok" style={{ background: "var(--verde)" }}><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12l5 5L20 7" /></svg></span><div><b>Devolutiva realizada</b><small>Trabalhador recebe o retorno em tempo real.</small></div></div>
    </div>
  </div>
</section>
<Caminhos active="empresa" />


<section className="sobre pad">
  <div className="wrap">
    <div className="sobre-art rv">
      <img src="/landing/img/photo-1600880292203-757bb62b4baf-900x1125.jpg" alt="Gestores conversando em reunião" />
      <div className="sobre-quote">Escutar é um compromisso. Agir é uma responsabilidade.<small>Conectamos trabalhadores e empresas para a construção de ambientes de trabalho mais saudáveis e responsáveis de forma gratuita.</small></div>
    </div>
    <div className="rv">
      <span className="eyebrow">Quem somos · Nosso objetivo</span>
      <h2>Escuta com continuidade e responsabilidade.</h2>
      <p className="lead">O {brandName} aproxima quem precisa ser ouvido de quem tem a responsabilidade de agir. A empresa recebe manifestações dos trabalhadores em um ambiente seguro, com acesso controlado às informações e preservação da confidencialidade.</p>
      <div className="valores"><div className="valor"><i style={{ background: "var(--azul)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M4 6h10M4 12h16M4 18h7" /><circle cx="18" cy="6" r="2" /><circle cx="15" cy="18" r="2" /></svg></i><b>Gestão de manifestações</b><p>Organização e acompanhamento das manifestações e suas respectivas tratativas.</p></div><div className="valor"><i style={{ background: "var(--verde)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></svg></i><b>Prazos e devolutivas</b><p>Acompanhamento dos prazos e do compromisso da empresa com o retorno ao trabalhador.</p></div><div className="valor"><i style={{ background: "var(--amarelo)", color: "var(--tinta)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M4 20V10M10 20V4M16 20v-7M22 20H2" /></svg></i><b>Indicadores de gestão</b><p>Informações estratégicas para apoiar a tomada de decisão e a evolução organizacional.</p></div><div className="valor"><i style={{ background: "var(--profundo)" }}><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M12 3l8 4v5c0 4.5-3.4 8.3-8 9-4.6-.7-8-4.5-8-9V7z" /><path d="M9 12l2 2 4-4" /></svg></i><b>Apoio à NR-1</b><p>Suporte à identificação, ao monitoramento e à gestão dos fatores de riscos psicossociais.</p></div></div>
      
    </div>
  </div>
</section>

<section className="pad" style={{ paddingTop: "0" }}>
  <div className="wrap">
    <div className="rv"><span className="eyebrow">Privacidade por desenho</span><h2>Transparência para a empresa. Proteção para o trabalhador.</h2>
    <p className="lead">O {brandName} disponibiliza às empresas as informações necessárias à condução das tratativas, preservando a confidencialidade dos dados pessoais do trabalhador. Dessa forma, promovemos uma relação de confiança, segurança e responsabilidade entre trabalhadores e organizações.</p></div>
    <div className="ve">
      <div className="ve-col ve-sim rv"><h3><span><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12l5 5L20 7" /></svg></span>Informações disponíveis à empresa</h3><ul>
        <li>Conteúdo da manifestação, respeitados os critérios de confidencialidade.</li><li>Contexto necessário à análise e à condução da tratativa.</li><li>Histórico de tratativas, prazos e devolutivas.</li><li>Indicadores de gestão da organização.</li><li>Relatório de mapeamento de riscos psicossociais*.<small className="ve-asterisco">*Serviço disponível mediante contratação.</small></li></ul></div>
      <div className="ve-col ve-nao rv"><h3><span>✕</span>Informações protegidas</h3><ul>
        <li>Identidade do trabalhador, conforme a modalidade de manifestação escolhida.</li><li>Dados pessoais de cadastro.</li><li>Informações pessoais de contato.</li></ul></div>
    </div>
    <p className="ve-nota"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="12" cy="12" r="9" /><path d="M12 8v5M12 16h.01" /></svg>O cadastro empresarial e o recebimento de notificações de manifestações são gratuitos. O acesso ao mapeamento de riscos e demais serviços especializados estão sujeitos à contratação.</p>
  </div>
</section>

<section className="percurso pad">
  <div className="wrap">
    <div className="rv"><span className="eyebrow">A jornada da empresa</span><h2>Da escuta à ação.</h2><p className="lead">Do recebimento da manifestação à devolutiva ao trabalhador, com registro e acompanhamento de todas as etapas.</p></div>
    <div className="steps four"><article className="step rv"><div className="step-img"><img src="/landing/img/photo-1604933762021-54a5858c9832-700x400.jpg" alt="Gestora lendo no notebook" /><span className="step-n" style={{ background: "var(--azul)", color: "#fff" }}>1</span></div>
        <div className="step-body"><h3>Receba</h3><p>Acesse a manifestação e conheça o contexto apresentado pelo trabalhador.</p></div><span className="arrow"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></span></article><article className="step rv"><div className="step-img"><img src="/landing/img/photo-1622675363311-3e1904dc1885-700x400.jpg" alt="Equipe reunida" /><span className="step-n" style={{ background: "var(--verde)", color: "#fff" }}>2</span></div>
        <div className="step-body"><h3>Conduza</h3><p>Analise a manifestação e defina as ações necessárias à sua tratativa.</p></div><span className="arrow"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></span></article><article className="step rv"><div className="step-img"><img src="/landing/img/photo-1751139846116-8c4bc6b64eea-700x400.jpg" alt="Equipe sorrindo em conversa" /><span className="step-n" style={{ background: "var(--amarelo)", color: "var(--tinta)" }}>3</span></div>
        <div className="step-body"><h3>Comunique</h3><p>Realize a devolutiva ao trabalhador pelo sistema, informando as medidas que serão adotadas.</p></div><span className="arrow"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></span></article><article className="step rv"><div className="step-img"><img src="/landing/img/photo-1531545514256-b1400bc00f31-700x400.jpg" alt="Equipe sorrindo diante de um notebook" /><span className="step-n" style={{ background: "var(--profundo)", color: "#fff" }}>4</span></div>
        <div className="step-body"><h3>Destaque-se</h3><p>A gestão responsável das manifestações contribui para a participação da empresa em um ranqueamento de organizações comprometidas com os riscos psicossociais.</p></div></article></div>
  </div>
</section>

<section className="banner pad" style={{ paddingBottom: "0" }}>
  <div className="wrap">
    <div className="banner-box rv">
      <img src="/landing/img/photo-1538688423619-a81d3f23454b-1600xx.jpg" alt="" />
      <div className="banner-in">
        <span className="eyebrow">Próximo passo</span>
        <h2>Construa ambientes de trabalho mais saudáveis com o {brandName}.</h2>
        <p>Cadastre gratuitamente sua empresa e faça parte de um ecossistema que conecta escuta, responsabilidade empresarial e gestão de riscos psicossociais.</p>
        <div className="aviso"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="12" cy="12" r="9" /><path d="M12 8v5M12 16h.01" /></svg>O cadastro empresarial e o recebimento de notificações são gratuitos. Relatórios detalhados e serviços especializados estão disponíveis mediante contratação.</div>
        <a className="btn btn-ama" href="/#cadastrar-empresa">Criar conta da empresa <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg></a>
      </div>
    </div>
  </div>
</section>

<section className="planos pad" id="planos">
  <div className="wrap">
    <div className="planos-head rv">
      <div><span className="eyebrow">Serviço para a empresa</span><h2>Soluções para uma gestão responsável dos riscos psicossociais</h2>
      <p className="trial"><span>Conheça nossas soluções e serviços especializados para apoiar a gestão das manifestações e a prevenção dos riscos psicossociais.</span></p></div>
    </div>
    <div className="pl-grid four" style={{ "--n": "4" } as CSSProperties}>
      <div className="pl rv"><h3>Relatório de análise psicossocial</h3><div className="val">R$ 299,00</div><div className="per">por manifestação recebida</div><p className="para">Relatório estruturado com mapeamento completo dos riscos psicossociais e orientações de conduta.</p><a className="btn btn-sec" href="#contato" data-contact-subject="report_request" style={{ marginTop: "auto" }}>Solicitar relatório</a></div>
      <div className="pl rv"><h3>Implantação do {brandName}</h3><div className="val sob">Investimento sob consulta</div><div className="per" /><p className="para">Apoio à implantação e divulgação do canal de escuta na empresa, com materiais de comunicação e campanhas de sensibilização dos trabalhadores.</p><a className="btn btn-sec" href="#contato" data-contact-subject="proposal_request" style={{ marginTop: "auto" }}>Solicitar proposta</a></div>
      <div className="pl rv"><h3>Hub de serviços especializados</h3><div className="val sob">Investimento sob consulta</div><div className="per" /><p className="para">Acesso a profissionais especializados nas áreas de Psicologia, Recursos Humanos, Assessoria jurídica, Tecnologia, Comunicação, Segurança e Saúde no Trabalho.</p><a className="btn btn-sec" href="#contato" data-contact-subject="specialists_hub" style={{ marginTop: "auto" }}>Conheça os especialistas</a></div>
      <div className="pl rv"><h3>Gestão continuada de riscos psicossociais</h3><div className="val sob">Investimento sob consulta</div><div className="per" /><p className="para">Acompanhamento contínuo das manifestações, indicadores, relatórios gerenciais e suporte especializado à gestão dos fatores de riscos psicossociais.</p><a className="btn btn-sec" href="#contato" data-contact-subject="continuous_management" style={{ marginTop: "auto" }}>Fale com o {brandName}</a></div>
    </div>
    <div className="pl-nota"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="12" cy="12" r="9" /><path d="M12 8v5M12 16h.01" /></svg>O cadastro à plataforma, o recebimento e leitura das manifestações e o registro das devolutivas são gratuitos.</div>
  </div>
</section>


<section className="contato pad" id="contato" style={{ paddingBottom: "110px" }}>
  <div className="wrap">
    <div className="contato-box rv">
      <div className="contato-art">
        <img src="/landing/img/photo-1573497620053-ea5300f94f21-900x1100.jpg" alt="" />
        <div className="tag"><b>Conheça nossas soluções</b><span>Descubra como o {brandName} pode apoiar sua empresa na gestão dos riscos psicossociais e no fortalecimento da cultura de escuta.</span></div>
      </div>
      <ContactForm pagina="empresa" perfil="Empresa" organizacao variant="empresa" copy={{ text: `Preencha seus dados e nossa equipe entrará em contato para apresentar as soluções do ${brandName}.`, nome: 'Nome do solicitante', email: 'E-mail corporativo', organizacao: 'Nome da Organização', nota: 'Os dados fornecidos serão utilizados exclusivamente para atendimento à sua solicitação de contato.', botao: 'Solicitar apresentação' }} />
    </div>
  </div>
</section>

    </>
  );
}
