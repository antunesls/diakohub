'use strict';

// Extensão do painel existente. As capacidades locais vêm do servidor, não do perfil do Bazar.
const PT_SITUACOES = { disponivel: 'Disponível', emUso: 'Em uso', emprestado: 'Emprestado', manutencao: 'Em manutenção', baixado: 'Baixado' };
const PT_CONSERVACAO = [['bom', 'Bom'], ['regular', 'Regular'], ['reparo', 'Precisa de reparo']];
let ptContexto = { global: false, escopos: [] };
let ptDados = { bens: [], recebidos: [], emprestimos: [], conferencias: [] };
let ptAba = 'bens';
let ptCarga = 0;
let ptSessao = 0;
let ptLinkAberto = false;
const ptSessaoValida = (geracao) => !!token && geracao === ptSessao;
const ptNomeEscopo = (id) => ptContexto.escopos.find((e) => e.id === id)?.nome || (id === 'igreja' ? 'Igreja / Uso geral' : id);
const ptGestao = (id) => ptContexto.global || ptContexto.escopos.some((e) => e.id === id && e.nivel === 'gestao');
const ptGestores = () => ptContexto.escopos.filter((e) => ptGestao(e.id));
const ptReais = (v) => v == null ? 'Não informado' : (v / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
const ptData = (v) => v ? new Date(v.length === 10 ? `${v}T12:00:00` : v).toLocaleString('pt-BR', v.length === 10 ? { dateStyle: 'short' } : { dateStyle: 'short', timeStyle: 'short' }) : 'Não informado';
const PT_ACOES = { criacao: 'Cadastro', edicao: 'Cadastro atualizado', foto: 'Foto atualizada', movimentacao: 'Movimentação',
  emprestimo: 'Empréstimo', devolucao: 'Devolução', manutencaoInicio: 'Manutenção iniciada', manutencaoConclusao: 'Manutenção concluída', baixa: 'Baixa' };

function ptDetalhesHistorico(h) {
  const d = h.detalhes || {};
  const rotulos = { nome: 'Equipamento', categoria: 'Categoria', serie: 'Série', localAnterior: 'Local anterior', localAtual: 'Local atual',
    localHabitual: 'Local habitual', descricao: 'Serviço', conclusao: 'Conclusão', observacao: 'Observações',
    observacaoDevolucao: 'Observações da devolução', motivoBaixa: 'Motivo da baixa', motivo: 'Motivo',
    custoCentavos: 'Custo do serviço', valorCentavos: 'Valor de aquisição', conservacao: 'Conservação',
    conservacaoDevolucao: 'Conservação na devolução', previsaoDevolucao: 'Devolução prevista',
    responsavelNome: 'Responsável', destinoId: 'Destinatário', origem: 'Origem' };
  return Object.entries(d).filter(([k, v]) => rotulos[k] && v != null && v !== '').map(([k, v]) => {
    let texto = String(v);
    if (k.endsWith('Centavos')) texto = ptReais(v);
    else if (k === 'previsaoDevolucao') texto = ptData(v);
    else if (k.startsWith('conservacao')) texto = PT_CONSERVACAO.find(([id]) => id === v)?.[1] || texto;
    else if (k === 'destinoId') texto = d.destinoNome || (d.destinoTipo === 'ministerio' ? ptNomeEscopo(v) : texto);
    else if (k === 'origem') texto = v === 'doacao' ? 'Doação' : 'Compra';
    return `${rotulos[k]}: ${texto}`;
  }).join('\n');
}

function ptCentavos(valor) {
  let s = String(valor || '').trim();
  if (!s) return null;
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.');
  if (!/^\d+(\.\d{1,2})?$/.test(s)) throw new Error('Informe o valor em reais, como 250,00.');
  const n = Math.round(Number(s) * 100);
  if (!Number.isSafeInteger(n)) throw new Error('Valor acima do limite permitido.');
  return n;
}

async function carregarPatrimonio() {
  const carga = ++ptCarga;
  $('pt-conteudo').setAttribute('aria-busy', 'true');
  try {
    const contexto = await api('GET', '/api/patrimonio/contexto');
    if (carga !== ptCarga) return;
    const selecionado = $('pt-escopo').value;
    ptContexto = contexto;
    $('pt-escopo').replaceChildren(el('option', { value: '' }, 'Todos os autorizados'),
      ...contexto.escopos.map((e) => el('option', { value: e.id }, `${e.nome}${e.nivel === 'consulta' ? ' (consulta)' : ''}`)));
    $('pt-escopo').value = contexto.escopos.some((e) => e.id === selecionado) ? selecionado : '';
    const escopo = $('pt-escopo').value;
    const dados = await api('GET', `/api/patrimonio${escopo ? '?ministerioId=' + encodeURIComponent(escopo) : ''}`);
    if (carga !== ptCarga) return;
    ptDados = dados;
    $('pt-novo').hidden = !ptGestores().length;
    $('pt-erro').textContent = '';
    if (ptAba === 'acessos' && !contexto.global) ptAba = 'bens';
    renderPatrimonio();
    if (!ptLinkAberto) {
      ptLinkAberto = true;
      const id = new URLSearchParams(location.search).get('bem');
      if (id) {
        try { await fichaPatrimonio(id); }
        catch (e) { if (carga === ptCarga) mensagem($('pt-erro'), e.message, false); }
      }
    }
  } catch (e) {
    if (carga !== ptCarga) return;
    ptDados = { bens: [], recebidos: [], emprestimos: [], conferencias: [] };
    $('pt-conteudo').replaceChildren();
    $('pt-resumo').replaceChildren();
    $('pt-novo').hidden = true;
    mensagem($('pt-erro'), e.message, false);
  } finally { if (carga === ptCarga) $('pt-conteudo').setAttribute('aria-busy', 'false'); }
}
carregar.patrimonio = carregarPatrimonio;

const ptAcao = (f) => async () => {
  const sessao = ptSessao;
  try { await f(); } catch (e) { if (ptSessaoValida(sessao)) mensagem($('pt-erro'), e.message, false); }
};
const ptBotao = (texto, f, classe) => botao(texto, ptAcao(f), classe);
const ptVazio = (texto) => el('p', { class: 'pt-vazio' }, texto);
const ptSituacao = (s) => el('span', { class: `pt-pilula ${s}` }, PT_SITUACOES[s] || s);

function renderPatrimonio() {
  const bens = ptDados.bens || [];
  const atrasados = (ptDados.emprestimos || []).filter((e) => e.atrasado).length;
  $('pt-resumo').replaceChildren(
    el('span', {}, el('b', {}, bens.length), ' equipamentos'),
    el('span', {}, el('b', {}, bens.filter((b) => b.estado === 'disponivel').length), ' disponíveis'),
    el('span', {}, el('b', {}, bens.filter((b) => b.estado === 'emprestado').length), ' emprestados'),
    el('span', { class: atrasados ? 'pt-atrasado' : '' }, el('b', {}, atrasados), ' empréstimos atrasados'));
  const abas = [['bens', 'Equipamentos'], ['emprestimos', 'Empréstimos enviados'], ['recebidos', 'Recebidos em empréstimo'], ['conferencias', 'Conferências']];
  if (ptContexto.global) abas.push(['acessos', 'Acessos']);
  $('pt-abas').replaceChildren(...abas.map(([id, nome]) => el('button', {
    type: 'button', class: 'botao secundario pequeno', 'aria-pressed': String(ptAba === id),
    onclick: () => { ptAba = id; renderPatrimonio(); },
  }, nome)));
  const corpo = $('pt-conteudo');
  corpo.replaceChildren();
  if (ptAba === 'bens') renderBensPatrimonio(corpo);
  else if (ptAba === 'emprestimos') renderEmprestimosPatrimonio(corpo);
  else if (ptAba === 'recebidos') renderRecebidosPatrimonio(corpo);
  else if (ptAba === 'conferencias') renderConferenciasPatrimonio(corpo);
  else ptAcao(() => renderAcessosPatrimonio(corpo))();
}

function ptBensFiltrados() {
  const busca = $('pt-busca').value.toLocaleLowerCase('pt-BR').trim();
  const situacao = $('pt-situacao').value;
  return (ptDados.bens || []).filter((b) => (!situacao || b.estado === situacao) &&
    (!busca || `${b.codigo} ${b.nome} ${b.categoria} ${b.localAtual}`.toLocaleLowerCase('pt-BR').includes(busca)));
}

function ptTabela(cabecalhos, linhas) {
  return el('div', { class: 'pt-rolagem' }, el('table', { class: 'pt-tabela' },
    el('thead', {}, el('tr', {}, ...cabecalhos.map((h) => el('th', { scope: 'col' }, h)))),
    el('tbody', {}, ...linhas)));
}

function renderBensPatrimonio(corpo) {
  const bens = ptBensFiltrados();
  corpo.append(el('div', { class: 'pt-acoes' },
    ptBotao('Ler QR ou código', () => leitorPatrimonio((b) => fichaPatrimonio(b.id))),
    ptBotao('Etiquetas dos filtrados', () => baixarArquivo('/api/patrimonio/etiquetas.pdf?ids=' + bens.map((b) => encodeURIComponent(b.id)).join(','), 'patrimonio-etiquetas.pdf')),
    ptBotao('Relatório PDF', () => baixarArquivo('/api/patrimonio/relatorio.pdf' + ptQueryEscopo(), 'patrimonio.pdf')),
    ptBotao('Planilha CSV', () => baixarArquivo('/api/patrimonio/relatorio.csv' + ptQueryEscopo(), 'patrimonio.csv'))));
  if (!bens.length) { corpo.append(ptVazio('Nenhum equipamento neste filtro. A Gestão pode cadastrar os bens pelo botão acima.')); return; }
  corpo.append(ptTabela(['Código / equipamento', 'Ministério / área', 'Local atual', 'Situação', 'Ações'], bens.map((b) => el('tr', {},
    el('td', {}, el('strong', {}, b.nome), el('small', {}, `${b.codigo} · ${b.categoria || 'Sem categoria'}`)),
    el('td', {}, ptNomeEscopo(b.ministerioId)), el('td', {}, b.localAtual || 'Não informado'),
    el('td', {}, ptSituacao(b.estado)), el('td', {}, ptBotao('Abrir ficha', () => fichaPatrimonio(b.id)))))));
}
const ptQueryEscopo = () => $('pt-escopo').value ? '?ministerioId=' + encodeURIComponent($('pt-escopo').value) : '';

function ptJanela(titulo) {
  const id = `pt-dialogo-${Date.now()}`;
  const dlg = el('dialog', { class: 'pt-dialogo', 'aria-labelledby': id });
  const corpo = el('div', {}, el('h2', { id }, titulo));
  dlg.append(corpo); document.body.append(dlg);
  dlg.addEventListener('close', () => dlg.remove(), { once: true });
  dlg.showModal();
  return { dlg, corpo };
}

function ptFormulario(titulo, campos, salvar, textoSalvar = 'Salvar') {
  const sessao = ptSessao;
  const { dlg, corpo } = ptJanela(titulo);
  const form = el('form', { class: 'pt-form' });
  const inputs = {};
  for (const [nome, chave, o = {}] of campos) {
    let input;
    if (o.opcoes) {
      input = el('select', { multiple: o.multiple });
      for (const [valor, rotulo] of o.opcoes) input.append(el('option', { value: valor }, rotulo));
    } else if (o.tipo === 'textarea') input = el('textarea', { maxlength: o.maximo || 1000 });
    else input = el('input', { type: o.tipo || 'text', inputmode: o.inputmode, maxlength: o.maximo || 200 });
    input.name = chave;
    input.setAttribute('aria-label', nome);
    input.required = !!o.obrigatorio;
    if (o.multiple) for (const opt of input.options) opt.selected = (o.valor || []).includes(opt.value);
    else if (o.opcoes) input.value = o.opcoes.some(([v]) => v === o.valor) ? o.valor : (o.opcoes[0]?.[0] ?? '');
    else input.value = o.valor ?? '';
    inputs[chave] = input;
    form.append(el('label', { class: o.largo ? 'pt-largo' : '' }, nome, input,
      o.ajuda ? el('small', { class: 'dica' }, o.ajuda) : null));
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
      const valores = Object.fromEntries(Object.entries(inputs).map(([k, i]) => [k,
        i.multiple ? [...i.selectedOptions].map((x) => x.value) : i.value.trim()]));
      await salvar(valores);
      if (!ptSessaoValida(sessao)) return;
      dlg.close();
      await carregarPatrimonio();
    } catch (ex) { erro.textContent = ex.message; }
    finally { enviar.disabled = false; }
  });
  corpo.append(form);
  form.querySelector('input, select, textarea')?.focus();
  return { dlg, corpo, form, inputs };
}

async function ptPessoas() { return (await api('GET', '/api/patrimonio/pessoas')).map((m) => [m.id, m.nome]); }
const ptCampoEscopo = () => ['Ministério / área', 'ministerioId', { opcoes: ptGestores().map((e) => [e.id, e.nome]), obrigatorio: true, valor: $('pt-escopo').value }];

async function cadastroPatrimonio(bem) {
  const sessao = ptSessao;
  const pessoas = await ptPessoas();
  if (!ptSessaoValida(sessao)) return;
  const ocupado = bem && ['emprestado', 'manutencao'].includes(bem.estado);
  const campos = [
    ...(!bem ? [ptCampoEscopo()] : []),
    ['Equipamento', 'nome', { obrigatorio: true, valor: bem?.nome }],
    ['Categoria', 'categoria', { obrigatorio: true, valor: bem?.categoria }],
    ['Número de série', 'serie', { valor: bem?.serie }],
    ['Origem', 'origem', { opcoes: [['compra', 'Compra'], ['doacao', 'Doação']], valor: bem?.origem || 'compra' }],
    ['Data de aquisição', 'dataAquisicao', { tipo: 'date', valor: bem?.dataAquisicao }],
    ['Valor de aquisição (R$)', 'valor', { inputmode: 'decimal', valor: bem?.valorCentavos == null ? '' : (bem.valorCentavos / 100).toFixed(2).replace('.', ',') }],
    ['Local habitual', 'localHabitual', { obrigatorio: true, valor: bem?.localHabitual }],
    ...(!bem ? [['Local atual', 'localAtual', { valor: '' }]] : []),
    ...(!ocupado ? [
      ['Responsável', 'responsavelId', { opcoes: [['', 'Não informado'], ...pessoas], valor: bem?.responsavelId }],
      ['Conservação', 'conservacao', { opcoes: PT_CONSERVACAO, valor: bem?.conservacao || 'bom' }],
    ] : []),
    ['Observações', 'observacao', { tipo: 'textarea', largo: true, valor: bem?.observacao }],
  ];
  ptFormulario(bem ? `Editar ${bem.codigo}` : 'Cadastrar equipamento', campos, async (v) => {
    v.valorCentavos = ptCentavos(v.valor); delete v.valor;
    if (!v.dataAquisicao) v.dataAquisicao = null;
    if (!ocupado && !v.responsavelId) v.responsavelId = null;
    if (!bem && !v.localAtual) v.localAtual = v.localHabitual;
    await api(bem ? 'PUT' : 'POST', '/api/patrimonio/bens' + (bem ? '/' + bem.id : ''), v);
  });
}

async function fichaPatrimonio(id) {
  const sessao = ptSessao;
  const b = await api('GET', '/api/patrimonio/bens/' + encodeURIComponent(id));
  if (!ptSessaoValida(sessao)) return;
  const pessoas = await ptPessoas();
  if (!ptSessaoValida(sessao)) return;
  const { dlg, corpo } = ptJanela(`${b.codigo} — ${b.nome}`);
  const gestao = ptGestao(b.ministerioId);
  const foto = el('div'); corpo.append(foto);
  if (b.foto) {
    const caminho = `/api/patrimonio/bens/${b.id}/foto?v=${encodeURIComponent(b.foto)}`;
    const url = await urlAutenticada(caminho);
    if (!ptSessaoValida(sessao)) {
      if (url) { URL.revokeObjectURL(url); if (_urlsAutenticadas.get(caminho) === url) _urlsAutenticadas.delete(caminho); }
      return;
    }
    if (url && dlg.isConnected) foto.append(el('img', { src: url, alt: b.nome, class: 'pt-foto' }));
  }
  const valores = [
    ['Ministério / área', ptNomeEscopo(b.ministerioId)], ['Situação', PT_SITUACOES[b.estado]],
    ['Categoria', b.categoria], ['Número de série', b.serie || 'Não informado'],
    ['Local habitual', b.localHabitual], ['Local atual', b.localAtual],
    ['Responsável atual', pessoas.find(([id]) => id === b.responsavelId)?.[1] || 'Não informado'],
    ['Conservação', PT_CONSERVACAO.find(([v]) => v === b.conservacao)?.[1]],
    ['Origem', b.origem === 'doacao' ? 'Doação' : 'Compra'],
    ['Aquisição', ptData(b.dataAquisicao)], ['Valor de aquisição', ptReais(b.valorCentavos)],
    ['Observações', b.observacao || 'Nenhuma'],
  ];
  corpo.append(el('dl', { class: 'pt-ficha' }, ...valores.map(([k, v]) => el('div', {}, el('dt', {}, k), el('dd', {}, v || 'Não informado')))));
  const executar = (f) => async () => { dlg.close(); await f(); };
  const acoes = el('div', { class: 'pt-acoes' },
    ptBotao('Imprimir etiqueta', () => baixarArquivo(`/api/patrimonio/etiquetas.pdf?ids=${b.id}`, 'etiqueta.pdf')));
  if (gestao && b.estado !== 'baixado') {
    acoes.append(ptBotao('Editar cadastro', executar(() => cadastroPatrimonio(b))));
    if (['disponivel', 'emUso'].includes(b.estado)) acoes.append(
      ptBotao('Movimentar', executar(() => movimentarPatrimonio(b))),
      ptBotao('Emprestar', executar(() => emprestarPatrimonio(b))),
      ptBotao('Iniciar manutenção', executar(() => manutencaoPatrimonio(b, false))),
      ptBotao('Dar baixa', executar(() => baixarPatrimonio(b)), 'perigo pequeno'));
    if (b.estado === 'manutencao') acoes.append(ptBotao('Concluir manutenção', executar(() => manutencaoPatrimonio(b, true))));
    const arquivo = el('input', { type: 'file', accept: 'image/jpeg,image/png', 'aria-label': 'Foto do equipamento' });
    const erroFoto = el('p', { role: 'alert', class: 'erro' });
    arquivo.addEventListener('change', async () => {
      if (!arquivo.files[0]) return;
      arquivo.disabled = true;
      try {
        await api('POST', `/api/patrimonio/bens/${b.id}/foto`, arquivo.files[0], { bruto: true, tipo: arquivo.files[0].type });
        if (!ptSessaoValida(sessao)) return;
        dlg.close(); await carregarPatrimonio();
        if (ptSessaoValida(sessao)) await fichaPatrimonio(b.id);
      } catch (e) { erroFoto.textContent = e.message; }
      finally { arquivo.disabled = false; }
    });
    corpo.append(el('label', {}, 'Adicionar ou substituir foto', arquivo), erroFoto);
    if (b.foto) acoes.append(ptBotao('Remover foto', async () => {
      await api('DELETE', `/api/patrimonio/bens/${b.id}/foto`);
      if (!ptSessaoValida(sessao)) return;
      dlg.close(); await carregarPatrimonio();
      if (ptSessaoValida(sessao)) await fichaPatrimonio(b.id);
    }));
  }
  corpo.append(acoes, el('h3', {}, 'Histórico'), el('ol', { class: 'pt-historico' },
    ...(b.historico || []).slice().reverse().map((h) => el('li', {},
      el('strong', {}, PT_ACOES[h.acao] || h.acao || 'Registro'), ' — ', ptData(h.data),
      el('p', { class: 'dica' }, h.autorNome || h.usuarioNome || h.por || ''),
      el('p', { class: 'pt-detalhes-historico' }, ptDetalhesHistorico(h))))),
    el('div', { class: 'dialogo-acoes' }, botao('Fechar', () => dlg.close())));
}

async function movimentarPatrimonio(b) {
  const sessao = ptSessao;
  const pessoas = await ptPessoas();
  if (!ptSessaoValida(sessao)) return;
  ptFormulario(`Movimentar ${b.codigo}`, [
    ['Local atual', 'localAtual', { obrigatorio: true, valor: b.localAtual }],
    ['Responsável', 'responsavelId', { opcoes: [['', 'Não informado'], ...pessoas], valor: b.responsavelId }],
    ['Observações', 'observacao', { tipo: 'textarea', largo: true }],
  ], (v) => api('POST', `/api/patrimonio/bens/${b.id}/movimentar`, { ...v, responsavelId: v.responsavelId || null }));
}

function manutencaoPatrimonio(b, concluir) {
  ptFormulario(`${concluir ? 'Concluir' : 'Iniciar'} manutenção — ${b.codigo}`, [
    ['Serviço / descrição', 'descricao', { tipo: 'textarea', obrigatorio: true, largo: true }],
    ['Custo do serviço (R$)', 'custo', { inputmode: 'decimal',
      valor: concluir && b.manutencao?.custoCentavos != null ? (b.manutencao.custoCentavos / 100).toFixed(2).replace('.', ',') : '',
      ajuda: 'Informe o custo total deste serviço, não um acréscimo. Ao concluir, deixe vazio para manter o valor registrado.' }],
    ...(concluir ? [['Conservação após o serviço', 'conservacao', { opcoes: PT_CONSERVACAO, valor: 'bom' }]] : []),
  ], (v) => api('POST', `/api/patrimonio/bens/${b.id}/manutencao${concluir ? '/concluir' : ''}`,
    { descricao: v.descricao, ...(v.custo.trim() ? { custoCentavos: ptCentavos(v.custo) } : {}),
      ...(concluir ? { conservacao: v.conservacao } : {}) }));
}

function baixarPatrimonio(b) {
  ptFormulario(`Dar baixa — ${b.codigo}`, [
    ['Motivo da baixa', 'motivo', { tipo: 'textarea', obrigatorio: true, largo: true, ajuda: 'A baixa é definitiva. O equipamento e seu histórico não serão apagados.' }],
  ], async (v) => {
    if (!confirm(`Confirmar a baixa de ${b.codigo} — ${b.nome}?`)) throw new Error('Baixa não confirmada.');
    await api('POST', `/api/patrimonio/bens/${b.id}/baixa`, v);
  }, 'Confirmar baixa');
}

async function emprestarPatrimonio(bem) {
  const sessao = ptSessao;
  const escopos = ptGestores();
  if (!escopos.length) throw new Error('Somente a Gestão pode registrar empréstimos.');
  const todos = await api('GET', '/api/patrimonio');
  const pessoas = await ptPessoas();
  const ministerios = (await api('GET', '/api/patrimonio/ministerios')).map((m) => [m.id, m.nome]);
  if (!ptSessaoValida(sessao)) return;
  const campos = [
    ['Ministério de origem', 'ministerioId', { opcoes: escopos.map((e) => [e.id, e.nome]), valor: bem?.ministerioId || $('pt-escopo').value, obrigatorio: true }],
    ['Equipamentos', 'bemIds', { opcoes: [], multiple: true, obrigatorio: true, largo: true, ajuda: 'Selecione um ou mais bens disponíveis da mesma origem.' }],
    ['Emprestar para', 'destinoTipo', { opcoes: [['membro', 'Membro'], ['ministerio', 'Ministério']] }],
    ['Destinatário', 'destinoId', { opcoes: pessoas, obrigatorio: true }],
    ['Pessoa responsável pela retirada', 'responsavelId', { opcoes: pessoas, obrigatorio: true }],
    ['Devolução prevista', 'previsaoDevolucao', { tipo: 'date', obrigatorio: true }],
    ['Observações', 'observacao', { tipo: 'textarea', largo: true }],
  ];
  const f = ptFormulario('Registrar empréstimo', campos, async (v) => {
    delete v.ministerioId;
    await api('POST', '/api/patrimonio/emprestimos', v);
  }, 'Registrar retirada');
  const equipamentos = () => {
    const disponiveis = todos.bens.filter((b) => b.ministerioId === f.inputs.ministerioId.value && ['disponivel', 'emUso'].includes(b.estado));
    f.inputs.bemIds.replaceChildren(...disponiveis.map((b) => el('option', { value: b.id, selected: b.id === bem?.id }, `${b.codigo} — ${b.nome}`)));
  };
  equipamentos();
  f.inputs.ministerioId.addEventListener('change', equipamentos);
  f.inputs.destinoTipo.addEventListener('change', () => {
    const opcoes = f.inputs.destinoTipo.value === 'membro' ? pessoas : ministerios;
    f.inputs.destinoId.replaceChildren(...opcoes.map(([id, nome]) => el('option', { value: id }, nome)));
  });
}

function renderEmprestimosPatrimonio(corpo) {
  if (ptGestores().length) corpo.append(ptBotao('Registrar empréstimo', () => emprestarPatrimonio(), ''));
  const lista = ptDados.emprestimos || [];
  if (!lista.length) { corpo.append(ptVazio('Nenhum empréstimo enviado pelos ministérios deste filtro.')); return; }
  for (const e of lista) {
    const ids = e.bemIds || (e.itens || []).map((i) => i.bemId);
    const pendentes = (e.itens || []).filter((i) => !i.devolvidoEm).map((i) => i.bemId);
    const nomes = ids.map((id) => ptDados.bens.find((b) => b.id === id)?.nome || id).join(', ');
    const cartao = el('article', { class: 'pt-cartao' }, el('h2', {}, nomes),
      el('p', {}, 'Origem: ', ptNomeEscopo(e.ministerioId)),
      el('p', {}, 'Destino: ', e.destinoNome || e.destinoId),
      el('p', { class: e.atrasado ? 'pt-atrasado' : '' }, `Devolução: ${ptData(e.previsaoDevolucao)}${e.atrasado ? ' — Em atraso' : ''}`),
      el('p', { class: 'dica' }, `${pendentes.length} equipamento(s) ainda não devolvido(s)`));
    if (pendentes.length && ptGestao(e.ministerioId)) cartao.append(ptBotao('Registrar devolução', () => devolverPatrimonio(e, pendentes)));
    corpo.append(cartao);
  }
}

function devolverPatrimonio(e, pendentes) {
  ptFormulario('Registrar devolução', [
    ['Equipamentos que retornaram', 'bemIds', { opcoes: pendentes.map((id) => [id, ptDados.bens.find((b) => b.id === id)?.nome || id]), multiple: true, valor: pendentes, obrigatorio: true, largo: true }],
    ['Conservação na devolução', 'conservacao', { opcoes: PT_CONSERVACAO }],
    ['Observações / avarias', 'observacao', { tipo: 'textarea', largo: true }],
  ], (v) => api('POST', `/api/patrimonio/emprestimos/${e.id}/devolver`, v), 'Confirmar devolução');
}

function renderRecebidosPatrimonio(corpo) {
  corpo.append(el('p', { class: 'dica' }, 'Somente os equipamentos recebidos pelos seus ministérios. A Gestão da origem registra a devolução.'));
  const lista = ptDados.recebidos || [];
  if (!lista.length) { corpo.append(ptVazio('Nenhum equipamento recebido em empréstimo neste momento.')); return; }
  corpo.append(ptTabela(['Equipamento', 'Origem', 'Destino', 'Responsável', 'Devolução'], lista.map((b) => el('tr', {},
    el('td', {}, b.nome, el('small', {}, b.codigo)), el('td', {}, b.ministerioNome || b.origemNome || b.ministerioId),
    el('td', {}, b.destinoNome || ptNomeEscopo(b.destinoId)), el('td', {}, b.responsavelNome || b.responsavelId || ''),
    el('td', { class: b.atrasado ? 'pt-atrasado' : '' }, ptData(b.previsaoDevolucao))))));
}

function renderConferenciasPatrimonio(corpo) {
  if (ptGestores().length) corpo.append(ptBotao('Abrir conferência', () => {
    ptFormulario('Abrir conferência patrimonial', [ptCampoEscopo(),
    ['Local atual (opcional)', 'local', { ajuda: 'Deixe vazio para conferir todos os bens do ministério / área.' }],
    ], (v) => api('POST', '/api/patrimonio/conferencias', v), 'Abrir conferência');
  }, ''));
  const lista = ptDados.conferencias || [];
  if (!lista.length) { corpo.append(ptVazio('Nenhuma conferência registrada. A Gestão pode abrir uma conferência por ministério e local.')); return; }
  for (const c of lista) corpo.append(el('article', { class: 'pt-cartao' }, el('h2', {}, ptNomeEscopo(c.ministerioId)),
    el('p', {}, c.local || 'Todos os locais'), el('p', { class: 'dica' }, `${ptData(c.criadoEm || c.abertaEm)} · ${c.estado || c.situacao || ''}`),
    ptBotao('Abrir conferência', () => fichaConferenciaPatrimonio(c))));
}

function fichaConferenciaPatrimonio(c) {
  const sessao = ptSessao;
  const { dlg, corpo } = ptJanela('Conferência — ' + ptNomeEscopo(c.ministerioId));
  const aberta = !c.concluidaEm && c.estado !== 'concluida' && c.situacao !== 'concluida';
  const itens = c.itens || [];
  const gerir = aberta && ptGestao(c.ministerioId);
  const erro = el('p', { class: 'erro', role: 'alert' }); corpo.append(erro);
  async function registrar(bemId, resultado, botaoAlvo) {
    if (botaoAlvo?.disabled) return;
    if (botaoAlvo) botaoAlvo.disabled = true;
    try {
      await api('POST', `/api/patrimonio/conferencias/${c.id}/itens`, { bemId, resultado });
      if (!ptSessaoValida(sessao)) return;
      dlg.close(); await carregarPatrimonio();
      const atual = ptDados.conferencias.find((x) => x.id === c.id);
      if (atual && ptSessaoValida(sessao)) fichaConferenciaPatrimonio(atual);
    } catch (e) { erro.textContent = e.message; }
    finally { if (botaoAlvo) botaoAlvo.disabled = false; }
  }
  if (gerir) corpo.append(ptBotao('Conferir por QR ou código', () => leitorPatrimonio(async (b) => {
    if (!itens.some((i) => (i.bemId || i.id) === b.id)) throw new Error('Este bem não faz parte desta conferência.');
    await registrar(b.id, 'presente');
  })));
  corpo.append(ptTabela(['Equipamento', 'Resultado', 'Conferir'], itens.map((i) => {
    const id = i.bemId || i.id;
    const b = ptDados.bens.find((x) => x.id === id);
    const acoes = el('div', { class: 'pt-acoes' });
    if (gerir) for (const [valor, nome] of [['presente', 'Presente'], ['faltante', 'Faltante'], ['avariado', 'Avariado']]) {
      const btn = botao(nome, () => registrar(id, valor, btn)); acoes.append(btn);
    }
    return el('tr', {}, el('td', {}, i.nome || b?.nome || id, el('small', {}, i.codigo || b?.codigo || '')),
      el('td', {}, i.resultado || 'Não conferido'), el('td', {}, acoes));
  })));
  if (gerir) corpo.append(ptBotao('Concluir conferência', async () => {
    const naoConferidos = itens.filter((i) => !i.resultado).length;
    const aviso = naoConferidos ? ` ${naoConferidos} equipamento(s) não conferido(s) serão marcados como faltantes.` : '';
    if (!confirm(`Concluir a conferência?${aviso} Os resultados ficarão preservados e não poderão ser alterados.`)) return;
    await api('POST', `/api/patrimonio/conferencias/${c.id}/concluir`, {}); dlg.close(); await carregarPatrimonio();
  }, ''));
  corpo.append(botao('Fechar', () => dlg.close()));
}

async function renderAcessosPatrimonio(corpo) {
  if (!ptContexto.global) return;
  const sessao = ptSessao;
  const carga = ptCarga;
  const [acessos, usuarios] = await Promise.all([api('GET', '/api/patrimonio/acessos'), api('GET', '/api/patrimonio/usuarios')]);
  if (!ptSessaoValida(sessao) || carga !== ptCarga || ptAba !== 'acessos' || corpo !== $('pt-conteudo')) return;
  const nomeUsuario = (id) => usuarios.find((u) => u.id === id)?.nome || 'Usuário indisponível';
  corpo.replaceChildren(el('p', { class: 'dica' }, 'A autorização vale imediatamente, sem trocar o perfil da pessoa. O acesso global é atribuído em Usuários e acessos.'),
    ptBotao('Conceder acesso', () => ptFormulario('Conceder acesso ao patrimônio', [
      ['Usuário', 'usuarioId', { opcoes: usuarios.map((u) => [u.id, `${u.nome} (${u.login})`]), obrigatorio: true }],
      ['Ministério / área', 'ministerioId', { opcoes: ptContexto.escopos.map((e) => [e.id, e.nome]), obrigatorio: true }],
      ['Acesso', 'nivel', { opcoes: [['consulta', 'Consulta'], ['gestao', 'Gestão']] }],
    ], (v) => api('PUT', '/api/patrimonio/acessos', v)), ''),
    ...(acessos.length ? [ptTabela(['Usuário', 'Ministério / área', 'Acesso', 'Ações'], acessos.map((a) => el('tr', {},
      el('td', {}, nomeUsuario(a.usuarioId)), el('td', {}, ptNomeEscopo(a.ministerioId)), el('td', {}, a.nivel === 'gestao' ? 'Gestão' : 'Consulta'),
      el('td', {}, ptBotao('Revogar acesso', async () => {
        if (!confirm(`Remover o acesso de ${nomeUsuario(a.usuarioId)} a ${ptNomeEscopo(a.ministerioId)}?`)) return;
        await api('DELETE', `/api/patrimonio/acessos/${encodeURIComponent(a.usuarioId)}/${encodeURIComponent(a.ministerioId)}`);
        await carregarPatrimonio();
      }, 'perigo pequeno')))))] : [ptVazio('Nenhum acesso local concedido. Administradores e gestores gerais já possuem acesso global.')])
  );
}

function leitorPatrimonio(aoLer) {
  const sessao = ptSessao;
  const { dlg, corpo } = ptJanela('Ler etiqueta do patrimônio');
  const entrada = el('input', { placeholder: 'PAT-0001 ou endereço do QR', 'aria-label': 'Código ou endereço da etiqueta' });
  const erro = el('p', { class: 'erro', role: 'alert' });
  const video = el('video', { class: 'pt-leitor', playsinline: true, muted: true, hidden: true });
  let stream; let lendo = false;
  dlg.addEventListener('close', () => { stream?.getTracks().forEach((t) => t.stop()); });
  async function resolver(valor) {
    if (lendo) return;
    lendo = true;
    try {
      let id;
      try { id = new URL(valor).searchParams.get('bem'); } catch { /* Código impresso ou leitor físico. */ }
      const todos = await api('GET', '/api/patrimonio');
      if (!ptSessaoValida(sessao) || !dlg.open) return;
      const b = todos.bens.find((x) => id ? x.id === id : x.codigo.toUpperCase() === valor.trim().toUpperCase());
      if (!b) throw new Error('Equipamento não encontrado entre os bens que você pode acessar.');
      await aoLer(b); dlg.close();
    } catch (e) { erro.textContent = e.message; }
    finally { lendo = false; }
  }
  const form = el('form', {}, el('label', {}, 'Código ou endereço da etiqueta', entrada),
    el('button', { type: 'submit', class: 'botao' }, 'Localizar'));
  form.addEventListener('submit', (e) => { e.preventDefault(); resolver(entrada.value); });
  corpo.append(form, erro, video);
  if ('BarcodeDetector' in window && navigator.mediaDevices?.getUserMedia) {
    corpo.append(ptBotao('Usar câmera', async () => {
      try {
        stream?.getTracks().forEach((t) => t.stop());
        stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } });
        if (!dlg.open) { stream.getTracks().forEach((t) => t.stop()); return; }
        video.srcObject = stream; video.hidden = false; await video.play();
        const detector = new BarcodeDetector({ formats: ['qr_code'] });
        async function detectar() {
          if (!dlg.open) return;
          try { const codigos = await detector.detect(video); if (codigos[0] && !lendo) await resolver(codigos[0].rawValue); }
          catch { /* A câmera pode ainda estar preparando o primeiro quadro. */ }
          if (dlg.open) requestAnimationFrame(detectar);
        }
        detectar();
      } catch { erro.textContent = 'Não foi possível abrir a câmera. Digite o código impresso na etiqueta.'; }
    }));
  } else corpo.append(el('p', { class: 'dica' }, 'Neste navegador, digite o código ou use um leitor físico. Você também pode abrir o QR pela câmera do celular.'));
  corpo.append(botao('Fechar', () => dlg.close())); entrada.focus();
}

$('pt-novo').addEventListener('click', ptAcao(() => cadastroPatrimonio()));
document.addEventListener('sessao-encerrada', () => {
  ptSessao++;
  ptCarga++;
  document.querySelectorAll('dialog.pt-dialogo').forEach((d) => d.close());
  ptContexto = { global: false, escopos: [] };
  ptDados = { bens: [], recebidos: [], emprestimos: [], conferencias: [] };
  ptLinkAberto = false;
  $('pt-conteudo').replaceChildren(); $('pt-resumo').replaceChildren(); $('pt-abas').replaceChildren();
  for (const [caminho, url] of _urlsAutenticadas) if (caminho.startsWith('/api/patrimonio/')) {
    URL.revokeObjectURL(url); _urlsAutenticadas.delete(caminho);
  }
});
$('pt-escopo').addEventListener('change', carregarPatrimonio);
for (const id of ['pt-busca', 'pt-situacao']) $(id).addEventListener('input', () => { if (ptAba === 'bens') renderPatrimonio(); });
document.addEventListener('dados-painel', (e) => {
  if (token && abaAtual === 'patrimonio' && e.detail.tipo.startsWith('patrimonio') && !document.querySelector('dialog[open]')) carregarPatrimonio();
});
window.addEventListener('focus', () => {
  if (abaAtual === 'patrimonio' && token && !document.querySelector('dialog[open]')) carregarPatrimonio();
});
