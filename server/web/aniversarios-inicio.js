'use strict';

let aniversariosInicioConsulta = 0;

/** Lista semanal com cada tipo de aniversário limitado à sua permissão. */
async function carregarAniversariosInicio(membros, agora = new Date()) {
  const consulta = ++aniversariosInicioConsulta;
  const verMembros = pode('membros'), verCasais = pode('casais');
  const cartao = $('ck-aniversarios-cartao'), lista = $('ck-aniversarios');
  cartao.hidden = !verMembros && !verCasais;
  lista.replaceChildren();
  if (cartao.hidden) return;

  const inicio = new Date(agora.getFullYear(), agora.getMonth(), agora.getDate());
  const fim = new Date(inicio.getFullYear(), inicio.getMonth(), inicio.getDate() + 6);
  const iso = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  const eventos = [];
  if (verMembros) {
    for (const membro of membros) {
      if (!membro.ativo || !membro.dia || !membro.mes) continue;
      let data = new Date(inicio.getFullYear(), membro.mes - 1, membro.dia);
      if (data < inicio) data = new Date(inicio.getFullYear() + 1, membro.mes - 1, membro.dia);
      if (data <= fim) eventos.push({ nome: membro.nome, rotulo: `🎂 ${membro.nome}`, detalhe: 'Aniversário', data });
    }
  }

  let falhaCasais = false;
  if (verCasais) {
    lista.replaceChildren(el('p', { class: 'vazio-ck' }, 'Consultando aniversários…'));
    try {
      const periodos = [{ mes: inicio.getMonth() + 1, ano: inicio.getFullYear() }];
      if (inicio.getMonth() !== fim.getMonth() || inicio.getFullYear() !== fim.getFullYear()) {
        periodos.push({ mes: fim.getMonth() + 1, ano: fim.getFullYear() });
      }
      const respostas = await Promise.all(periodos.map(p => api('GET', `/api/casais?mes=${p.mes}&ano=${p.ano}`)));
      for (const resposta of respostas) {
        for (const casal of resposta.casais) {
          if (casal.dataAniversario < iso(inicio) || casal.dataAniversario > iso(fim)) continue;
          const [ano, mes, dia] = casal.dataAniversario.split('-').map(Number);
          const nome = `${casal.nome} e ${casal.conjugeNome || 'cônjuge não informado'}`;
          eventos.push({ nome, rotulo: `💍 ${nome}`, detalhe: `${casal.anos} ${casal.anos === 1 ? 'ano' : 'anos'} de casamento`, data: new Date(ano, mes - 1, dia) });
        }
      }
    } catch (_) {
      falhaCasais = true;
    }
  }
  // Não deixar uma resposta antiga substituir uma consulta mais recente.
  if (consulta !== aniversariosInicioConsulta) return;
  if (verMembros !== pode('membros') || verCasais !== pode('casais')) {
    lista.replaceChildren(); cartao.hidden = true; return;
  }
  eventos.sort((a, b) => a.data - b.data || a.nome.localeCompare(b.nome, 'pt-BR'));
  lista.replaceChildren(...eventos.map(evento => el('div', { class: 'par' },
    el('div', {}, el('span', {}, evento.rotulo), el('div', { class: 'dica' }, evento.detalhe)),
    evento.data.getTime() === inicio.getTime()
      ? el('strong', { style: 'color:var(--primaria)' }, 'hoje')
      : el('span', { class: 'dica' }, evento.data.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' })))),
    ...(falhaCasais ? [el('p', { class: 'dica', role: 'status' }, 'Não foi possível consultar os aniversários de casamento. Atualize o painel para tentar novamente.')]
      : !eventos.length ? [el('p', { class: 'vazio-ck' }, 'Nenhum aniversário nos próximos 7 dias.')] : []));
}
