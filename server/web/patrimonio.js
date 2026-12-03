'use strict';

// Patrimônio no painel (computador): Equipamentos com a ficha ao lado, Empréstimos,
// Conferências e Acessos. Conferir, retirar e devolver lendo QR fica em /patrimonio/celular.
// As capacidades locais vêm do servidor, não do perfil do Bazar.
const PT_SITUACOES = { disponivel: 'Disponível', emUso: 'Em uso', emprestado: 'Emprestado', manutencao: 'Em manutenção', baixado: 'Baixado' };
const PT_COR_SITUACAO = { disponivel: 'ok', emUso: 'primaria', emprestado: 'aviso', manutencao: 'alerta', baixado: '' };
const PT_CONSERVACAO = [['bom', 'Bom'], ['regular', 'Regular'], ['reparo', 'Precisa de reparo']];
const PT_COR_CONSERVACAO = { bom: 'ok', regular: 'aviso', reparo: 'alerta' };
const PT_RESULTADOS = { presente: ['Presente', 'ok'], avariado: ['Avariado', 'aviso'], faltante: ['Faltante', 'alerta'] };
const PT_ABAS = ['patrimonio', 'patrimonioEmprestimos', 'patrimonioConferencias', 'patrimonioAcessos'];
const PT_VAZIO = { bens: [], recebidos: [], emprestimos: [], conferencias: [], locais: [], categorias: [] };
let ptContexto = { global: false, escopos: [] };
let ptDados = { ...PT_VAZIO };
let ptPessoasCache = null;
let ptCategoria = '';
let ptSelecionado = null;
let ptCarga = 0;
let ptSessao = 0;
let ptLinkAberto = false;
let ptAvisoDepois = '';
const ptSessaoValida = (geracao) => !!token && geracao === ptSessao;
const ptNomeEscopo = (id) => ptContexto.escopos.find((e) => e.id === id)?.nome || (id === 'igreja' ? 'Igreja / Uso geral' : id);
const ptGestao = (id) => ptContexto.global || ptContexto.escopos.some((e) => e.id === id && e.nivel === 'gestao');
const ptGestores = () => ptContexto.escopos.filter((e) => ptGestao(e.id));
const ptReais = (v) => v == null ? 'Não informado' : (v / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
const ptData = (v) => v ? new Date(v.length === 10 ? `${v}T12:00:00` : v).toLocaleString('pt-BR', v.length === 10 ? { dateStyle: 'short' } : { dateStyle: 'short', timeStyle: 'short' }) : 'Não informado';
const ptDiaIso = (d = new Date()) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
const ptDias = (de, ate) => Math.round((new Date(`${ate}T12:00:00`) - new Date(`${de}T12:00:00`)) / 86400000);
const PT_ACOES = { criacao: 'Cadastro', edicao: 'Cadastro atualizado', foto: 'Foto atualizada', movimentacao: 'Movimentação',
  emprestimo: 'Empréstimo', devolucao: 'Devolução', prorrogacao: 'Prazo prorrogado', manutencaoInicio: 'Manutenção iniciada',
  manutencaoConclusao: 'Manutenção concluída', baixa: 'Baixa' };

function ptDetalhesHistorico(h) {
  const d = h.detalhes || {};
  const rotulos = { nome: 'Equipamento', categoria: 'Categoria', serie: 'Série', localAnterior: 'Local anterior', localAtual: 'Local atual',
    localHabitual: 'Local habitual', descricao: 'Serviço', conclusao: 'Conclusão', observacao: 'Observações',
    observacaoDevolucao: 'Observações da devolução', motivoBaixa: 'Motivo da baixa', motivo: 'Motivo',
    custoCentavos: 'Custo do serviço', valorCentavos: 'Valor de aquisição', conservacao: 'Conservação',
    conservacaoDevolucao: 'Conservação na devolução', previsaoAnterior: 'Prazo anterior', previsaoDevolucao: 'Devolução prevista',
    responsavelNome: 'Responsável', destinoId: 'Destinatário', origem: 'Origem', codigosAntigos: 'Etiquetas antigas' };
  return Object.entries(d).filter(([k, v]) => rotulos[k] && v != null && v !== '' && !(Array.isArray(v) && !v.length)).map(([k, v]) => {
    let texto = String(v);
    if (k.endsWith('Centavos')) texto = ptReais(v);
    else if (k === 'codigosAntigos') texto = [].concat(v).join(' · ');
    else if (k === 'previsaoDevolucao' || k === 'previsaoAnterior') texto = ptData(v);
    else if (k.startsWith('conservacao')) texto = PT_CONSERVACAO.find(([id]) => id === v)?.[1] || texto;
    else if (k === 'destinoId') texto = d.destinoNome || (d.destinoTipo === 'ministerio' ? ptNomeEscopo(v) : texto);
    else if (k === 'origem') texto = v === 'doacao' ? 'Doação' : 'Compra';
    return `${rotulos[k]}: ${texto}`;
  }).join('\n');
}

function ptCentavos(valor) {
  let s = String(valor || '').replace(/R\$|\s/g, '').trim();
  if (!s) return null;
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.');
  if (!/^\d+(\.\d{1,2})?$/.test(s)) throw new Error('Informe o valor em reais, como 250,00.');
  const n = Math.round(Number(s) * 100);
  if (!Number.isSafeInteger(n)) throw new Error('Valor acima do limite permitido.');
  return n;
}

/** Quantidade digitada ("12", " 3 ") → inteiro de 1 a 100000; vazio = 1. */
function ptQuantidade(texto) {
  const t = String(texto ?? '').trim();
  if (!t) return 1;
  const n = /^\d+$/.test(t) ? Number(t) : NaN;
  if (!(n >= 1 && n <= 100000)) throw new Error('Quantidade deve ser um número inteiro de 1 a 100000.');
  return n;
}

/** Etiqueta antiga: comparação sem caixa e sem espaços, igual ao servidor. */
const ptChaveCodigo = (valor) => String(valor || '').toUpperCase().replace(/\s+/g, '');

/** Lista de etiquetas antigas do bem; sempre um array. */
const ptCodigosDe = (bem) => Array.isArray(bem?.codigosAntigos) ? bem.codigosAntigos : [];

/** Texto de planilha (CSV com ; , ou tabulação) → equipamentos para o cadastro em lote. */
function ptLerPlanilha(texto) {
  const linhas = String(texto || '').replace(/^﻿/, '').split(/\r?\n/).filter((l) => l.trim());
  if (linhas.length < 2) throw new Error('A planilha precisa do cabeçalho e de pelo menos um equipamento.');
  const separador = ['\t', ';', ','].map((s) => [s, linhas[0].split(s).length]).sort((a, b) => b[1] - a[1])[0][0];
  const celulas = (linha) => {
    const saida = []; let atual = ''; let aspas = false;
    for (let i = 0; i < linha.length; i++) {
      const c = linha[i];
      if (aspas) {
        if (c === '"' && linha[i + 1] === '"') { atual += '"'; i++; } else if (c === '"') aspas = false; else atual += c;
      } else if (c === '"') aspas = true;
      else if (c === separador) { saida.push(atual.trim()); atual = ''; } else atual += c;
    }
    saida.push(atual.trim());
    return saida;
  };
  const normal = (s) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z]/g, '');
  const COLUNAS = { nome: ['nome', 'equipamento', 'descricao', 'item', 'bem'], categoria: ['categoria', 'tipo'],
    serie: ['serie', 'numerodeserie', 'ndeserie', 'numeroserie'], localHabitual: ['local', 'localhabitual', 'onde', 'sala'],
    quantidade: ['quantidade', 'qtd', 'qtde', 'quant'], origem: ['origem'], valor: ['valor', 'valordeaquisicao', 'valoraquisicao', 'preco'],
    dataAquisicao: ['data', 'datadeaquisicao', 'dataaquisicao', 'aquisicao'], observacao: ['observacao', 'observacoes', 'obs'],
    codigosAntigos: ['codigoantigo', 'codigosantigos', 'etiqueta', 'etiquetaantiga', 'codigodebarras', 'codbarra', 'gs1', 'codigo'] };
  const cabecalho = celulas(linhas[0]).map(normal);
  const posicao = Object.fromEntries(Object.entries(COLUNAS).map(([campo, nomes]) => [campo, cabecalho.findIndex((h) => nomes.includes(h))]));
  if (posicao.nome < 0) throw new Error('Não achei a coluna "Equipamento" (ou "Nome") no cabeçalho.');
  const itens = []; const erros = [];
  linhas.slice(1).forEach((linha, i) => {
    const c = celulas(linha);
    const valor = (campo) => (posicao[campo] >= 0 ? c[posicao[campo]] || '' : '');
    if (!valor('nome')) return;
    const item = { nome: valor('nome'), categoria: valor('categoria') || 'Sem categoria', serie: valor('serie'),
      localHabitual: valor('localHabitual'), observacao: valor('observacao'),
      // Várias etiquetas na mesma célula separadas por "|".
      codigosAntigos: valor('codigosAntigos').split('|').map((c) => c.trim()).filter(Boolean),
      origem: normal(valor('origem')).startsWith('doa') ? 'doacao' : 'compra' };
    try {
      item.quantidade = ptQuantidade(valor('quantidade'));
      item.valorCentavos = ptCentavos(valor('valor'));
      const data = valor('dataAquisicao');
      const br = data.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/);
      item.dataAquisicao = !data ? null : br ? `${br[3]}-${br[2].padStart(2, '0')}-${br[1].padStart(2, '0')}`
        : /^\d{4}-\d{2}-\d{2}$/.test(data) ? data : (() => { throw new Error('data deve ser 25/03/2024'); })();
      itens.push(item);
    } catch (e) { erros.push(`Linha ${i + 2}: ${e.message}`); }
  });
  return { itens, erros };
}

/** Avisos do patrimônio (página Equipamentos e Visão geral). */
function ptAtencao(dados, hoje = ptDiaIso()) {
  const avisos = [];
  for (const e of dados.emprestimos || []) {
    if (e.estado !== 'aberto') continue;
    const fora = (e.itens || []).filter((i) => !i.devolvidoEm).map((i) => i.nome).join(', ');
    const dias = ptDias(hoje, e.previsaoDevolucao);
    if (dias < 0) avisos.push({ nivel: 'alerta', tipo: 'Atrasado', aba: 'patrimonioEmprestimos',
      texto: `${fora} com ${e.destinoNome}: ${-dias} ${dias === -1 ? 'dia' : 'dias'} de atraso` });
    else if (dias <= 3) avisos.push({ nivel: 'aviso', tipo: 'Vence logo', aba: 'patrimonioEmprestimos',
      texto: `${fora} com ${e.destinoNome}: volta ${dias === 0 ? 'hoje' : dias === 1 ? 'amanhã' : `em ${dias} dias`}` });
  }
  for (const b of dados.bens || []) {
    if (b.estado === 'manutencao' && b.manutencao?.iniciadaEm) {
      const dias = ptDias(b.manutencao.iniciadaEm.slice(0, 10), hoje);
      if (dias >= 14) avisos.push({ nivel: 'aviso', tipo: 'Manutenção', aba: 'patrimonio', bem: b.id, texto: `${b.nome} em manutenção há ${dias} dias` });
    } else if (b.conservacao === 'reparo' && ['disponivel', 'emUso'].includes(b.estado)) {
      avisos.push({ nivel: '', tipo: 'Reparo', aba: 'patrimonio', bem: b.id, texto: `${b.nome} precisa de reparo` });
    }
  }
  for (const c of dados.conferencias || []) {
    if (c.estado !== 'aberta') continue;
    const feitos = (c.itens || []).filter((i) => i.resultado).length;
    avisos.push({ nivel: 'primaria', tipo: 'Conferência', aba: 'patrimonioConferencias',
      texto: `Conferência ${c.local ? 'de ' + c.local : 'de ' + ptNomeEscopo(c.ministerioId)} aberta: ${feitos} de ${(c.itens || []).length}` });
  }
  const ordem = { alerta: 0, aviso: 1, primaria: 2, '': 3 };
  return avisos.sort((a, b) => ordem[a.nivel] - ordem[b.nivel]);
}

async function carregarPatrimonio() {
  const carga = ++ptCarga;
  const area = document.querySelector(`[data-painel="${PT_ABAS.includes(abaAtual) ? abaAtual : 'patrimonio'}"]`);
  area?.setAttribute('aria-busy', 'true');
  try {
    const [contexto, dados, pessoas] = await Promise.all([api('GET', '/api/patrimonio/contexto'), api('GET', '/api/patrimonio'),
      ptPessoasCache ? Promise.resolve(ptPessoasCache) : api('GET', '/api/patrimonio/pessoas')]);
    if (carga !== ptCarga) return;
    ptContexto = contexto;
    ptDados = { ...PT_VAZIO, ...dados };
    ptPessoasCache = pessoas;
    ptMensagem('');
    renderPatrimonio();
    if (ptAvisoDepois) { ptMensagem(ptAvisoDepois); ptAvisoDepois = ''; }
    if (!ptLinkAberto) {
      ptLinkAberto = true;
      const id = new URLSearchParams(location.search).get('bem');
      if (id) {
        try { ptSelecionado = id; renderPatrimonio(); await fichaPatrimonio(id); }
        catch (e) { if (carga === ptCarga) ptMensagem(e.message); }
      }
    }
  } catch (e) {
    if (carga !== ptCarga) return;
    ptDados = { ...PT_VAZIO };
    renderPatrimonio();
    ptMensagem(e.message);
  } finally { if (carga === ptCarga) area?.setAttribute('aria-busy', 'false'); }
}
for (const aba of PT_ABAS) carregar[aba] = carregarPatrimonio;

function ptMensagem(texto, ok = false) {
  for (const id of ['pt-erro', 'pt-emp-erro', 'pt-conf-erro', 'pt-ac-erro']) {
    const alvo = $(id);
    if (!alvo) continue;
    if (texto && alvo.closest('[data-painel]')?.hidden) continue;
    if (texto) mensagem(alvo, texto, ok); else alvo.textContent = '';
  }
}
const ptAcao = (f) => async () => {
  const sessao = ptSessao;
  try { await f(); } catch (e) { if (ptSessaoValida(sessao)) ptMensagem(e.message); }
};
const ptBotao = (texto, f, classe) => botao(texto, ptAcao(f), classe);
const ptVazio = (texto) => el('p', { class: 'pt-vazio' }, texto);
const ptPilula = (texto, cor = '') => el('span', { class: `pt-pilula ${cor}` }, texto);
const ptSituacao = (s) => ptPilula(PT_SITUACOES[s] || s, PT_COR_SITUACAO[s]);
const ptConservacao = (c) => ptPilula(PT_CONSERVACAO.find(([v]) => v === c)?.[1] || 'Não informado', PT_COR_CONSERVACAO[c]);
const ptNomePessoa = (id) => (ptPessoasCache || []).find((p) => p.id === id)?.nome || '';
const ptCelular = (conferencia) => '/patrimonio/celular' + (conferencia ? '?conferencia=' + encodeURIComponent(conferencia) : '');

function ptTabela(cabecalhos, linhas, direita = []) {
  return el('div', { class: 'pt-rolagem' }, el('table', { class: 'pt-tabela' },
    el('thead', {}, el('tr', {}, ...cabecalhos.map((h, i) => el('th', { scope: 'col', class: direita.includes(i) ? 'dir' : '' }, h)))),
    el('tbody', {}, ...linhas)));
}

function renderPatrimonio() {
  const atrasados = (ptDados.emprestimos || []).filter((e) => e.atrasado).length;
  const badge = $('badge-patrimonio');
  if (badge) { badge.textContent = atrasados; badge.hidden = !atrasados; }
  $('pt-locais')?.replaceChildren(...(ptDados.locais || []).map((l) => el('option', { value: l })));
  $('pt-categorias')?.replaceChildren(...(ptDados.categorias || []).map((c) => el('option', { value: c })));
  for (const id of ['pt-novo', 'pt-importar', 'pt-emp-novo', 'pt-conf-nova']) { if ($(id)) $(id).hidden = !ptGestores().length; }
  if (abaAtual === 'patrimonio') renderEquipamentosPatrimonio();
  else if (abaAtual === 'patrimonioEmprestimos') renderEmprestimosPatrimonio();
  else if (abaAtual === 'patrimonioConferencias') renderConferenciasPatrimonio();
  else if (abaAtual === 'patrimonioAcessos') ptAcao(renderAcessosPatrimonio)();
}

// ---------- Equipamentos ----------

function ptBensFiltrados() {
  const escopo = $('pt-escopo').value;
  const busca = $('pt-busca').value.toLocaleLowerCase('pt-BR').trim();
  const situacao = $('pt-situacao').value;
  return (ptDados.bens || []).filter((b) => (!escopo || b.ministerioId === escopo) &&
    (situacao ? b.estado === situacao : b.estado !== 'baixado') &&
    (!ptCategoria || b.categoria === ptCategoria) &&
    (!busca || `${b.codigo} ${b.nome} ${b.categoria} ${b.localAtual} ${b.serie || ''} ${ptCodigosDe(b).join(' ')}`.toLocaleLowerCase('pt-BR').includes(busca)));
}

function renderEquipamentosPatrimonio() {
  const selecionado = $('pt-escopo').value;
  $('pt-escopo').replaceChildren(el('option', { value: '' }, 'Todas as áreas'),
    ...ptContexto.escopos.map((e) => el('option', { value: e.id }, `${e.nome}${e.nivel === 'consulta' ? ' (consulta)' : ''}`)));
  $('pt-escopo').value = ptContexto.escopos.some((e) => e.id === selecionado) ? selecionado : '';
  const escopo = $('pt-escopo').value;
  $('pt-sobretitulo').textContent = escopo ? ptNomeEscopo(escopo) : 'Todas as áreas autorizadas';
  const daArea = (ptDados.bens || []).filter((b) => (!escopo || b.ministerioId === escopo) && b.estado !== 'baixado');
  const emprestimos = (ptDados.emprestimos || []).filter((e) => e.estado === 'aberto' && (!escopo || e.ministerioId === escopo));
  const atrasados = emprestimos.filter((e) => e.atrasado);
  const manutencao = daArea.filter((b) => b.estado === 'manutencao');
  const tile = (rotulo, valor, detalhe, alerta, aba) => el('button', { type: 'button', class: `pt-cartao pt-tile${alerta ? ' alerta' : ''}`,
    onclick: aba ? () => mostrarAba(aba) : () => { $('pt-situacao').value = alerta === null ? 'manutencao' : ''; renderEquipamentosPatrimonio(); } },
  el('span', {}, rotulo), el('strong', {}, String(valor)), el('small', {}, detalhe));
  const valor = daArea.reduce((s, b) => s + (b.valorCentavos || 0), 0);
  $('pt-tiles').replaceChildren(
    tile('Equipamentos', daArea.length, valor ? `${ptReais(valor)} de aquisição` : 'valores não informados'),
    tile('Emprestados', daArea.filter((b) => b.estado === 'emprestado').length,
      `${emprestimos.length} ${emprestimos.length === 1 ? 'empréstimo aberto' : 'empréstimos abertos'}`, false, 'patrimonioEmprestimos'),
    tile('Devolução atrasada', atrasados.length, atrasados.length ? `${atrasados[0].destinoNome}, desde ${ptData(atrasados[0].previsaoDevolucao)}` : 'nenhuma',
      atrasados.length > 0, 'patrimonioEmprestimos'),
    tile('Em manutenção', manutencao.length, manutencao.length ? manutencao.map((b) => b.nome).slice(0, 2).join(', ') : 'nenhum', null));

  const avisos = ptAtencao({ ...ptDados, bens: daArea, emprestimos, conferencias: (ptDados.conferencias || []).filter((c) => !escopo || c.ministerioId === escopo) });
  $('pt-atencao-cartao').hidden = !avisos.length;
  $('pt-atencao').replaceChildren(...avisos.slice(0, 6).map((a) => el('div', {}, el('span', {}, a.texto),
    el('button', { type: 'button', class: `pt-pilula ${a.nivel}`, onclick: () => (a.bem ? selecionarPatrimonio(a.bem) : mostrarAba(a.aba)) }, a.tipo))));

  const categorias = [...new Set(daArea.map((b) => b.categoria).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'pt-BR'));
  if (ptCategoria && !categorias.includes(ptCategoria)) ptCategoria = '';
  $('pt-chips').replaceChildren(...(categorias.length > 1 ? ['', ...categorias] : []).map((c) => el('button', {
    type: 'button', class: 'pt-chip', 'aria-pressed': String(c === ptCategoria),
    onclick: () => { ptCategoria = c; renderEquipamentosPatrimonio(); } }, c || 'Todas')));

  const bens = ptBensFiltrados();
  const linhas = bens.map((b) => {
    const miniatura = el('span', { class: 'pt-miniatura', 'aria-hidden': 'true' }, (b.categoria || '?').slice(0, 3));
    if (b.foto) ptFotoEm(miniatura, b);
    const linha = el('tr', { class: `pt-linha${b.id === ptSelecionado ? ' selecionada' : ''}`, tabindex: '0',
      onclick: () => selecionarPatrimonio(b.id), onkeydown: (e) => { if (e.key === 'Enter') selecionarPatrimonio(b.id); } },
    el('td', {}, el('div', { class: 'pt-com-foto' }, miniatura, el('div', {}, el('strong', {}, b.nome, (b.quantidade || 1) > 1 ? el('span', { class: 'pt-qtd' }, ` ×${b.quantidade}`) : null),
      el('small', { class: 'pt-codigo' }, b.codigo)))),
    el('td', {}, ptNomeEscopo(b.ministerioId)),
    el('td', {}, b.localAtual || 'Não informado', b.responsavelId ? el('small', {}, ptNomePessoa(b.responsavelId)) : null),
    el('td', {}, ptConservacao(b.conservacao)),
    el('td', {}, ptSituacao(b.estado)));
    return linha;
  });
  $('pt-lista').replaceChildren(bens.length ? ptTabela(['Equipamento', 'Área', 'Local atual', 'Conservação', 'Situação'], linhas)
    : ptVazio(daArea.length ? 'Nenhum equipamento neste filtro.' : ptGestores().length
      ? 'Nenhum equipamento cadastrado. Use "Cadastrar" ou "Importar planilha" para começar.' : 'Nenhum equipamento nas áreas que você acompanha.'));
  if (!ptSelecionado || !(ptDados.bens || []).some((b) => b.id === ptSelecionado)) {
    ptSelecionado = null;
    ptAreaFicha(false).replaceChildren(el('p', { class: 'pt-vazio' }, 'Escolha um equipamento na lista para ver a ficha, o histórico e as ações.'));
  }
}

async function ptFotoEm(alvo, b) {
  try {
    const url = await urlAutenticada(`/api/patrimonio/bens/${b.id}/foto?v=${encodeURIComponent(b.foto)}`);
    if (url && alvo.isConnected) alvo.replaceChildren(el('img', { src: url, alt: '' }));
  } catch { /* fica a sigla da categoria */ }
}

function selecionarPatrimonio(id) {
  ptSelecionado = id;
  if (abaAtual !== 'patrimonio') mostrarAba('patrimonio');
  $('pt-lista').querySelectorAll('tr.pt-linha').forEach((tr) => tr.classList.remove('selecionada'));
  ptAcao(() => fichaPatrimonio(id))();
  renderEquipamentosPatrimonio();
}

/** Onde a ficha aparece: ao lado da lista; no celular, abaixo (rola até ela). */
function ptAreaFicha(rolar = true) {
  const area = $('pt-ficha');
  if (rolar && window.matchMedia('(max-width: 1100px)').matches) setTimeout(() => area.scrollIntoView({ behavior: 'smooth', block: 'start' }), 50);
  return area;
}

async function ptPessoas() {
  if (!ptPessoasCache) ptPessoasCache = await api('GET', '/api/patrimonio/pessoas');
  return ptPessoasCache.map((m) => [m.id, m.nome]);
}
const ptCampoEscopo = () => ['Ministério / área', 'ministerioId', { opcoes: ptGestores().map((e) => [e.id, e.nome]), obrigatorio: true, valor: $('pt-escopo').value }];

async function fichaPatrimonio(id) {
  const sessao = ptSessao;
  const b = await api('GET', '/api/patrimonio/bens/' + encodeURIComponent(id));
  if (!ptSessaoValida(sessao)) return;
  const pessoas = await ptPessoas();
  if (!ptSessaoValida(sessao)) return;
  const tarefasCasa = await api('GET', `/api/patrimonio/bens/${encodeURIComponent(id)}/tarefas-casa`);
  if (!ptSessaoValida(sessao)) return;
  const area = ptAreaFicha();
  const gestao = ptGestao(b.ministerioId);
  const foto = b.foto ? el('div', { class: 'pt-foto-g' }) : null;
  if (b.foto) {
    const caminho = `/api/patrimonio/bens/${b.id}/foto?v=${encodeURIComponent(b.foto)}`;
    const url = await urlAutenticada(caminho);
    if (!ptSessaoValida(sessao)) {
      if (url) { URL.revokeObjectURL(url); if (_urlsAutenticadas.get(caminho) === url) _urlsAutenticadas.delete(caminho); }
      return;
    }
    if (url) foto.append(el('img', { src: url, alt: b.nome }));
  }
  const emprestimo = b.estado === 'emprestado'
    ? (ptDados.emprestimos || []).find((e) => e.estado === 'aberto' && (e.bemIds || []).includes(b.id)
      && (e.itens || []).some((i) => i.bemId === b.id && !i.devolvidoEm)) : null;
  const acoes = el('div', { class: 'pt-acoes' });
  if (gestao && b.estado !== 'baixado') {
    acoes.append(ptBotao('Solicitar manutenção', () => solicitarManutencaoCasaPatrimonio(b), 'pequeno'));
    if (emprestimo) acoes.append(
      ptBotao('Registrar devolução', () => devolverPatrimonio(emprestimo, [b.id]), 'pequeno'),
      ptBotao('Prorrogar', () => prorrogarPatrimonio(emprestimo)),
      ptBotao('Lembrar', () => lembrarPatrimonio(emprestimo)));
    if (['disponivel', 'emUso'].includes(b.estado)) acoes.append(
      ptBotao('Emprestar', () => emprestarPatrimonio(b), 'pequeno'),
      ptBotao('Movimentar', () => movimentarPatrimonio(b)),
      ptBotao('Manutenção', () => manutencaoPatrimonio(b, false)));
    if (b.estado === 'manutencao') acoes.append(ptBotao('Concluir manutenção', () => manutencaoPatrimonio(b, true), 'pequeno'));
    acoes.append(ptBotao('Editar', () => cadastroPatrimonio(b)));
  }
  acoes.append(ptBotao('Etiqueta', () => baixarArquivo(`/api/patrimonio/etiquetas.pdf?ids=${b.id}`, `etiqueta-${b.codigo}.pdf`)));
  if (gestao && ['disponivel', 'emUso'].includes(b.estado)) acoes.append(ptBotao('Dar baixa', () => baixarPatrimonio(b), 'perigo pequeno'));

  const dados = [
    ['Área', ptNomeEscopo(b.ministerioId)], ['Quantidade', String(b.quantidade || 1)], ['Local atual', b.localAtual], ['Local habitual', b.localHabitual],
    ['Responsável', pessoas.find(([pid]) => pid === b.responsavelId)?.[1] || 'Não informado'],
    ['Número de série', b.serie || 'Não informado'], ['Etiquetas antigas', ptCodigosDe(b).join(' · ') || 'Não informado'],
    ['Origem', b.origem === 'doacao' ? 'Doação' : 'Compra'],
    ['Aquisição', b.dataAquisicao ? ptData(b.dataAquisicao) : 'Não informada'], ['Valor de aquisição', ptReais(b.valorCentavos)],
  ];
  const partes = [
    el('div', { class: 'pt-ficha-topo' },
      el('div', {}, el('p', { class: 'pt-codigo' }, `${b.codigo} · ${b.categoria || 'Sem categoria'}`), el('h2', {}, b.nome)),
      el('button', { type: 'button', class: 'pt-fechar', 'aria-label': 'Fechar ficha', onclick: () => { ptSelecionado = null; renderEquipamentosPatrimonio(); } }, '×')),
    ...(foto ? [foto] : []),
    el('div', { class: 'pt-acoes' }, ptSituacao(b.estado), ptConservacao(b.conservacao)),
  ];
  if (emprestimo) {
    const dias = ptDias(ptDiaIso(), emprestimo.previsaoDevolucao);
    partes.push(el('div', { class: `pt-emprestimo-box${emprestimo.atrasado ? ' atrasado' : ''}` },
      el('strong', {}, `Com ${emprestimo.destinoNome}`),
      el('span', {}, `Retirou: ${emprestimo.responsavelNome || '—'} · volta ${ptData(emprestimo.previsaoDevolucao)}`),
      el('span', {}, dias < 0 ? `${-dias} ${dias === -1 ? 'dia' : 'dias'} de atraso` : dias === 0 ? 'vence hoje' : `faltam ${dias} ${dias === 1 ? 'dia' : 'dias'}`)));
  }
  if (b.estado === 'baixado') partes.push(el('p', { class: 'dica' }, `Baixado em ${ptData(b.baixadoEm)}: ${b.motivoBaixa || ''}`));
  partes.push(acoes, el('dl', { class: 'pt-ficha-dados' }, ...dados.flatMap(([k, v]) => [el('dt', {}, k), el('dd', {}, v || 'Não informado')])));
  if (b.observacao) partes.push(el('p', { class: 'pt-observacao' }, b.observacao));

  if (gestao && b.estado !== 'baixado') {
    const arquivo = el('input', { type: 'file', accept: 'image/jpeg,image/png', 'aria-label': 'Foto do equipamento' });
    const erroFoto = el('p', { role: 'alert', class: 'erro' });
    arquivo.addEventListener('change', async () => {
      if (!arquivo.files[0]) return;
      arquivo.disabled = true;
      try {
        await api('POST', `/api/patrimonio/bens/${b.id}/foto`, arquivo.files[0], { bruto: true, tipo: arquivo.files[0].type });
        if (!ptSessaoValida(sessao)) return;
        await carregarPatrimonio();
        if (ptSessaoValida(sessao)) await fichaPatrimonio(b.id);
      } catch (e) { erroFoto.textContent = e.message; }
      finally { arquivo.disabled = false; }
    });
    partes.push(el('label', { class: 'pt-foto-envio' }, b.foto ? 'Trocar a foto' : 'Adicionar foto', arquivo), erroFoto);
    if (b.foto) partes.push(ptBotao('Remover foto', async () => {
      await api('DELETE', `/api/patrimonio/bens/${b.id}/foto`);
      if (!ptSessaoValida(sessao)) return;
      await carregarPatrimonio();
      if (ptSessaoValida(sessao)) await fichaPatrimonio(b.id);
    }));
  }
  partes.push(el('h3', {}, 'Manutenções e tarefas da Gestão da Casa'),
    el('p', { class: 'dica' }, 'Solicitar ou concluir uma tarefa não altera a situação nem a conservação do bem. A equipe atualiza esses dados no Patrimônio.'),
    ...(tarefasCasa.length ? tarefasCasa.map(ptTarefaCasa) : [ptVazio('Nenhuma tarefa vinculada a este bem.')]));
  partes.push(el('h3', {}, 'Histórico'), el('ol', { class: 'pt-tempo' },
    ...(b.historico || []).slice().reverse().map((h) => el('li', {},
      el('b', {}, PT_ACOES[h.acao] || h.acao || 'Registro'),
      el('span', { class: 'pt-detalhes-historico' }, ptDetalhesHistorico(h)),
      el('small', {}, `${ptData(h.data)} · ${h.autorNome || h.usuarioNome || h.por || ''}`)))));
  area.replaceChildren(...partes.filter(Boolean));
}

// ---------- Formulários ----------

function solicitarManutencaoCasaPatrimonio(b) {
  ptFormulario(`Solicitar manutenção · ${b.codigo}`, [
    ['O que precisa ser feito?', 'titulo', { obrigatorio: true, valor: `Manutenção: ${b.nome}`.slice(0, 160), maximo: 160, largo: true }],
    ['Prazo desejado', 'prazo', { tipo: 'date', obrigatorio: true, valor: ptDiaIso() }],
    ['Prioridade', 'prioridade', { opcoes: [['normal', 'Normal'], ['alta', 'Alta'], ['baixa', 'Baixa']] }],
    ['Detalhes', 'detalhes', { tipo: 'textarea', largo: true, maximo: 2000,
      ajuda: 'A equipe da Gestão da Casa definirá o responsável e registrará a execução.' }],
  ], (v) => api('POST', `/api/patrimonio/bens/${encodeURIComponent(b.id)}/tarefas-casa`, v), 'Enviar solicitação');
}

function ptTarefaCasa(t) {
  const estados = { aberta: 'A fazer', emAndamento: 'Em andamento', concluida: 'Concluída', cancelada: 'Cancelada' };
  const reais = (v) => Number(v).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
  return el('div', { class: 'pt-cartao' }, el('strong', {}, t.titulo),
    el('p', {}, `${estados[t.estado] || t.estado} · prazo ${ptData(t.prazo)}`),
    el('p', { class: 'dica' }, `Responsável: ${t.responsavel || 'A definir'}`),
    t.detalhes ? el('p', {}, t.detalhes) : null,
    t.estado === 'concluida' ? el('p', {}, `Concluída em ${ptData(t.concluidaEm)} por ${t.executor || 'Não informado'}`) : null,
    t.valor != null ? el('p', {}, `Valor gasto: ${reais(t.valor)}`) : null,
    t.valorEstimado != null ? el('p', { class: 'dica' }, `Valor estimado: ${reais(t.valorEstimado)}`) : null,
    t.observacao ? el('p', {}, t.observacao) : null,
    pode('gestaoCasa') ? ptBotao('Abrir na Gestão da Casa', async () => {
      const sessao = ptSessao;
      const dados = await api('GET', '/api/casa');
      if (!ptSessaoValida(sessao)) return;
      const tarefa = dados.tarefas.find((x) => x.id === t.id);
      if (!tarefa) throw new Error('Tarefa não encontrada.');
      abrirTarefaCasa(tarefa);
    }, 'secundario pequeno') : null);
}

function ptJanela(titulo) {
  const id = `pt-dialogo-${Date.now()}`;
  const dlg = el('dialog', { class: 'pt-dialogo', 'aria-labelledby': id });
  const corpo = el('div', {}, el('h2', { id }, titulo));
  dlg.append(corpo); document.body.append(dlg);
  dlg.addEventListener('close', () => dlg.remove(), { once: true });
  dlg.showModal();
  return { dlg, corpo };
}

/** Confirmação dentro do painel, sem a caixa do navegador. */
function ptConfirmar(titulo, texto, rotulo, perigo = false) {
  return new Promise((resolver) => {
    const { dlg, corpo } = ptJanela(titulo);
    let resposta = false;
    dlg.addEventListener('close', () => resolver(resposta), { once: true });
    corpo.append(el('p', {}, texto), el('div', { class: 'dialogo-acoes' },
      botao('Voltar', () => dlg.close()),
      botao(rotulo, () => { resposta = true; dlg.close(); }, perigo ? 'perigo' : '')));
  });
}

/** Lista de etiquetas antigas: digitou/leu, adiciona; × remove. */
function ptCampoCodigos(iniciais) {
  const lista = [...(iniciais || [])];
  const chips = el('div', { class: 'pt-codigos-lista' });
  const campo = el('input', { type: 'text', maxlength: 120, autocomplete: 'off', 'aria-label': 'Etiqueta antiga ou código de barras', placeholder: 'Etiqueta antiga ou código de barras' });
  const adicionar = el('button', { type: 'button', class: 'botao secundario pequeno' }, 'Adicionar');
  const erro = el('small', { class: 'erro', role: 'alert' });
  const caixa = el('div', { class: 'pt-codigos' });
  const desenhar = () => chips.replaceChildren(...lista.map((codigo, i) => el('span', { class: 'pt-etiqueta' }, codigo,
    el('button', { type: 'button', class: 'pt-etiqueta-x', 'aria-label': `Remover ${codigo}`, onclick: () => { lista.splice(i, 1); desenhar(); } }, '×'))));
  const incluir = () => {
    const valor = campo.value.trim();
    if (!valor) return;
    if (lista.length >= 10) { erro.textContent = 'Até 10 etiquetas por equipamento.'; return; }
    if (lista.some((c) => ptChaveCodigo(c) === ptChaveCodigo(valor))) { erro.textContent = 'Este código já está na lista.'; return; }
    lista.push(valor); campo.value = ''; erro.textContent = ''; desenhar();
  };
  adicionar.addEventListener('click', incluir);
  campo.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); incluir(); } });
  caixa.valor = () => {
    // Quem digitou/leu e foi direto ao Salvar não perde a última etiqueta.
    const pendente = campo.value.trim();
    if (pendente) { lista.push(pendente); campo.value = ''; desenhar(); }
    return [...lista];
  };
  caixa.append(chips, el('div', { class: 'pt-codigos-linha' }, campo, adicionar), erro);
  desenhar();
  return caixa;
}

/** Campos: [rótulo, chave, {tipo, opcoes, checks, lista, obrigatorio, largo, valor, ajuda}]. */
function ptFormulario(titulo, campos, salvar, textoSalvar = 'Salvar') {
  const sessao = ptSessao;
  const { dlg, corpo } = ptJanela(titulo);
  const form = el('form', { class: 'pt-form' });
  const inputs = {};
  for (const [nome, chave, o = {}] of campos) {
    let input;
    if (o.checks) {
      input = el('div', { class: 'pt-checks', role: 'group', 'aria-label': nome });
      input.definir = (opcoes, marcados = []) => input.replaceChildren(...(opcoes.length ? opcoes.map(([v, r]) => el('label', {},
        el('input', { type: 'checkbox', value: v, checked: marcados.includes(v) }), r)) : [el('p', { class: 'dica' }, o.semOpcoes || 'Nada para escolher.')]));
      input.definir(o.opcoes || [], o.valor || []);
    } else if (o.opcoes) {
      input = el('select', {});
      for (const [valor, rotulo] of o.opcoes) input.append(el('option', { value: valor }, rotulo));
      input.value = o.opcoes.some(([v]) => v === o.valor) ? o.valor : (o.opcoes[0]?.[0] ?? '');
    } else if (o.tipo === 'textarea') input = el('textarea', { maxlength: o.maximo || 1000 });
    else if (o.tipo === 'checkbox') input = el('input', { type: 'checkbox' });
    else if (o.tipo === 'file') input = el('input', { type: 'file', accept: o.accept });
    else if (o.tipo === 'codigos') input = ptCampoCodigos(o.valor || []);
    else input = el('input', { type: o.tipo || 'text', inputmode: o.inputmode, maxlength: o.maximo || 200, list: o.lista });
    if (!o.checks && o.tipo !== 'codigos') {
      input.name = chave;
      input.setAttribute('aria-label', nome);
      input.required = !!o.obrigatorio;
      if (!o.opcoes && o.tipo !== 'checkbox' && o.tipo !== 'file') input.value = o.valor ?? '';
    }
    if (o.tipo === 'file' && o.previa) {
      // Prévia da foto escolhida (ou da atual, na edição), antes de salvar.
      const previa = el('div', { class: 'pt-foto-g pt-previa-foto' });
      if (o.previa !== true) previa.append(el('img', { src: o.previa, alt: 'Foto atual' }));
      else previa.hidden = true;
      input.addEventListener('change', () => {
        const f = input.files[0];
        previa.querySelector('img')?.remove();
        if (f) previa.append(el('img', { src: URL.createObjectURL(f), alt: 'Foto escolhida' }));
        previa.hidden = !previa.querySelector('img');
      });
      input.previa = previa;
    }
    inputs[chave] = input;
    form.append(o.tipo === 'checkbox'
      ? el('label', { class: 'pt-largo pt-confirma' }, input, nome)
      : el(o.checks || o.tipo === 'codigos' ? 'div' : 'label', { class: o.largo || o.checks || o.tipo === 'codigos' ? 'pt-largo' : '' }, o.checks || o.tipo === 'codigos' ? el('span', { class: 'pt-rotulo' }, nome) : nome, input,
        o.ajuda ? el('small', { class: 'dica' }, o.ajuda) : null, input.previa || null));
  }
  const erro = el('p', { class: 'erro pt-largo', role: 'alert' });
  const enviar = el('button', { type: 'submit', class: 'botao' }, textoSalvar);
  form.append(erro, el('div', { class: 'dialogo-acoes pt-largo' }, botao('Cancelar', () => dlg.close()), enviar));
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    if (enviar.disabled) return;
    enviar.disabled = true;
    erro.textContent = '';
    try {
      const valores = {};
      for (const [nome, chave, o = {}] of campos) {
        const i = inputs[chave];
        if (o.checks) {
          valores[chave] = [...i.querySelectorAll('input:checked')].map((x) => x.value);
          if (o.obrigatorio && !valores[chave].length) throw new Error(`Escolha ao menos um item em "${nome}".`);
        } else if (o.tipo === 'codigos') valores[chave] = i.valor();
        else valores[chave] = o.tipo === 'checkbox' ? i.checked : o.tipo === 'file' ? (i.files[0] || null) : i.value.trim();
      }
      await salvar(valores);
      if (!ptSessaoValida(sessao)) return;
      dlg.close();
      await carregarPatrimonio();
      if (ptSelecionado && ptSessaoValida(sessao) && abaAtual === 'patrimonio') await fichaPatrimonio(ptSelecionado);
    } catch (ex) { erro.textContent = ex.message; }
    finally { enviar.disabled = false; }
  });
  corpo.append(form);
  form.querySelector('input, select, textarea')?.focus();
  return { dlg, corpo, form, inputs };
}

async function cadastroPatrimonio(bem) {
  const sessao = ptSessao;
  const pessoas = await ptPessoas();
  if (!ptSessaoValida(sessao)) return;
  const ocupado = bem && ['emprestado', 'manutencao'].includes(bem.estado);
  const fotoAtual = bem?.foto ? await urlAutenticada(`/api/patrimonio/bens/${bem.id}/foto?v=${encodeURIComponent(bem.foto)}`).catch(() => null) : null;
  if (!ptSessaoValida(sessao)) return;
  const campos = [
    ...(!bem ? [ptCampoEscopo()] : []),
    ['Equipamento', 'nome', { obrigatorio: true, valor: bem?.nome, maximo: 160 }],
    ['Categoria', 'categoria', { obrigatorio: true, valor: bem?.categoria, lista: 'pt-categorias', maximo: 80 }],
    ['Quantidade', 'quantidade', { inputmode: 'numeric', valor: String(bem?.quantidade || 1), maximo: 6,
      ajuda: 'Mais de 1 para itens iguais com uma etiqueta só (ex.: 12 cabos XLR).' }],
    ['Número de série', 'serie', { valor: bem?.serie }],
    ['Etiquetas antigas / código de barras', 'codigosAntigos', { tipo: 'codigos', valor: ptCodigosDe(bem),
      ajuda: 'Opcional. Plaqueta antiga ou código GS1 que já identifica o equipamento: continua localizando o item sem trocar o PAT. Digite e adicione, ou use o leitor de código.' }],
    ['Origem', 'origem', { opcoes: [['compra', 'Compra'], ['doacao', 'Doação']], valor: bem?.origem || 'compra' }],
    ['Data de aquisição', 'dataAquisicao', { tipo: 'date', valor: bem?.dataAquisicao }],
    ['Valor de aquisição (R$)', 'valor', { inputmode: 'decimal', valor: bem?.valorCentavos == null ? '' : (bem.valorCentavos / 100).toFixed(2).replace('.', ',') }],
    ['Local habitual', 'localHabitual', { obrigatorio: true, valor: bem?.localHabitual, lista: 'pt-locais', ajuda: 'Onde o equipamento fica guardado normalmente.' }],
    ...(!ocupado ? [
      ['Responsável', 'responsavelId', { opcoes: [['', 'Não informado'], ...pessoas], valor: bem?.responsavelId }],
      ['Conservação', 'conservacao', { opcoes: PT_CONSERVACAO, valor: bem?.conservacao || 'bom' }],
    ] : []),
    ['Observações', 'observacao', { tipo: 'textarea', largo: true, valor: bem?.observacao }],
    [bem?.foto ? 'Trocar a foto' : 'Foto', 'foto', { tipo: 'file', accept: 'image/jpeg,image/png', largo: true, previa: fotoAtual || true,
      ajuda: 'Opcional. JPG ou PNG, até 15 MB. No celular, dá para tirar a foto na hora.' }],
    ...(!bem ? [['Cadastrar outro em seguida', 'continuar', { tipo: 'checkbox' }]] : []),
  ];
  let continuar = false;
  const f = ptFormulario(bem ? `Editar ${bem.codigo}` : 'Cadastrar equipamento', campos, async (v) => {
    const foto = v.foto; delete v.foto; // a foto vai pelo envio próprio, depois de salvar
    if (foto && !['image/jpeg', 'image/png'].includes(foto.type)) throw new Error('A foto precisa ser JPG ou PNG.');
    if (foto && foto.size > 15 * 1024 * 1024) throw new Error('A foto passa de 15 MB. Escolha uma menor.');
    v.valorCentavos = ptCentavos(v.valor); delete v.valor;
    v.quantidade = ptQuantidade(v.quantidade);
    if (!v.dataAquisicao) v.dataAquisicao = null;
    if (!ocupado && !v.responsavelId) v.responsavelId = null;
    continuar = !!v.continuar; delete v.continuar;
    const salvo = await api(bem ? 'PUT' : 'POST', '/api/patrimonio/bens' + (bem ? '/' + bem.id : ''), v);
    ptSelecionado = salvo.id;
    if (foto) {
      try {
        await api('POST', `/api/patrimonio/bens/${salvo.id}/foto`, foto, { bruto: true, tipo: foto.type });
      } catch (e) {
        // O equipamento já foi salvo: fecha o formulário (para não cadastrar de novo) e avisa.
        ptAvisoDepois = `${salvo.codigo} foi salvo, mas a foto não foi enviada: ${e.message} Tente pela ficha.`;
      }
    }
  });
  if (!bem) f.dlg.addEventListener('close', () => { if (continuar) setTimeout(ptAcao(() => cadastroPatrimonio()), 0); }, { once: true });
}

async function movimentarPatrimonio(b) {
  const sessao = ptSessao;
  const pessoas = await ptPessoas();
  if (!ptSessaoValida(sessao)) return;
  ptFormulario(`Movimentar ${b.codigo}`, [
    ['Local atual', 'localAtual', { obrigatorio: true, valor: b.localAtual, lista: 'pt-locais' }],
    ['Responsável', 'responsavelId', { opcoes: [['', 'Não informado'], ...pessoas], valor: b.responsavelId }],
    ['Observações', 'observacao', { tipo: 'textarea', largo: true }],
  ], (v) => api('POST', `/api/patrimonio/bens/${b.id}/movimentar`, { ...v, responsavelId: v.responsavelId || null }));
}

function manutencaoPatrimonio(b, concluir) {
  ptFormulario(`${concluir ? 'Concluir' : 'Iniciar'} manutenção · ${b.codigo}`, [
    ['Serviço / descrição', 'descricao', { tipo: 'textarea', obrigatorio: true, largo: true }],
    ['Custo do serviço (R$)', 'custo', { inputmode: 'decimal',
      valor: concluir && b.manutencao?.custoCentavos != null ? (b.manutencao.custoCentavos / 100).toFixed(2).replace('.', ',') : '',
      ajuda: 'Custo total do serviço. Ao concluir, deixe vazio para manter o valor registrado.' }],
    ...(concluir ? [['Conservação após o serviço', 'conservacao', { opcoes: PT_CONSERVACAO, valor: 'bom' }]] : []),
  ], (v) => api('POST', `/api/patrimonio/bens/${b.id}/manutencao${concluir ? '/concluir' : ''}`,
    { descricao: v.descricao, ...(v.custo.trim() ? { custoCentavos: ptCentavos(v.custo) } : {}),
      ...(concluir ? { conservacao: v.conservacao } : {}) }));
}

function baixarPatrimonio(b) {
  ptFormulario(`Dar baixa · ${b.codigo} ${b.nome}`, [
    ['Motivo da baixa', 'motivo', { tipo: 'textarea', obrigatorio: true, largo: true }],
    ['Entendo que a baixa é definitiva. O equipamento e o histórico continuam guardados.', 'confirmo', { tipo: 'checkbox' }],
  ], async (v) => {
    if (!v.confirmo) throw new Error('Marque a confirmação para dar baixa.');
    await api('POST', `/api/patrimonio/bens/${b.id}/baixa`, { motivo: v.motivo });
  }, 'Dar baixa');
}

async function emprestarPatrimonio(bem) {
  const sessao = ptSessao;
  const escopos = ptGestores();
  if (!escopos.length) throw new Error('Somente a Gestão pode registrar empréstimos.');
  const pessoas = await ptPessoas();
  const ministerios = (await api('GET', '/api/patrimonio/ministerios')).map((m) => [m.id, m.nome]);
  if (!ptSessaoValida(sessao)) return;
  const amanha = new Date(); amanha.setDate(amanha.getDate() + 7);
  const f = ptFormulario('Registrar empréstimo', [
    ['Ministério de origem', 'ministerioId', { opcoes: escopos.map((e) => [e.id, e.nome]), valor: bem?.ministerioId || $('pt-escopo').value, obrigatorio: true }],
    ['Equipamentos', 'bemIds', { checks: true, obrigatorio: true, semOpcoes: 'Nenhum equipamento disponível nesta área.' }],
    ['Emprestar para', 'destinoTipo', { opcoes: [['membro', 'Membro'], ['ministerio', 'Ministério']] }],
    ['Destinatário', 'destinoId', { opcoes: pessoas, obrigatorio: true }],
    ['Quem retira', 'responsavelId', { opcoes: pessoas, obrigatorio: true }],
    ['Devolução prevista', 'previsaoDevolucao', { tipo: 'date', obrigatorio: true, valor: ptDiaIso(amanha) }],
    ['Observações', 'observacao', { tipo: 'textarea', largo: true }],
  ], async (v) => {
    delete v.ministerioId;
    await api('POST', '/api/patrimonio/emprestimos', v);
  }, 'Registrar retirada');
  const equipamentos = () => f.inputs.bemIds.definir((ptDados.bens || [])
    .filter((b) => b.ministerioId === f.inputs.ministerioId.value && ['disponivel', 'emUso'].includes(b.estado))
    .map((b) => [b.id, `${b.codigo} · ${b.nome}`]), bem ? [bem.id] : []);
  equipamentos();
  f.inputs.ministerioId.addEventListener('change', equipamentos);
  f.inputs.destinoTipo.addEventListener('change', () => {
    const opcoes = f.inputs.destinoTipo.value === 'membro' ? pessoas : ministerios.filter(([id]) => id !== f.inputs.ministerioId.value);
    f.inputs.destinoId.replaceChildren(...opcoes.map(([id, nome]) => el('option', { value: id }, nome)));
  });
  f.inputs.destinoId.addEventListener('change', () => {
    if (f.inputs.destinoTipo.value === 'membro') f.inputs.responsavelId.value = f.inputs.destinoId.value;
  });
}

function devolverPatrimonio(e, marcados) {
  const pendentes = (e.itens || []).filter((i) => !i.devolvidoEm);
  ptFormulario(`Registrar devolução · ${e.destinoNome}`, [
    ['Equipamentos que voltaram', 'bemIds', { checks: true, obrigatorio: true, opcoes: pendentes.map((i) => [i.bemId, `${i.codigo} · ${i.nome}`]),
      valor: marcados || pendentes.map((i) => i.bemId) }],
    ['Conservação na devolução', 'conservacao', { opcoes: PT_CONSERVACAO }],
    ['Observações / avarias', 'observacao', { tipo: 'textarea', largo: true }],
  ], (v) => api('POST', `/api/patrimonio/emprestimos/${e.id}/devolver`, v), 'Confirmar devolução');
}

function prorrogarPatrimonio(e) {
  const nova = new Date(`${e.previsaoDevolucao}T12:00:00`);
  if (nova < new Date()) nova.setTime(Date.now());
  nova.setDate(nova.getDate() + 7);
  ptFormulario(`Prorrogar empréstimo · ${e.destinoNome}`, [
    ['Nova data de devolução', 'previsaoDevolucao', { tipo: 'date', obrigatorio: true, valor: ptDiaIso(nova),
      ajuda: `Prazo atual: ${ptData(e.previsaoDevolucao)}. Vale para os equipamentos que ainda não voltaram.` }],
    ['Motivo', 'observacao', { tipo: 'textarea', largo: true }],
  ], (v) => api('POST', `/api/patrimonio/emprestimos/${e.id}/prorrogar`, v), 'Prorrogar');
}

async function lembrarPatrimonio(e) {
  const l = await api('GET', `/api/patrimonio/emprestimos/${e.id}/lembrete`);
  if (l.telefone) {
    window.open(`https://api.whatsapp.com/send/?phone=${l.telefone}&text=${encodeURIComponent(l.texto)}`, '_blank', 'noopener');
    return;
  }
  const { dlg, corpo } = ptJanela('Lembrete de devolução');
  const caixa = el('textarea', { rows: 6, readonly: true, 'aria-label': 'Texto do lembrete' });
  caixa.value = l.texto;
  const aviso = el('p', { class: 'dica', role: 'status' }, `${l.responsavelNome || 'Quem retirou'} não tem WhatsApp no cadastro de membros. Copie o texto e envie por onde preferir.`);
  corpo.append(aviso, caixa, el('div', { class: 'dialogo-acoes' }, botao('Fechar', () => dlg.close()),
    botao('Copiar texto', async () => {
      try { await navigator.clipboard.writeText(l.texto); aviso.textContent = 'Texto copiado.'; }
      catch { caixa.select(); aviso.textContent = 'Selecione e copie o texto.'; }
    }, '')));
}

function importarPatrimonio() {
  const sessao = ptSessao;
  const { dlg, corpo } = ptJanela('Importar equipamentos de uma planilha');
  const area = el('select', { 'aria-label': 'Ministério / área' }, ...ptGestores().map((e) => el('option', { value: e.id }, e.nome)));
  if (ptGestores().some((e) => e.id === $('pt-escopo').value)) area.value = $('pt-escopo').value;
  const arquivo = el('input', { type: 'file', accept: '.csv,.txt,text/csv,text/plain', 'aria-label': 'Arquivo CSV' });
  const texto = el('textarea', { rows: 6, placeholder: 'Equipamento;Quantidade;Categoria;Local;Série;Origem;Valor;Data;Observações;Código antigo\nMesa de som X32;1;Som;Sala de som;S123;Compra;18900,00;10/03/2022;;7891234567895', 'aria-label': 'Conteúdo da planilha' });
  const previa = el('div', { class: 'pt-previa', 'aria-live': 'polite' });
  const erro = el('p', { class: 'erro', role: 'alert' });
  const enviar = el('button', { type: 'button', class: 'botao', disabled: true }, 'Cadastrar');
  let lidos = [];
  const ler = () => {
    erro.textContent = ''; lidos = []; enviar.disabled = true; previa.replaceChildren();
    if (!texto.value.trim()) return;
    try {
      const { itens, erros } = ptLerPlanilha(texto.value);
      lidos = itens;
      const temEtiquetas = itens.some((i) => (i.codigosAntigos || []).length);
      previa.append(el('p', {}, el('b', {}, `${itens.length} ${itens.length === 1 ? 'equipamento' : 'equipamentos'}`), ' prontos para cadastrar.'),
        ...(erros.length ? [el('p', { class: 'erro' }, `${erros.length} linha(s) com problema: ${erros.slice(0, 4).join('; ')}`)] : []),
        ptTabela(temEtiquetas ? ['Equipamento', 'Qtd', 'Categoria', 'Local', 'Valor', 'Etiquetas antigas'] : ['Equipamento', 'Qtd', 'Categoria', 'Local', 'Valor'],
          itens.slice(0, 8).map((i) => el('tr', {},
            el('td', {}, i.nome), el('td', {}, String(i.quantidade)), el('td', {}, i.categoria), el('td', {}, i.localHabitual || 'Não informado'),
            el('td', {}, i.valorCentavos == null ? '' : ptReais(i.valorCentavos)),
            temEtiquetas ? el('td', {}, (i.codigosAntigos || []).join(' · ')) : null))),
        itens.length > 8 ? el('p', { class: 'dica' }, `e mais ${itens.length - 8}.`) : '');
      enviar.textContent = `Cadastrar ${itens.length}`;
      enviar.disabled = !itens.length || erros.length > 0;
    } catch (e) { erro.textContent = e.message; }
  };
  texto.addEventListener('input', ler);
  arquivo.addEventListener('change', async () => {
    const f = arquivo.files[0]; if (!f) return;
    const bytes = await f.arrayBuffer();
    let conteudo = new TextDecoder('utf-8').decode(bytes);
    if (conteudo.includes('�')) conteudo = new TextDecoder('windows-1252').decode(bytes); // Excel em português
    texto.value = conteudo; ler();
  });
  enviar.addEventListener('click', async () => {
    if (enviar.disabled) return;
    enviar.disabled = true;
    try {
      const novos = await api('POST', '/api/patrimonio/bens/lote', { ministerioId: area.value, itens: lidos });
      if (!ptSessaoValida(sessao)) return;
      dlg.close();
      await carregarPatrimonio();
      ptMensagem(`${novos.length} equipamentos cadastrados (${novos[0].codigo} a ${novos[novos.length - 1].codigo}). Imprima as etiquetas pelo botão "Etiquetas".`, true);
    } catch (e) { erro.textContent = e.message; enviar.disabled = false; }
  });
  corpo.append(
    el('p', { class: 'dica' }, 'Salve a planilha como CSV (no Excel: Salvar como › CSV) ou copie as células e cole abaixo. A primeira linha é o cabeçalho. Só "Equipamento" é obrigatória; sem categoria entra "Sem categoria". Os códigos PAT saem em sequência; a coluna "Código" ou "Etiqueta antiga" vincula a plaqueta que o item já tem (separe mais de uma com "|").'),
    el('div', { class: 'pt-form' }, el('label', {}, 'Ministério / área', area), el('label', {}, 'Arquivo CSV', arquivo),
      el('label', { class: 'pt-largo' }, 'Ou cole aqui', texto)),
    previa, erro, el('div', { class: 'dialogo-acoes' }, botao('Cancelar', () => dlg.close()), enviar));
}

// ---------- Empréstimos ----------

function renderEmprestimosPatrimonio() {
  const hoje = ptDiaIso();
  const todos = ptDados.emprestimos || [];
  const abertos = todos.filter((e) => e.estado === 'aberto').sort((a, b) => a.previsaoDevolucao.localeCompare(b.previsaoDevolucao));
  $('pt-emp-abertos').replaceChildren(abertos.length ? ptTabela(['Equipamentos', 'Com quem', 'Devolução', 'Prazo', ''], abertos.map((e) => {
    const fora = (e.itens || []).filter((i) => !i.devolvidoEm);
    const dias = ptDias(hoje, e.previsaoDevolucao);
    const total = Math.max(1, ptDias(e.criadoEm.slice(0, 10), e.previsaoDevolucao));
    const passou = dias <= 0 ? 100 : Math.min(100, Math.max(4, (ptDias(e.criadoEm.slice(0, 10), hoje) / total) * 100));
    const gestao = ptGestao(e.ministerioId);
    return el('tr', {},
      el('td', {}, el('strong', {}, fora.map((i) => i.nome).join(', ')),
        el('small', { class: 'pt-codigo' }, fora.map((i) => i.codigo).join(', ') + (fora.length < (e.itens || []).length ? ` · ${(e.itens || []).length - fora.length} já voltou` : ''))),
      el('td', {}, e.destinoNome, el('small', {}, `${ptNomeEscopo(e.ministerioId)} → retirou: ${e.responsavelNome || '—'}`)),
      el('td', { class: e.atrasado ? 'pt-atrasado' : '' }, ptData(e.previsaoDevolucao),
        el('small', {}, dias < 0 ? `${-dias} ${dias === -1 ? 'dia' : 'dias'} de atraso` : dias === 0 ? 'vence hoje' : `faltam ${dias} ${dias === 1 ? 'dia' : 'dias'}`)),
      el('td', {}, el('div', { class: `pt-prazo${e.atrasado ? ' atrasado' : ''}`, role: 'img', 'aria-label': e.atrasado ? 'Prazo vencido' : `${Math.round(passou)}% do prazo` },
        el('i', { style: `width:${e.atrasado ? 100 : passou}%` }))),
      el('td', {}, gestao ? el('div', { class: 'pt-acoes fim' },
        ptBotao('Lembrar', () => lembrarPatrimonio(e)), ptBotao('Prorrogar', () => prorrogarPatrimonio(e)),
        ptBotao('Devolver', () => devolverPatrimonio(e), 'pequeno')) : el('span', { class: 'dica' }, 'Consulta')));
  })) : ptVazio('Nenhum empréstimo em aberto.'));

  const recebidos = ptDados.recebidos || [];
  $('pt-emp-recebidos-cartao').hidden = !recebidos.length;
  $('pt-emp-recebidos').replaceChildren(ptTabela(['Equipamento', 'De', 'Para', 'Retirou', 'Devolução'], recebidos.map((b) => el('tr', {},
    el('td', {}, b.nome, el('small', { class: 'pt-codigo' }, b.codigo)), el('td', {}, b.ministerioNome || b.ministerioId),
    el('td', {}, b.destinoNome || ptNomeEscopo(b.destinoId)), el('td', {}, b.responsavelNome || ''),
    el('td', { class: b.atrasado ? 'pt-atrasado' : '' }, ptData(b.previsaoDevolucao))))));

  const limite = new Date(); limite.setDate(limite.getDate() - 60);
  const devolvidos = todos.filter((e) => e.estado === 'devolvido').map((e) => ({ ...e,
    voltou: (e.itens || []).map((i) => i.devolvidoEm).filter(Boolean).sort().pop() || '' }))
    .filter((e) => e.voltou >= limite.toISOString().slice(0, 10)).sort((a, b) => b.voltou.localeCompare(a.voltou));
  $('pt-emp-devolvidos').replaceChildren(devolvidos.length ? ptTabela(['Equipamentos', 'Com quem esteve', 'Voltou em', 'Estado'], devolvidos.map((e) => {
    const avaria = (e.itens || []).some((i) => i.conservacaoDevolucao === 'reparo' || i.observacaoDevolucao);
    const atraso = e.voltou.slice(0, 10) > e.previsaoDevolucao;
    return el('tr', {}, el('td', {}, (e.itens || []).map((i) => i.nome).join(', ')), el('td', {}, e.destinoNome),
      el('td', {}, ptData(e.voltou), atraso ? el('small', {}, 'depois do prazo') : null),
      el('td', {}, avaria ? ptPilula('com observação', 'aviso') : ptPilula('em ordem', 'ok')));
  })) : ptVazio('Nenhuma devolução nos últimos 60 dias.'));
}

// ---------- Conferências ----------

function renderConferenciasPatrimonio() {
  const lista = [...(ptDados.conferencias || [])].sort((a, b) => (a.estado === 'aberta' ? 0 : 1) - (b.estado === 'aberta' ? 0 : 1) || b.criadoEm.localeCompare(a.criadoEm));
  $('pt-conf-lista').replaceChildren(lista.length ? ptTabela(['Área e local', 'Aberta', 'Progresso', 'Situação', ''], lista.map((c) => {
    const itens = c.itens || [];
    const conta = (r) => itens.filter((i) => i.resultado === r).length;
    const aberta = c.estado === 'aberta';
    return el('tr', {},
      el('td', {}, el('strong', {}, ptNomeEscopo(c.ministerioId)), el('small', {}, c.local || 'Todos os locais')),
      el('td', {}, ptData(c.criadoEm), el('small', {}, c.autorNome || '')),
      el('td', {}, ptBarraConferencia(itens), el('small', {}, `${itens.length - itens.filter((i) => !i.resultado).length} de ${itens.length} · ${conta('faltante')} faltante(s), ${conta('avariado')} avariado(s)`)),
      el('td', {}, aberta ? ptPilula('Aberta', 'primaria') : ptPilula(`Concluída ${ptData(c.concluidaEm).slice(0, 10)}`)),
      el('td', {}, el('div', { class: 'pt-acoes fim' },
        aberta && ptGestao(c.ministerioId) ? el('a', { class: 'botao secundario pequeno', href: ptCelular(c.id), target: '_blank', rel: 'noopener' }, 'No celular') : null,
        ptBotao('PDF', () => baixarArquivo(`/api/patrimonio/conferencias/${c.id}/relatorio.pdf`, 'conferencia.pdf')),
        ptBotao('Abrir', () => fichaConferenciaPatrimonio(c), 'pequeno'))));
  })) : ptVazio(ptGestores().length ? 'Nenhuma conferência ainda. Abra uma por área e local e confira pelo celular, lendo as etiquetas.'
    : 'Nenhuma conferência registrada.'));
}

function ptBarraConferencia(itens) {
  const n = Math.max(1, itens.length);
  const parte = (r, cor) => el('i', { class: cor, style: `width:${(itens.filter((i) => i.resultado === r).length / n) * 100}%` });
  return el('div', { class: 'pt-barra', role: 'img', 'aria-label': 'Progresso da conferência' }, parte('presente', 'ok'), parte('avariado', 'aviso'), parte('faltante', 'alerta'));
}

function abrirConferenciaPatrimonio() {
  ptFormulario('Abrir conferência', [ptCampoEscopo(),
    ['Local (opcional)', 'local', { lista: 'pt-locais', ajuda: 'Deixe vazio para conferir todos os equipamentos da área.' }],
  ], async (v) => {
    const c = await api('POST', '/api/patrimonio/conferencias', v);
    if (!c.itens.length) ptMensagem('A conferência foi aberta, mas não há equipamentos nesse local.');
  }, 'Abrir conferência');
}

function fichaConferenciaPatrimonio(inicial) {
  const sessao = ptSessao;
  let c = inicial;
  const { dlg, corpo } = ptJanela(`Conferência · ${ptNomeEscopo(c.ministerioId)}${c.local ? ' · ' + c.local : ''}`);
  const erro = el('p', { class: 'erro', role: 'alert' });
  const conteudo = el('div');
  corpo.append(conteudo, erro, el('div', { class: 'dialogo-acoes' }, botao('Fechar', () => dlg.close())));
  dlg.addEventListener('close', () => { if (ptSessaoValida(sessao)) carregarPatrimonio(); }, { once: true });
  async function registrar(bemId, resultado, alvo) {
    if (alvo.disabled) return;
    alvo.disabled = true;
    try {
      c = await api('POST', `/api/patrimonio/conferencias/${c.id}/itens`, { bemId, resultado });
      if (ptSessaoValida(sessao)) desenhar();
    } catch (e) { erro.textContent = e.message; alvo.disabled = false; }
  }
  function desenhar() {
    const itens = c.itens || [];
    const aberta = c.estado === 'aberta';
    const gerir = aberta && ptGestao(c.ministerioId);
    const faltam = itens.filter((i) => !i.resultado).length;
    conteudo.replaceChildren(
      ptBarraConferencia(itens),
      el('p', { class: 'dica' }, `${itens.length - faltam} de ${itens.length} conferidos${aberta ? '' : ` · concluída em ${ptData(c.concluidaEm)}`}`),
      el('div', { class: 'pt-acoes' },
        gerir ? el('a', { class: 'botao pequeno', href: ptCelular(c.id), target: '_blank', rel: 'noopener' }, 'Conferir no celular') : null,
        ptBotao('PDF', () => baixarArquivo(`/api/patrimonio/conferencias/${c.id}/relatorio.pdf`, 'conferencia.pdf')),
        gerir ? ptBotao('Concluir conferência', async () => {
          const ok = await ptConfirmar('Concluir a conferência?', `${faltam ? `${faltam} equipamento(s) sem conferir entram como faltantes. ` : ''}Os resultados ficam guardados e não podem mais ser alterados.`, 'Concluir');
          if (!ok) return;
          c = await api('POST', `/api/patrimonio/conferencias/${c.id}/concluir`, {});
          if (ptSessaoValida(sessao)) desenhar();
        }) : null),
      ptTabela(['Equipamento', 'Local', 'Resultado', ...(gerir ? ['Conferir'] : [])], itens.map((i) => {
        const [texto, cor] = PT_RESULTADOS[i.resultado] || ['Sem conferir', ''];
        return el('tr', {}, el('td', {}, i.nome, el('small', { class: 'pt-codigo' }, i.codigo)), el('td', {}, i.localAtual || ''),
          el('td', {}, ptPilula(texto, cor), i.autorNome ? el('small', {}, i.autorNome) : null),
          gerir ? el('td', {}, el('div', { class: 'pt-acoes' }, ...Object.entries(PT_RESULTADOS).map(([r, [nome]]) => {
            const b = botao(nome, () => registrar(i.bemId, r, b), i.resultado === r ? 'pequeno' : 'secundario pequeno');
            return b;
          }))) : null);
      })));
  }
  desenhar();
}

// ---------- Acessos ----------

async function renderAcessosPatrimonio() {
  const corpo = $('pt-ac-lista');
  if (!ptContexto.global) { corpo.replaceChildren(ptVazio('Só a gestão geral do patrimônio administra acessos.')); return; }
  const sessao = ptSessao;
  const carga = ptCarga;
  const [acessos, usuarios] = await Promise.all([api('GET', '/api/patrimonio/acessos'), api('GET', '/api/patrimonio/usuarios')]);
  if (!ptSessaoValida(sessao) || carga !== ptCarga || abaAtual !== 'patrimonioAcessos') return;
  const nomeUsuario = (id) => usuarios.find((u) => u.id === id)?.nome || 'Usuário indisponível';
  corpo.replaceChildren(acessos.length ? ptTabela(['Usuário', 'Ministério / área', 'Acesso', ''], acessos.map((a) => el('tr', {},
    el('td', {}, nomeUsuario(a.usuarioId)), el('td', {}, ptNomeEscopo(a.ministerioId)),
    el('td', {}, ptPilula(a.nivel === 'gestao' ? 'Gestão' : 'Consulta', a.nivel === 'gestao' ? 'primaria' : '')),
    el('td', {}, el('div', { class: 'pt-acoes fim' }, ptBotao('Revogar', async () => {
      if (!await ptConfirmar('Revogar acesso', `Remover o acesso de ${nomeUsuario(a.usuarioId)} a ${ptNomeEscopo(a.ministerioId)}? Vale na hora.`, 'Revogar', true)) return;
      await api('DELETE', `/api/patrimonio/acessos/${encodeURIComponent(a.usuarioId)}/${encodeURIComponent(a.ministerioId)}`);
      await carregarPatrimonio();
    }, 'perigo pequeno'))))))
    : ptVazio('Nenhum acesso local concedido. Administradores e a gestão geral já veem tudo.'));
  $('pt-ac-novo').onclick = ptAcao(() => ptFormulario('Conceder acesso ao patrimônio', [
    ['Usuário', 'usuarioId', { opcoes: usuarios.map((u) => [u.id, `${u.nome} (${u.login})`]), obrigatorio: true }],
    ['Ministério / área', 'ministerioId', { opcoes: ptContexto.escopos.map((e) => [e.id, e.nome]), obrigatorio: true }],
    ['Acesso', 'nivel', { opcoes: [['consulta', 'Consulta: vê equipamentos, empréstimos e conferências'], ['gestao', 'Gestão: cadastra, empresta e confere']] }],
  ], (v) => api('PUT', '/api/patrimonio/acessos', v)));
}

// ---------- Leitura de etiqueta (computador) ----------

function leitorPatrimonio(aoLer) {
  const sessao = ptSessao;
  const { dlg, corpo } = ptJanela('Localizar pela etiqueta');
  const entrada = el('input', { placeholder: 'PAT-0001, etiqueta antiga ou endereço do QR', 'aria-label': 'Código ou endereço da etiqueta', autocomplete: 'off' });
  const erro = el('p', { class: 'erro', role: 'alert' });
  async function resolver(valor) {
    try {
      let id;
      try { id = new URL(valor).searchParams.get('bem'); } catch { /* código impresso ou leitor físico */ }
      const chave = ptChaveCodigo(valor);
      const b = (ptDados.bens || []).find((x) => id ? x.id === id
        : x.codigo.toUpperCase() === valor.trim().toUpperCase() || ptCodigosDe(x).some((c) => ptChaveCodigo(c) === chave));
      if (!b) throw new Error('Equipamento não encontrado entre os que você pode ver.');
      if (!ptSessaoValida(sessao)) return;
      dlg.close(); await aoLer(b);
    } catch (e) { erro.textContent = e.message; }
  }
  const form = el('form', { class: 'pt-form' }, el('label', { class: 'pt-largo' }, 'Digite o código ou use o leitor de código', entrada),
    el('div', { class: 'dialogo-acoes pt-largo' }, botao('Fechar', () => dlg.close()), el('button', { type: 'submit', class: 'botao' }, 'Localizar')));
  form.addEventListener('submit', (e) => { e.preventDefault(); resolver(entrada.value); });
  corpo.append(el('p', { class: 'dica' }, 'Para conferir ou retirar vários equipamentos lendo o QR com a câmera, use a página do celular.'), form, erro);
  entrada.focus();
}

/** Cartão da Visão geral (painel.js chama quando a pessoa tem o patrimônio). */
function resumoPatrimonioInicio(dados) {
  const alvo = $('ck-patrimonio');
  if (!alvo) return;
  const avisos = ptAtencao(dados);
  const atrasados = (dados.emprestimos || []).filter((e) => e.atrasado).length;
  const badge = $('badge-patrimonio');
  if (badge) { badge.textContent = atrasados; badge.hidden = !atrasados; }
  alvo.replaceChildren(...(avisos.length ? avisos.slice(0, 4).map((a) => el('div', { class: 'linha-ck' },
    el('div', { class: 'conteudo' }, el('span', { class: 'rotulo' }, a.tipo), el('span', { class: 'texto' }, a.texto))))
    : [el('p', { class: 'vazio-ck' }, 'Nada pendente: empréstimos em dia e nenhuma conferência aberta.')]));
}

$('pt-novo').addEventListener('click', ptAcao(() => cadastroPatrimonio()));
$('pt-importar').addEventListener('click', ptAcao(importarPatrimonio));
$('pt-ler').addEventListener('click', ptAcao(() => leitorPatrimonio((b) => selecionarPatrimonio(b.id))));
$('pt-etiquetas').addEventListener('click', ptAcao(() => {
  const bens = ptBensFiltrados();
  if (!bens.length) throw new Error('Nenhum equipamento no filtro para imprimir.');
  return baixarArquivo('/api/patrimonio/etiquetas.pdf?ids=' + bens.slice(0, 500).map((b) => encodeURIComponent(b.id)).join(','), 'patrimonio-etiquetas.pdf');
}));
const ptQueryEscopo = () => {
  const qs = new URLSearchParams();
  if ($('pt-escopo').value) qs.set('ministerioId', $('pt-escopo').value);
  if ($('pt-busca').value.trim()) qs.set('busca', $('pt-busca').value.trim());
  qs.set('situacao', $('pt-situacao').value || 'naoBaixados');
  if (ptCategoria) qs.set('categoria', ptCategoria);
  return '?' + qs.toString();
};
$('pt-pdf').addEventListener('click', ptAcao(() => baixarArquivo('/api/patrimonio/relatorio.pdf' + ptQueryEscopo(), 'patrimonio.pdf')));
$('pt-csv').addEventListener('click', ptAcao(() => baixarArquivo('/api/patrimonio/relatorio.csv' + ptQueryEscopo(), 'patrimonio.csv')));
$('pt-emp-novo').addEventListener('click', ptAcao(() => emprestarPatrimonio()));
$('pt-conf-nova').addEventListener('click', ptAcao(abrirConferenciaPatrimonio));
$('pt-escopo').addEventListener('change', renderEquipamentosPatrimonio);
for (const id of ['pt-busca', 'pt-situacao']) $(id).addEventListener('input', renderEquipamentosPatrimonio);
document.addEventListener('sessao-encerrada', () => {
  ptSessao++;
  ptCarga++;
  document.querySelectorAll('dialog.pt-dialogo').forEach((d) => d.close());
  ptContexto = { global: false, escopos: [] };
  ptDados = { ...PT_VAZIO };
  ptPessoasCache = null;
  ptSelecionado = null;
  ptLinkAberto = false;
  for (const id of ['pt-lista', 'pt-ficha', 'pt-tiles', 'pt-atencao', 'pt-emp-abertos', 'pt-emp-recebidos', 'pt-emp-devolvidos', 'pt-conf-lista', 'pt-ac-lista']) $(id)?.replaceChildren();
  for (const [caminho, url] of _urlsAutenticadas) if (caminho.startsWith('/api/patrimonio/')) {
    URL.revokeObjectURL(url); _urlsAutenticadas.delete(caminho);
  }
});
document.addEventListener('dados-painel', (e) => {
  if (token && PT_ABAS.includes(abaAtual) && e.detail.tipo.startsWith('patrimonio') && !document.querySelector('dialog[open]')) carregarPatrimonio();
});
window.addEventListener('focus', () => {
  if (PT_ABAS.includes(abaAtual) && token && !document.querySelector('dialog[open]')) carregarPatrimonio();
});
