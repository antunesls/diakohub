'use strict';

// Bazar da igreja: estoque, doações, edições e etiquetas. Uma única leitura de
// /api/bazar alimenta as quatro abas. Dinheiro sempre em centavos inteiros.

let dadosBazar = { edicoes: [], itens: [], doacoes: [], motivosBaixa: {} };
const filtroBazar = { categoria: '', inventario: false };
const CATEGORIAS_BAZAR = ['Roupas', 'Calçados', 'Louças e utensílios', 'Livros', 'Brinquedos', 'Comidas', 'Artesanato', 'Eletrônicos', 'Decoração', 'Outros'];
const SITUACOES_BAZAR = {
  disponivel: ['disponível', 'ok'], esgotado: ['esgotado', 'alerta'], vendido: ['vendido', ''], baixado: ['baixado', ''],
};
const ESTADOS_EDICAO = { planejada: ['Planejada', ''], aberta: ['Aberta', 'ok'], encerrada: ['Encerrada', ''] };

/** 2500 → "R$ 25,00". */
const reaisBazar = (c) => (c < 0 ? '−' : '') + 'R$ ' + (Math.abs(c) / 100).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

/** "15", "15,5", "1.234,50", "R$ 15.50" → centavos; null se não for um valor. */
function centavosBazar(texto) {
  let s = String(texto ?? '').replace(/R\$|\s/g, '');
  if (!s) return null;
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.');
  if (!/^\d+(\.\d{1,2})?$/.test(s)) return null;
  return Math.round(Number(s) * 100);
}

const dataBazar = (iso) => iso ? new Date(`${iso}T12:00:00`).toLocaleDateString('pt-BR') : '';
const periodoBazar = (e) => e.inicio === e.fim ? dataBazar(e.inicio) : `${dataBazar(e.inicio)} a ${dataBazar(e.fim)}`;
const doacaoBazar = (id) => dadosBazar.doacoes.find((d) => d.id === id);
const podeGerirBazar = () => pode('bazarGerenciar');

async function carregarBazar() {
  try {
    dadosBazar = await api('GET', '/api/bazar');
    renderEstoqueBazar(); renderDoacoesBazar(); renderEdicoesBazar(); renderEtiquetasBazar();
  } catch (e) {
    for (const id of ['bz-resultado', 'bz-doacoes-resultado', 'bz-edicoes-resultado', 'bz-etq-resultado']) mensagem($(id), e.message, false);
  }
}
carregar.bazar = carregarBazar;
carregar.bazarDoacoes = carregarBazar;
carregar.bazarEdicoes = carregarBazar;
carregar.bazarEtiquetas = carregarBazar;

function categoriasBazar() {
  const usadas = dadosBazar.itens.map((i) => i.categoria);
  return [...new Set([...CATEGORIAS_BAZAR, ...usadas])].sort((a, b) => a.localeCompare(b, 'pt-BR'));
}

function janelaBazar(titulo) {
  const dlg = el('dialog', { class: 'dialogo-largo casa-dialogo' });
  const corpo = el('div', { class: 'dialogo-coluna' }, el('h2', {}, titulo));
  dlg.append(corpo); document.body.append(dlg);
  dlg.addEventListener('close', () => dlg.remove(), { once: true });
  dlg.showModal();
  return { dlg, corpo };
}

/** Formulário em diálogo: [campos] = [rótulo, chave, {tipo, opcoes, obrigatorio, largo, valor, ajuda}]. */
function formularioBazar(titulo, campos, enviar, textoBotao = 'Salvar') {
  const { dlg, corpo } = janelaBazar(titulo);
  const form = el('form', { class: 'casa-form' });
  const inputs = {};
  for (const [rotulo, chave, o = {}] of campos) {
    let input;
    if (o.opcoes) {
      input = el('select', { name: chave });
      for (const [v, t] of o.opcoes) input.append(el('option', { value: v }, t));
    } else if (o.tipo === 'textarea') input = el('textarea', { name: chave, maxlength: o.maximo || 1000 });
    else input = el('input', { name: chave, type: o.tipo || 'text', inputmode: o.inputmode, list: o.lista, maxlength: o.maximo });
    input.value = o.valor ?? '';
    input.required = !!o.obrigatorio;
    inputs[chave] = input;
    form.append(el('label', { class: o.largo ? 'largo' : '' }, rotulo, input, o.ajuda ? el('small', { class: 'dica' }, o.ajuda) : null));
  }
  const erro = el('p', { class: 'largo erro', role: 'alert' });
  form.append(erro, el('div', { class: 'dialogo-acoes largo' },
    botao('Cancelar', () => dlg.close(), 'secundario'), el('button', { class: 'botao', type: 'submit' }, textoBotao)));
  corpo.append(form);
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    const valores = Object.fromEntries(Object.entries(inputs).map(([k, v]) => [k, v.value.trim()]));
    try { await enviar(valores); dlg.close(); await carregarBazar(); } catch (ex) { erro.textContent = ex.message; }
  });
  return { dlg, corpo, form, inputs };
}

// ---------- Estoque ----------

function preencherCadastroBazar() {
  $('bz-categorias').replaceChildren(...categoriasBazar().map((c) => el('option', { value: c })));
  const doacao = $('bz-novo-doacao');
  const atual = doacao.value;
  doacao.replaceChildren(el('option', { value: '' }, 'Sem doação'),
    ...dadosBazar.doacoes.slice(0, 40).map((d) => el('option', { value: d.id }, `${dataBazar(d.data)} · ${d.doador}`)));
  doacao.value = dadosBazar.doacoes.some((d) => d.id === atual) ? atual : '';
}

function pillSituacao(i) {
  if (i.situacao === 'disponivel' && i.tipo === 'quantidade' && i.quantidade <= 3) return el('span', { class: 'bz-pill aviso' }, 'acabando');
  const [texto, classe] = SITUACOES_BAZAR[i.situacao] || [i.situacao, ''];
  return el('span', { class: `bz-pill ${classe}` }, texto);
}

function itensFiltradosBazar() {
  const texto = $('bz-busca').value.trim().toLocaleLowerCase('pt-BR');
  const situacao = $('bz-situacao').value;
  const semEtiqueta = $('bz-sem-etiqueta').checked;
  return dadosBazar.itens.filter((i) =>
    (!filtroBazar.categoria || i.categoria === filtroBazar.categoria) &&
    (situacao === 'todos' || (situacao === 'disponiveis' ? i.quantidade > 0 : i.situacao === situacao)) &&
    (!semEtiqueta || (!i.etiquetaImpressa && i.quantidade > 0)) &&
    (!texto || `${i.codigo} ${i.nome} ${i.categoria}`.toLocaleLowerCase('pt-BR').includes(texto)));
}

function renderEstoqueBazar() {
  preencherCadastroBazar();
  const disponiveis = dadosBazar.itens.filter((i) => i.quantidade > 0);
  const pecas = disponiveis.reduce((s, i) => s + i.quantidade, 0);
  const valor = disponiveis.reduce((s, i) => s + i.quantidade * i.precoCentavos, 0);
  const semEtiqueta = disponiveis.filter((i) => !i.etiquetaImpressa).length;
  const aberta = dadosBazar.edicoes.find((e) => e.estado === 'aberta');
  $('bz-resumo').replaceChildren(
    el('span', {}, el('b', {}, String(pecas)), ` ${pecas === 1 ? 'peça disponível' : 'peças disponíveis'}`),
    el('span', {}, 'Valor em estoque ', el('b', {}, reaisBazar(valor))),
    el('span', {}, el('b', {}, String(semEtiqueta)), ' sem etiqueta'),
    el('span', {}, aberta ? `Edição aberta: ${aberta.nome}` : 'Nenhuma edição aberta'));

  const cats = [...new Set(dadosBazar.itens.map((i) => i.categoria))].sort((a, b) => a.localeCompare(b, 'pt-BR'));
  if (filtroBazar.categoria && !cats.includes(filtroBazar.categoria)) filtroBazar.categoria = '';
  $('bz-chips').replaceChildren(...['', ...cats].map((c) => el('button', {
    class: 'bz-chip', type: 'button', 'aria-pressed': String(c === filtroBazar.categoria),
    onclick: () => { filtroBazar.categoria = c; renderEstoqueBazar(); },
  }, c || 'Todas')));

  const gerir = podeGerirBazar();
  const inventario = gerir && filtroBazar.inventario;
  $('bz-inventario').textContent = inventario ? 'Terminar contagem' : 'Contar inventário';
  $('bz-inventario-dica').hidden = !inventario;
  const lista = itensFiltradosBazar();
  $('bz-lista').replaceChildren(...(lista.length ? lista.map((i) => {
    const doacao = i.doacaoId ? doacaoBazar(i.doacaoId) : null;
    let qtd = String(i.quantidade);
    if (inventario && (i.quantidade > 0 || i.situacao === 'esgotado' || i.tipo === 'unico')) {
      qtd = el('input', { class: 'bz-contagem', type: 'number', min: '0', max: i.tipo === 'unico' ? '1' : '100000',
        value: String(i.quantidade), 'aria-label': `Contagem de ${i.nome}` });
      qtd.addEventListener('change', () => ajustarBazar(i, qtd));
    }
    return el('tr', {},
      el('td', { class: 'bz-codigo' }, i.codigo),
      el('td', {}, i.nome, doacao ? el('small', {}, `Doação: ${doacao.doador}`) : null, i.observacao ? el('small', {}, i.observacao) : null),
      el('td', {}, i.categoria),
      el('td', {}, i.tipo === 'unico' ? 'Peça única' : 'Quantidade'),
      el('td', { class: 'dir' }, reaisBazar(i.precoCentavos)),
      el('td', { class: 'dir' }, qtd),
      el('td', {}, pillSituacao(i), !i.etiquetaImpressa && i.quantidade > 0 ? el('small', {}, 'sem etiqueta') : null),
      el('td', {}, el('div', { class: 'bz-acoes' },
        botao('Histórico', () => historicoBazar(i)),
        gerir ? botao('Editar', () => editarItemBazar(i)) : null,
        gerir && i.tipo === 'quantidade' ? botao('Repor', () => reporBazar(i)) : null,
        gerir && i.quantidade > 0 ? botao('Baixa', () => baixaBazar(i)) : null)));
  }) : [el('tr', {}, el('td', { colspan: '8', class: 'bz-vazio' },
    dadosBazar.itens.length ? 'Nenhum item neste filtro.' : 'O estoque está vazio. Cadastre a primeira peça no formulário acima.'))]));
}

for (const id of ['bz-busca', 'bz-situacao', 'bz-sem-etiqueta']) $(id).addEventListener('input', renderEstoqueBazar);
$('bz-novo-tipo').addEventListener('change', () => { $('bz-novo-qtd-campo').hidden = $('bz-novo-tipo').value !== 'quantidade'; });
$('bz-inventario').addEventListener('click', () => { filtroBazar.inventario = !filtroBazar.inventario; renderEstoqueBazar(); });

$('bz-cadastro').addEventListener('submit', async (e) => {
  e.preventDefault();
  const preco = centavosBazar($('bz-novo-preco').value);
  if (!preco) { mensagem($('bz-resultado'), 'Preço inválido. Exemplo: 15,00', false); $('bz-novo-preco').focus(); return; }
  const tipo = $('bz-novo-tipo').value;
  const corpo = {
    nome: $('bz-novo-nome').value.trim(), categoria: $('bz-novo-categoria').value.trim(), tipo,
    precoCentavos: preco, doacaoId: $('bz-novo-doacao').value || null,
  };
  if (tipo === 'quantidade') corpo.quantidade = Number($('bz-novo-qtd').value);
  try {
    const item = await api('POST', '/api/bazar/itens', corpo);
    mensagem($('bz-resultado'), `${item.codigo} · ${item.nome} cadastrado. A etiqueta está na fila de impressão.`);
    $('bz-novo-nome').value = ''; $('bz-novo-preco').value = '';
    $('bz-novo-nome').focus();
    await carregarBazar();
  } catch (ex) { mensagem($('bz-resultado'), ex.message, false); }
});

async function ajustarBazar(item, input) {
  const contagem = Number(input.value);
  if (!Number.isInteger(contagem) || contagem < 0) { input.value = item.quantidade; return; }
  try {
    const r = await api('POST', `/api/bazar/itens/${item.id}/ajuste`, { contagem });
    const dif = r.quantidade - item.quantidade;
    mensagem($('bz-resultado'), dif ? `${item.codigo}: contagem ${contagem} (${dif > 0 ? '+' : ''}${dif}) registrada.` : `${item.codigo}: contagem confere.`);
    Object.assign(item, r);
  } catch (ex) { input.value = item.quantidade; mensagem($('bz-resultado'), ex.message, false); }
}

function editarItemBazar(i) {
  formularioBazar(`Editar ${i.codigo}`, [
    ['Descrição', 'nome', { valor: i.nome, obrigatorio: true, largo: true, maximo: 120 }],
    ['Categoria', 'categoria', { valor: i.categoria, obrigatorio: true, lista: 'bz-categorias', maximo: 40 }],
    ['Preço (R$)', 'preco', { valor: (i.precoCentavos / 100).toFixed(2).replace('.', ','), obrigatorio: true, inputmode: 'decimal',
      ajuda: 'Mudar o preço coloca a etiqueta de volta na fila de impressão.' }],
    ['Doação', 'doacaoId', { valor: i.doacaoId || '', largo: true,
      opcoes: [['', 'Sem doação'], ...dadosBazar.doacoes.map((d) => [d.id, `${dataBazar(d.data)} · ${d.doador}`])] }],
    ['Observação', 'observacao', { valor: i.observacao || '', tipo: 'textarea', largo: true, maximo: 500 }],
  ], async (v) => {
    const precoCentavos = centavosBazar(v.preco);
    if (!precoCentavos) throw new Error('Preço inválido. Exemplo: 15,00');
    await api('PUT', `/api/bazar/itens/${i.id}`, { nome: v.nome, categoria: v.categoria, precoCentavos, doacaoId: v.doacaoId || null, observacao: v.observacao });
  });
}

function reporBazar(i) {
  formularioBazar(`Repor ${i.nome}`, [
    ['Quantas chegaram?', 'quantidade', { tipo: 'number', obrigatorio: true }],
    ['Observação', 'observacao', { largo: true, maximo: 300 }],
  ], (v) => api('POST', `/api/bazar/itens/${i.id}/entrada`, { quantidade: Number(v.quantidade), observacao: v.observacao }), 'Repor');
}

function baixaBazar(i) {
  const campos = [
    ['Motivo', 'motivo', { opcoes: Object.entries(dadosBazar.motivosBaixa), largo: i.tipo === 'unico' }],
    ['Observação (para quem foi, por quê)', 'observacao', { largo: true, maximo: 300 }],
  ];
  if (i.tipo === 'quantidade') campos.splice(1, 0, ['Quantidade', 'quantidade', { tipo: 'number', obrigatorio: true, valor: '1',
    ajuda: `Disponível: ${i.quantidade}` }]);
  formularioBazar(`Baixa: ${i.codigo} · ${i.nome}`, campos, (v) => api('POST', `/api/bazar/itens/${i.id}/baixa`, {
    motivo: v.motivo, observacao: v.observacao, quantidade: i.tipo === 'quantidade' ? Number(v.quantidade) : 1,
  }), 'Dar baixa');
}

function historicoBazar(i) {
  const { dlg, corpo } = janelaBazar(`${i.codigo} · ${i.nome}`);
  const nomes = { entrada: 'Entrada', baixa: 'Baixa', ajuste: 'Ajuste de inventário', venda: 'Venda' };
  corpo.append(el('p', { class: 'dica' }, `${i.categoria} · ${reaisBazar(i.precoCentavos)} · cadastrado por ${i.criadoPor}`),
    el('div', { class: 'bz-historico' }, ...[...(i.movimentos || [])].reverse().map((m) => el('div', {},
      el('time', {}, new Date(m.em).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' })),
      el('span', {}, [nomes[m.tipo] || m.tipo, m.motivo ? ` · ${dadosBazar.motivosBaixa[m.motivo] || m.motivo}` : '',
        m.observacao ? ` · ${m.observacao}` : '', ` · ${m.por}`].join('')),
      el('b', {}, `${m.quantidade > 0 ? '+' : ''}${m.quantidade}`)))));
  const podeExcluir = podeGerirBazar() && (i.movimentos || []).length <= 1;
  const erro = el('p', { class: 'erro', role: 'alert' });
  corpo.append(erro, el('div', { class: 'dialogo-acoes' },
    podeExcluir ? botao('Excluir (cadastrado por engano)', async () => {
      if (!confirm(`Excluir ${i.codigo}? Só use se a peça foi cadastrada por engano.`)) return;
      try { await api('DELETE', `/api/bazar/itens/${i.id}`); dlg.close(); await carregarBazar(); } catch (e) { erro.textContent = e.message; }
    }, 'secundario') : null,
    botao('Fechar', () => dlg.close(), 'secundario')));
}

$('bz-exportar').addEventListener('click', () => {
  const linhas = [['Código', 'Descrição', 'Categoria', 'Tipo', 'Preço', 'Quantidade', 'Situação', 'Doação', 'Etiqueta impressa']];
  for (const i of itensFiltradosBazar()) linhas.push([i.codigo, i.nome, i.categoria, i.tipo === 'unico' ? 'Peça única' : 'Quantidade',
    (i.precoCentavos / 100).toFixed(2).replace('.', ','), i.quantidade, i.situacao, doacaoBazar(i.doacaoId)?.doador || '',
    i.etiquetaImpressa ? 'sim' : 'não']);
  // Ponto e vírgula e BOM: o Excel em português abre direto, com acentos.
  const csv = '﻿' + linhas.map((l) => l.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(';')).join('\r\n');
  const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
  const a = el('a', { href: url, download: `estoque-bazar-${diaIso(new Date())}.csv` });
  document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
});

// ---------- Doações ----------

function whatsappDoacao(d) {
  let numero = d.telefone.replace(/\D/g, '');
  if (numero.length === 10 || numero.length === 11) numero = '55' + numero;
  const texto = `Olá, ${d.doador.split(' ')[0]}! Recebemos sua doação para o Bazar da igreja. Muito obrigado pelo carinho: cada peça vira ajuda para a obra. Deus abençoe!`;
  return `https://api.whatsapp.com/send/?phone=${numero}&text=${encodeURIComponent(texto)}`;
}

function renderDoacoesBazar() {
  const gerir = podeGerirBazar();
  const lista = dadosBazar.doacoes;
  $('bz-doacoes-lista').replaceChildren(...(lista.length ? lista.map((d) => {
    const itens = dadosBazar.itens.filter((i) => i.doacaoId === d.id);
    const noEstoque = itens.reduce((s, i) => s + i.quantidade, 0);
    return el('tr', {},
      el('td', { class: 'dir' }, dataBazar(d.data)),
      el('td', {}, d.doador, d.telefone ? el('small', {}, d.telefone) : null),
      el('td', {}, d.descricao || '—', d.observacao ? el('small', {}, d.observacao) : null),
      el('td', { class: 'dir' }, String(itens.length)),
      el('td', { class: 'dir' }, String(noEstoque)),
      el('td', {}, el('span', { class: `bz-pill ${d.agradecido ? 'ok' : 'aviso'}` }, d.agradecido ? 'agradecido' : 'pendente')),
      el('td', {}, el('div', { class: 'bz-acoes' },
        gerir && d.telefone && !d.agradecido ? el('a', { class: 'botao secundario pequeno', href: whatsappDoacao(d), target: '_blank', rel: 'noopener',
          onclick: () => setTimeout(() => marcarAgradecidoBazar(d), 500) }, 'Agradecer no WhatsApp') : null,
        gerir && !d.agradecido ? botao('Marcar agradecido', () => marcarAgradecidoBazar(d)) : null,
        gerir ? botao('Cadastrar itens', () => {
          mostrarAba('bazar');
          $('bz-novo-doacao').value = d.id; $('bz-novo-nome').focus();
        }) : null,
        gerir ? botao('Editar', () => formDoacaoBazar(d)) : null,
        gerir && !itens.length ? botao('Excluir', async () => {
          if (!confirm(`Excluir a doação de ${d.doador}?`)) return;
          try { await api('DELETE', `/api/bazar/doacoes/${d.id}`); await carregarBazar(); }
          catch (e) { mensagem($('bz-doacoes-resultado'), e.message, false); }
        }) : null)));
  }) : [el('tr', {}, el('td', { colspan: '7', class: 'bz-vazio' }, 'Nenhuma doação registrada ainda.'))]));
}

async function marcarAgradecidoBazar(d) {
  try { await api('PUT', `/api/bazar/doacoes/${d.id}`, { agradecido: true }); await carregarBazar(); }
  catch (e) { mensagem($('bz-doacoes-resultado'), e.message, false); }
}

function formDoacaoBazar(d) {
  formularioBazar(d ? `Doação de ${d.doador}` : 'Registrar doação', [
    ['Quem doou', 'doador', { valor: d?.doador, obrigatorio: true, maximo: 100, ajuda: 'Nome da pessoa, família ou grupo. Pode ser "Anônimo".' }],
    ['Data', 'data', { tipo: 'date', valor: d?.data || diaIso(new Date()), obrigatorio: true }],
    ['Telefone (para agradecer)', 'telefone', { tipo: 'tel', valor: d?.telefone, maximo: 30 }],
    ['O que chegou', 'descricao', { valor: d?.descricao, maximo: 300, ajuda: 'Ex.: roupas adulto e sapatos' }],
    ['Observação', 'observacao', { tipo: 'textarea', valor: d?.observacao, largo: true }],
  ], (v) => d ? api('PUT', `/api/bazar/doacoes/${d.id}`, v) : api('POST', '/api/bazar/doacoes', v), d ? 'Salvar' : 'Registrar');
}
$('bz-nova-doacao').addEventListener('click', () => formDoacaoBazar(null));

// ---------- Edições ----------

function renderEdicoesBazar() {
  const gerir = podeGerirBazar();
  // Aberta primeiro, depois as planejadas (a mais próxima antes) e as encerradas (a mais recente antes).
  const ordem = { aberta: 0, planejada: 1, encerrada: 2 };
  const lista = [...dadosBazar.edicoes].sort((a, b) => ordem[a.estado] - ordem[b.estado] ||
    (a.estado === 'encerrada' ? b.inicio.localeCompare(a.inicio) : a.inicio.localeCompare(b.inicio)));
  $('bz-edicoes-lista').replaceChildren(...(lista.length ? lista.map((e) => {
    const [estado, classe] = ESTADOS_EDICAO[e.estado];
    return el('article', { class: `bz-edicao ${e.estado === 'aberta' ? 'aberta' : ''}` },
      el('span', {}, el('span', { class: `bz-pill ${classe}` }, estado)),
      el('h3', {}, e.nome),
      el('p', {}, periodoBazar(e) + (e.local ? ` · ${e.local}` : '')),
      e.descricao ? el('p', { class: 'dica' }, e.descricao) : null,
      gerir ? el('div', { class: 'bz-acoes' },
        e.estado === 'planejada' ? botao('Abrir edição', () => estadoEdicaoBazar(e, 'aberta'), 'pequeno') : null,
        e.estado === 'aberta' ? botao('Encerrar edição', () => {
          if (confirm(`Encerrar ${e.nome}? O que sobrou continua no estoque para a próxima edição.`)) estadoEdicaoBazar(e, 'encerrada');
        }) : null,
        e.estado === 'encerrada' ? botao('Reabrir', () => estadoEdicaoBazar(e, 'aberta')) : null,
        botao('Editar', () => formEdicaoBazar(e))) : null);
  }) : [el('p', { class: 'bz-vazio' }, 'Nenhuma edição cadastrada. Crie a primeira, por exemplo "Bazar de Natal".')]));
}

async function estadoEdicaoBazar(e, estado) {
  try { await api('PUT', `/api/bazar/edicoes/${e.id}`, { estado }); await carregarBazar(); }
  catch (ex) { mensagem($('bz-edicoes-resultado'), ex.message, false); }
}

function formEdicaoBazar(e) {
  formularioBazar(e ? `Editar ${e.nome}` : 'Nova edição', [
    ['Nome', 'nome', { valor: e?.nome, obrigatorio: true, largo: true, maximo: 80, ajuda: 'Ex.: Bazar de Natal 2026' }],
    ['Começa em', 'inicio', { tipo: 'date', valor: e?.inicio, obrigatorio: true }],
    ['Termina em', 'fim', { tipo: 'date', valor: e?.fim }],
    ['Local', 'local', { valor: e?.local, largo: true, maximo: 100, ajuda: 'Ex.: Salão social' }],
    ['Descrição (aparece na divulgação)', 'descricao', { tipo: 'textarea', valor: e?.descricao, largo: true }],
  ], (v) => {
    if (!v.fim) v.fim = v.inicio;
    return e ? api('PUT', `/api/bazar/edicoes/${e.id}`, v) : api('POST', '/api/bazar/edicoes', v);
  }, e ? 'Salvar' : 'Criar edição');
}
$('bz-nova-edicao').addEventListener('click', () => formEdicaoBazar(null));

// ---------- Etiquetas ----------

const marcadasEtiquetas = new Set();
let ultimasImpressas = [];
let etiquetasIniciadas = false;

function renderEtiquetasBazar() {
  const disponiveis = dadosBazar.itens.filter((i) => i.quantidade > 0).sort((a, b) => a.numero - b.numero);
  // Primeira vez (ou depois de imprimir): marca as que ainda não têm etiqueta.
  if (!etiquetasIniciadas) {
    for (const i of disponiveis) if (!i.etiquetaImpressa) marcadasEtiquetas.add(i.id);
    etiquetasIniciadas = true;
  }
  for (const id of [...marcadasEtiquetas]) if (!disponiveis.some((i) => i.id === id)) marcadasEtiquetas.delete(id);
  const n = marcadasEtiquetas.size;
  $('bz-etq-contagem').textContent = n ? `${n} etiqueta${n > 1 ? 's' : ''} · ${Math.ceil(n / 24)} folha${n > 24 ? 's' : ''} A4` : 'Nenhuma etiqueta marcada';
  $('bz-etq-gerar').disabled = !n;
  $('bz-etq-confirmar').hidden = !ultimasImpressas.length || !podeGerirBazar();
  $('bz-etq-lista').replaceChildren(...(disponiveis.length ? disponiveis.map((i) => {
    const caixa = el('input', { type: 'checkbox', 'aria-label': `Imprimir ${i.codigo}` });
    caixa.checked = marcadasEtiquetas.has(i.id);
    caixa.addEventListener('change', () => { if (caixa.checked) marcadasEtiquetas.add(i.id); else marcadasEtiquetas.delete(i.id); renderEtiquetasBazar(); });
    return el('tr', {}, el('td', {}, caixa), el('td', { class: 'bz-codigo' }, i.codigo), el('td', {}, i.nome),
      el('td', { class: 'dir' }, reaisBazar(i.precoCentavos)),
      el('td', {}, el('span', { class: `bz-pill ${i.etiquetaImpressa ? '' : 'primaria'}` }, i.etiquetaImpressa ? 'impressa' : 'falta imprimir')));
  }) : [el('tr', {}, el('td', { colspan: '5', class: 'bz-vazio' }, 'Nenhum item disponível no estoque.'))]));
}

$('bz-etq-pendentes').addEventListener('click', () => {
  marcadasEtiquetas.clear();
  for (const i of dadosBazar.itens) if (i.quantidade > 0 && !i.etiquetaImpressa) marcadasEtiquetas.add(i.id);
  if (!marcadasEtiquetas.size) mensagem($('bz-etq-resultado'), 'Todas as etiquetas já foram impressas.');
  renderEtiquetasBazar();
});
$('bz-etq-nenhuma').addEventListener('click', () => {
  marcadasEtiquetas.clear();
  renderEtiquetasBazar();
});
$('bz-etq-gerar').addEventListener('click', async () => {
  const ids = [...marcadasEtiquetas];
  try {
    await baixarArquivo(`/api/bazar/etiquetas.pdf?ids=${ids.join(',')}`, 'etiquetas-bazar.pdf');
    ultimasImpressas = ids;
    mensagem($('bz-etq-resultado'), 'PDF baixado. Depois de imprimir, confirme abaixo para tirar essas peças da fila.');
    renderEtiquetasBazar();
  } catch (e) { mensagem($('bz-etq-resultado'), e.message, false); }
});
$('bz-etq-confirmar').addEventListener('click', async () => {
  try {
    const r = await api('POST', '/api/bazar/etiquetas/impressas', { ids: ultimasImpressas });
    mensagem($('bz-etq-resultado'), `${r.marcadas} etiqueta(s) marcadas como impressas.`);
    ultimasImpressas = []; marcadasEtiquetas.clear(); etiquetasIniciadas = false;
    await carregarBazar();
  } catch (e) { mensagem($('bz-etq-resultado'), e.message, false); }
});

