'use strict';

// Uma única lista para a organização do menu. As permissões continuam sendo
// verificadas pelo servidor; aqui apenas escondemos as páginas não autorizadas.
const MENU_GRUPOS = [
  { nome: 'Início', itens: [
    { id: 'inicio', titulo: 'Visão geral', permissao: 'painel' },
  ] },
  { nome: 'Acompanhamento', itens: [
    { id: 'motivos', titulo: 'Motivos de oração', permissao: 'motivosVer', badge: 'badge' },
    { id: 'mensagens', titulo: 'Mensagens', permissao: 'mensagens', badge: 'badge-mensagens' },
    { id: 'membros', titulo: 'Membros', permissao: 'membros', badge: 'badge-cadastros' },
    { id: 'casais', titulo: 'Casais e Família', permissao: 'casais' },
    { id: 'encontros', titulo: 'Encontros e inscrições', permissao: 'encontros' },
    { id: 'ministerios', titulo: 'Ministérios', permissao: 'ministerios' },
  ] },
  { nome: 'Cultos', itens: [
    { id: 'escalas', titulo: 'Escalas', permissao: 'escalasVer' },
    { id: 'repertorio', titulo: 'Repertório', permissao: 'escalasVer' },
    { id: 'roteiros', titulo: 'Roteiros', permissao: 'escalasVer' },
    { id: 'palavras', titulo: 'Palavras', permissao: 'palavras' },
  ] },
  { nome: 'Comunicação', itens: [
    { id: 'agenda', titulo: 'Agenda', permissao: 'agendaVer' },
    { id: 'conversaPastor', titulo: 'Falar com o pastor', permissao: 'falarComPastor', badge: 'badge-pastor' },
    { id: 'recados', titulo: 'Recados', permissao: 'recados' },
    { id: 'cartazes', titulo: 'Cartazes', permissao: 'cartazes' },
    { id: 'galeria', titulo: 'Galeria', permissao: 'galeria' },
    { id: 'momentos', titulo: 'Momentos', permissao: 'momentos' },
    { id: 'devocionais', titulo: 'Devocionais', permissao: 'devocionais' },
    { id: 'resumo', titulo: 'Resumo da semana', permissao: 'resumo' },
  ] },
  { nome: 'Bazar', itens: [
    // Doações, etiquetas, equipe e o resumo do dia ficam dentro do Passo a passo da edição.
    { id: 'bazarPassos', titulo: 'Passo a passo', permissao: 'bazar' },
    { id: 'bazarPdv', titulo: 'Vender (celular)', permissao: 'bazar', href: '/bazar/pdv' },
    { id: 'bazar', titulo: 'Estoque geral', permissao: 'bazar' },
    { id: 'bazarCaixa', titulo: 'Caixa', permissao: 'bazarCaixa' },
    { id: 'bazarRelatorios', titulo: 'Relatórios', permissao: 'bazarRelatorios' },
    { id: 'bazarEdicoes', titulo: 'Todas as edições', permissao: 'bazar' },
  ] },
  { nome: 'Patrimônio', itens: [
    { id: 'patrimonioCelular', titulo: 'Conferir no celular', permissao: 'patrimonio', href: '/patrimonio/celular' },
    { id: 'patrimonio', titulo: 'Equipamentos', permissao: 'patrimonio' },
    { id: 'patrimonioEmprestimos', titulo: 'Empréstimos', permissao: 'patrimonio', badge: 'badge-patrimonio' },
    { id: 'patrimonioConferencias', titulo: 'Conferências', permissao: 'patrimonio' },
    { id: 'patrimonioAcessos', titulo: 'Acessos', permissao: 'patrimonioGeral' },
  ] },
  { nome: 'Operação', itens: [
    { id: 'gestaoCasa', titulo: 'Gestão da Casa', permissao: 'gestaoCasa', badge: 'badge-casa' },
    { id: 'atas', titulo: 'Atas de reunião', permissao: 'atas', badge: 'badge-atas' },
    { id: 'historico', titulo: 'Histórico', permissao: 'painel' },
    { id: 'auditoria', titulo: 'Auditoria', permissao: 'admin' },
    { id: 'status', titulo: 'Status', permissao: 'painel' },
    { id: 'acessos', titulo: 'Acessos às escalas', permissao: 'acessosEscala' },
    { id: 'usuarios', titulo: 'Usuários e acessos', permissao: 'usuarios', href: '/acessos' },
    { id: 'admin', titulo: 'Administração', permissao: 'admin', href: '/admin' },
  ] },
];

function gruposPermitidos(permissoes) {
  const autorizadas = new Set(permissoes);
  return MENU_GRUPOS.map((grupo) => ({
    nome: grupo.nome,
    itens: grupo.itens.filter((item) => autorizadas.has(item.permissao)),
  })).filter((grupo) => grupo.itens.length);
}

function montarMenuLateral(nav, permissoes) {
  const grupos = gruposPermitidos(permissoes);
  nav.replaceChildren(document.getElementById('fechar-menu'));
  for (const grupo of grupos) {
    const secao = document.createElement('section');
    secao.className = 'menu-grupo';
    const titulo = document.createElement('h2');
    titulo.textContent = grupo.nome;
    secao.append(titulo);
    for (const item of grupo.itens) {
      const elemento = document.createElement(item.href ? 'a' : 'button');
      elemento.className = 'menu-item';
      if (item.href) elemento.href = item.href;
      else {
        elemento.type = 'button';
        elemento.dataset.aba = item.id;
      }
      elemento.append(document.createTextNode(item.titulo));
      if (item.badge) {
        const badge = document.createElement('span');
        badge.id = item.badge;
        badge.className = 'badge';
        badge.hidden = true;
        elemento.append(badge);
      }
      secao.append(elemento);
    }
    nav.append(secao);
  }
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = { gruposPermitidos, montarMenuLateral };
}
