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
    renderEstoqueBazar(); renderDoacoesBazar(); renderEdicoesBazar(); renderEtiquetasBazar(); renderCaixaBazar();
    if (abaAtual === 'bazarPassos') renderPassosBazar();
  } catch (e) {
    for (const id of ['bz-resultado', 'bz-doacoes-resultado', 'bz-edicoes-resultado', 'bz-etq-resultado', 'bz-caixa-resultado']) mensagem($(id), e.message, false);
  }
}
// Estoque, caixa e relatórios emprestam pedaços para o Passo a passo: ao abrir a página própria, eles voltam.
carregar.bazar = () => { devolverBlocosBazar(); return carregarBazar(); };
carregar.bazarEdicoes = carregarBazar;
carregar.bazarCaixa = () => { devolverBlocosBazar(); return carregarBazar(); };
carregar.bazarRelatorios = () => { devolverBlocosBazar(); return carregarRelatorioBazar(); };
carregar.bazarPassos = () => { passoBazar = null; return carregarBazar(); };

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
      el('td', {}, i.nome, i.destaque ? el('span', { class: 'bz-pill primaria bz-destaque' }, i.foto ? 'vitrine · foto' : 'vitrine') : null,
        doacao ? el('small', {}, `Doação: ${doacao.doador}`) : null, i.observacao ? el('small', {}, i.observacao) : null),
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
    ['Vitrine', 'destaque', { valor: String(!!i.destaque), largo: true, opcoes: [['false', 'Não aparece na vitrine'], ['true', 'Destaque na vitrine pública (/bazar)']] }],
    ['Observação', 'observacao', { valor: i.observacao || '', tipo: 'textarea', largo: true, maximo: 500 }],
  ], async (v) => {
    const precoCentavos = centavosBazar(v.preco);
    if (!precoCentavos) throw new Error('Preço inválido. Exemplo: 15,00');
    await api('PUT', `/api/bazar/itens/${i.id}`, { nome: v.nome, categoria: v.categoria, precoCentavos, doacaoId: v.doacaoId || null,
      observacao: v.observacao, destaque: v.destaque === 'true' });
  }).corpo.append(fotoItemBazar(i));
}

/** Foto da peça (para a vitrine): mostra a atual e troca ou remove na hora. */
function fotoItemBazar(i) {
  const area = el('div', { class: 'bz-foto-item' });
  const erro = el('p', { class: 'erro', role: 'alert' });
  async function mostrar() {
    const previa = el('div', { class: 'bz-foto-previa' }, i.foto ? 'Carregando…' : 'Sem foto');
    const arquivo = el('input', { type: 'file', accept: 'image/jpeg,image/png', 'aria-label': 'Escolher foto da peça' });
    arquivo.addEventListener('change', async () => {
      const f = arquivo.files[0];
      if (!f) return;
      if (f.size > 15 * 1024 * 1024) { erro.textContent = 'Foto maior que 15 MB.'; return; }
      erro.textContent = 'Enviando…';
      try {
        const r = await api('POST', `/api/bazar/itens/${i.id}/foto`, f, { bruto: true, tipo: f.type });
        i.foto = r.foto; erro.textContent = ''; mostrar(); carregarBazar();
      } catch (e) { erro.textContent = e.message; }
    });
    area.replaceChildren(el('h3', {}, 'Foto da peça'), previa,
      el('div', { class: 'bz-acoes' }, el('label', { class: 'botao secundario pequeno' }, i.foto ? 'Trocar foto' : 'Escolher foto', arquivo),
        i.foto ? botao('Remover foto', async () => {
          try { await api('DELETE', `/api/bazar/itens/${i.id}/foto`); i.foto = null; mostrar(); carregarBazar(); }
          catch (e) { erro.textContent = e.message; }
        }) : null),
      el('p', { class: 'dica' }, 'A foto aparece na vitrine pública quando a peça está marcada como destaque.'), erro);
    if (i.foto) {
      const url = await urlAutenticada(`/api/bazar/fotos/${i.foto}`).catch(() => null);
      previa.replaceChildren(url ? el('img', { src: url, alt: `Foto de ${i.nome}` }) : 'Foto indisponível');
    }
  }
  mostrar();
  return area;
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
  const celula = (v, coluna) => {
    let texto = String(v ?? '');
    // Só preço e quantidade aceitam números com sinal; códigos e demais campos são texto.
    const numero = (coluna === 4 || coluna === 5) && /^-?\d+(?:[.,]\d+)?(?:[eE][+-]?\d+)?$/.test(texto);
    if (!numero && /^[\s\x00-\x1f\x7f]*[=+\-@\t\r]/.test(texto)) texto = "'" + texto;
    return `"${texto.replace(/"/g, '""')}"`;
  };
  const csv = '﻿' + linhas.map((l) => l.map(celula).join(';')).join('\r\n');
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
      el('td', { class: 'dir' }, reaisBazar(d.vendidoCentavos || 0),
        d.pecasVendidas ? el('small', {}, `${d.pecasVendidas} ${d.pecasVendidas === 1 ? 'peça' : 'peças'}`) : null),
      el('td', {}, el('span', { class: `bz-pill ${d.agradecido ? 'ok' : 'aviso'}` }, d.agradecido ? 'agradecido' : 'pendente')),
      el('td', {}, el('div', { class: 'bz-acoes' },
        gerir && d.telefone && !d.agradecido ? el('a', { class: 'botao secundario pequeno', href: whatsappDoacao(d), target: '_blank', rel: 'noopener',
          onclick: () => setTimeout(() => marcarAgradecidoBazar(d), 500) }, 'Agradecer no WhatsApp') : null,
        gerir && !d.agradecido ? botao('Marcar agradecido', () => marcarAgradecidoBazar(d)) : null,
        gerir ? botao('Cadastrar itens', () => {
          if (abaAtual !== 'bazarPassos') mostrarAba('bazar');
          $('bz-novo-doacao').value = d.id; $('bz-novo-nome').focus();
        }) : null,
        gerir ? botao('Editar', () => formDoacaoBazar(d)) : null,
        gerir && !itens.length ? botao('Excluir', async () => {
          if (!confirm(`Excluir a doação de ${d.doador}?`)) return;
          try { await api('DELETE', `/api/bazar/doacoes/${d.id}`); await carregarBazar(); }
          catch (e) { mensagem($('bz-doacoes-resultado'), e.message, false); }
        }) : null)));
  }) : [el('tr', {}, el('td', { colspan: '8', class: 'bz-vazio' }, 'Nenhuma doação registrada ainda.'))]));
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
      el('span', {}, el('span', { class: `bz-pill ${classe}` }, estado), e.modo === 'simples' ? el('span', { class: 'bz-pill primaria' }, 'simplificada') : null),
      el('h3', {}, e.nome),
      el('p', {}, periodoBazar(e) + (e.local ? ` · ${e.local}` : '')),
      e.descricao ? el('p', { class: 'dica' }, e.descricao) : null,
      e.modo === 'simples' ? el('p', { class: 'dica' }, 'Totais do dia, despesas e balanço; sem estoque nem vitrine.')
        : el('p', { class: 'dica' }, [e.horario, e.mostrarNoSite === false ? 'fora do site' : 'no site /bazar', e.mostrarNaTv === false ? 'fora da TV' : 'na TV'].filter(Boolean).join(' · ')),
      (e.promocoes || []).length ? el('p', { class: 'dica' }, `${e.promocoes.length} promoç${e.promocoes.length > 1 ? 'ões' : 'ão'}: ${e.promocoes.map((x) => x.nome).join(', ')}`) : null,
      gerir ? el('div', { class: 'bz-acoes' },
        // Na simplificada a situação acompanha o caixa: abre com a edição e encerra ao fechar o caixa.
        e.modo !== 'simples' && e.estado === 'planejada' ? botao('Abrir edição', () => estadoEdicaoBazar(e, 'aberta'), 'pequeno') : null,
        e.modo !== 'simples' && e.estado === 'aberta' ? botao('Encerrar edição', () => {
          if (confirm(`Encerrar ${e.nome}? O que sobrou continua no estoque para a próxima edição.`)) estadoEdicaoBazar(e, 'encerrada');
        }) : null,
        e.modo !== 'simples' && e.estado === 'encerrada' ? botao('Reabrir', () => estadoEdicaoBazar(e, 'aberta')) : null,
        e.modo !== 'simples' && e.estado !== 'encerrada' ? botao('Promoções', () => promocoesBazar(e)) : null,
        e.modo === 'simples' ? botao('Passar para completa', () => promoverEdicaoBazar(e)) : null,
        botao('Editar', () => formEdicaoBazar(e)),
        pode('admin') ? botao('Excluir', () => excluirEdicaoBazar(e)) : null) : null);
  }) : [el('p', { class: 'bz-vazio' }, 'Nenhuma edição cadastrada. Crie a primeira, por exemplo "Bazar de Natal".')]));
}

/** Simplificada → completa, sem volta. Mostra o que muda antes de confirmar. */
function promoverEdicaoBazar(e) {
  const { dlg, corpo } = janelaBazar(`Passar ${e.nome} para completa?`);
  const erro = el('p', { class: 'erro', role: 'alert' });
  corpo.append(
    el('p', {}, 'Libera estoque, doações, etiquetas, promoções, equipe, PDV e vitrine para esta edição. Os totais já lançados continuam valendo como vendas só valor.'),
    el('p', {}, el('strong', {}, 'Não dá para voltar para simplificada.')),
    erro,
    el('div', { class: 'dialogo-acoes' }, botao('Agora não', () => dlg.close(), 'secundario'), botao('Passar para completa', async () => {
      try {
        await api('POST', `/api/bazar/edicoes/${e.id}/completa`);
        dlg.close(); passoBazar = null; await carregarBazar();
      } catch (ex) { erro.textContent = ex.message; }
    })));
}

async function estadoEdicaoBazar(e, estado) {
  try { await api('PUT', `/api/bazar/edicoes/${e.id}`, { estado }); await carregarBazar(); }
  catch (ex) { mensagem($('bz-edicoes-resultado'), ex.message, false); }
}

/** Nova edição: primeiro escolhe simplificada ou completa; depois, o formulário do modo escolhido. */
function escolherModoEdicaoBazar() {
  const { dlg, corpo } = janelaBazar('Nova edição do Bazar');
  const cartao = (modo, titulo, texto, inclui, naoInclui) => {
    const b = el('button', { type: 'button', class: 'bz-modo' },
      el('h3', {}, titulo), el('p', { class: 'dica' }, texto),
      el('ul', {}, ...inclui.map((t) => el('li', {}, t)), ...naoInclui.map((t) => el('li', { class: 'nao' }, t))));
    b.addEventListener('click', () => { dlg.close(); formEdicaoBazar(null, modo); });
    return b;
  };
  corpo.append(
    el('p', { class: 'dica' }, 'Escolha como esta edição vai funcionar. Dá para passar de simplificada para completa depois, nunca o contrário.'),
    el('div', { class: 'bz-modos' },
      cartao('simples', 'Simplificada', 'Só o básico: registrar o que foi vendido e mostrar o caixa e o balanço.',
        ['Já abre com o caixa aberto', 'Totais do dia por forma de pagamento', 'Despesas, fechamento e balanço', 'PDF de prestação de contas'],
        ['Sem estoque, etiquetas e doações', 'Sem PDV, promoções e vitrine']),
      cartao('completo', 'Completa', 'Tudo o que o Bazar faz, no passo a passo de 8 etapas.',
        ['Estoque, doações e etiquetas com QR', 'PDV no celular e vários caixas', 'Promoções, vitrine no site e TV', 'Equipe escalada por turno', 'Relatórios por peça'], [])),
    el('div', { class: 'dialogo-acoes' }, botao('Cancelar', () => dlg.close(), 'secundario')));
}

function formEdicaoBazar(e, modoNovo) {
  if (!e && !modoNovo) return escolherModoEdicaoBazar();
  const simples = (e ? e.modo : modoNovo) === 'simples';
  const campos = [
    ['Nome', 'nome', { valor: e?.nome, obrigatorio: true, largo: true, maximo: 80, ajuda: simples ? 'Ex.: Bazar de Páscoa 2027' : 'Ex.: Bazar de Natal 2026' }],
    ['Começa em', 'inicio', { tipo: 'date', valor: e?.inicio, obrigatorio: true }],
    ['Termina em', 'fim', { tipo: 'date', valor: e?.fim }],
    ['Local', 'local', { valor: e?.local, largo: true, maximo: 100, ajuda: 'Ex.: Salão social' }],
  ];
  if (!simples) {
    campos.push(
      ['Horário', 'horario', { valor: e?.horario, largo: true, maximo: 120, ajuda: 'Ex.: Sáb 8h às 18h · Dom 9h às 13h' }],
      ['Descrição (aparece na divulgação)', 'descricao', { tipo: 'textarea', valor: e?.descricao, largo: true }],
      ['Página pública /bazar', 'mostrarNoSite', { valor: String(e?.mostrarNoSite ?? true), opcoes: [['true', 'Mostrar'], ['false', 'Não mostrar']] }],
      ['Mural da TV', 'mostrarNaTv', { valor: String(e?.mostrarNaTv ?? true), opcoes: [['true', 'Mostrar (21 dias antes)'], ['false', 'Não mostrar']] }]);
  }
  if (simples && !e) {
    campos.push(['Troco inicial do caixa (R$)', 'troco', { valor: '0,00', inputmode: 'decimal', obrigatorio: true,
      ajuda: 'O Caixa 1 já abre com esse dinheiro na gaveta.' }]);
  }
  campos.push(
    ['Parte do Bazar (%)', 'partePercentual', { tipo: 'number', valor: String(e?.partePercentual ?? 10),
      ajuda: 'Fica no caixa próprio do Bazar. Aparece na prestação de contas.' }],
    ['Calculada sobre', 'parteBase', { valor: e?.parteBase ?? 'faturamento',
      opcoes: [['faturamento', 'Faturamento (total vendido)'], ['lucro', 'Lucro líquido (vendido menos despesas)']] }],
    ['Pastor (assinatura)', 'pastor1', { valor: e?.assinaturas?.pastor1, maximo: 80 }],
    ['Pastor (assinatura)', 'pastor2', { valor: e?.assinaturas?.pastor2, maximo: 80 }],
    ['Liderança do Bazar (assinatura)', 'lider1', { valor: e?.assinaturas?.lider1, maximo: 80 }],
    ['Liderança do Bazar (assinatura)', 'lider2', { valor: e?.assinaturas?.lider2, maximo: 80,
      ajuda: 'Nomes impressos sob as linhas de assinatura da prestação de contas.' }]);
  formularioBazar(e ? `Editar ${e.nome}` : simples ? 'Nova edição simplificada' : 'Nova edição completa', campos, async (v) => {
    if (!v.fim) v.fim = v.inicio;
    if (!simples) {
      v.mostrarNoSite = v.mostrarNoSite === 'true';
      v.mostrarNaTv = v.mostrarNaTv === 'true';
    }
    const pct = Number(v.partePercentual || 0);
    if (!Number.isInteger(pct) || pct < 0 || pct > 100) throw new Error('Parte do Bazar: um número inteiro de 0 a 100.');
    v.partePercentual = pct;
    v.assinaturas = { pastor1: v.pastor1, pastor2: v.pastor2, lider1: v.lider1, lider2: v.lider2 };
    for (const k of ['pastor1', 'pastor2', 'lider1', 'lider2']) delete v[k];
    if (e) return api('PUT', `/api/bazar/edicoes/${e.id}`, v);
    if (simples) {
      const troco = centavosBazar(v.troco);
      if (troco == null) throw new Error('Troco inválido. Exemplo: 100,00');
      v.modo = 'simples';
      v.trocoCentavos = troco;
      delete v.troco;
    }
    const criada = await api('POST', '/api/bazar/edicoes', v);
    if (simples) {
      edicaoPassosId = criada.id; passoBazar = null;
      if (abaAtual !== 'bazarPassos') mostrarAba('bazarPassos');
    }
    return criada;
  }, e ? 'Salvar' : simples ? 'Criar e abrir o caixa' : 'Criar edição');
}
$('bz-nova-edicao').addEventListener('click', () => formEdicaoBazar(null));

function excluirEdicaoBazar(e) {
  const caixas = (dadosBazar.caixas || []).filter((c) => c.edicaoId === e.id).length;
  const { corpo } = formularioBazar(`Excluir ${e.nome}`, [
    ['Digite o nome da edição para confirmar', 'confirmacao', { obrigatorio: true, largo: true, ajuda: e.nome }],
  ], async (v) => {
    const r = await api('POST', `/api/bazar/edicoes/${e.id}/excluir`, { confirmacao: v.confirmacao });
    mensagem($('bz-edicoes-resultado'), `${r.nome} excluída: ${r.caixas} caixa(s), ${r.vendas} venda(s) e ${r.vales} vale(s) apagados; ` +
      `${r.pecasDevolvidas} peça(s) voltaram ao estoque.`);
  }, 'Excluir para sempre');
  corpo.querySelector('form').before(el('div', { class: 'bz-aviso-exclusao' },
    el('p', {}, el('strong', {}, 'Isto não tem volta. '),
      `Apaga a edição com ${caixas ? `${caixas} caixa(s), ` : ''}todas as vendas, vales e promoções dela. As peças vendidas voltam ao estoque, ` +
      'e a parte do Bazar desta edição sai do caixa próprio do Bazar. Fica registrado na auditoria.'),
    el('p', { class: 'dica' }, 'Para guardar o histórico, use "Encerrar edição" em vez de excluir.')));
}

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

// ---------- Caixa ----------

const FORMAS_BAZAR = { dinheiro: 'Dinheiro', pix: 'PIX', cartao: 'Cartão' };
const CEDULAS_BAZAR = [20000, 10000, 5000, 2000, 1000, 500, 200, 100, 50, 25, 10, 5];
const horaBazar = (iso) => new Date(iso).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
const dataHoraBazar = (iso) => new Date(iso).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
const nomeCedula = (c) => c >= 100 ? `R$ ${c / 100}` : `${c} centavos`;

function pillDiferenca(dif) {
  if (dif === 0) return el('span', { class: 'bz-pill ok' }, 'confere');
  return el('span', { class: `bz-pill ${Math.abs(dif) <= 500 ? 'aviso' : 'alerta'}` }, `${dif > 0 ? 'sobrou ' : 'faltou '}${reaisBazar(Math.abs(dif))}`);
}

function linhasResumoCaixa(r) {
  return el('dl', { class: 'bz-resumo-caixa' },
    el('dt', {}, 'Vendas'), el('dd', {}, `${r.vendas}${r.canceladas ? ` (${r.canceladas} cancelada${r.canceladas > 1 ? 's' : ''})` : ''}`),
    ...Object.entries(FORMAS_BAZAR).flatMap(([f, nome]) => [el('dt', {}, nome), el('dd', {}, reaisBazar(r.porForma[f]))]),
    el('dt', {}, el('b', {}, 'Total vendido')), el('dd', {}, el('b', {}, reaisBazar(r.totalCentavos))),
    r.sangriasCentavos ? [el('dt', {}, 'Sangrias'), el('dd', {}, '−' + reaisBazar(r.sangriasCentavos))] : null,
    r.suprimentosCentavos ? [el('dt', {}, 'Suprimentos'), el('dd', {}, reaisBazar(r.suprimentosCentavos))] : null,
    r.semEtiquetaCentavos ? [el('dt', {}, 'Sem etiqueta (só valor)'), el('dd', {}, reaisBazar(r.semEtiquetaCentavos))] : null,
    r.valesCentavos ? [el('dt', {}, 'Vales (despesas)'), el('dd', {}, '−' + reaisBazar(r.valesCentavos))] : null,
    el('dt', {}, 'Dinheiro na gaveta'), el('dd', {}, reaisBazar(r.dinheiroEsperadoCentavos)));
}

function renderCaixaBazar() {
  const aberta = dadosBazar.edicoes.find((e) => e.estado === 'aberta');
  const caixas = dadosBazar.caixas || [];
  const gerir = pode('bazarCaixa');
  $('bz-caixa-sub').textContent = aberta ? `Edição aberta: ${aberta.nome}` : 'Nenhuma edição aberta: abra no Passo a passo (Abrir o bazar) antes de abrir o caixa.';
  $('bz-abrir-caixa').disabled = !aberta;
  const abertos = caixas.filter((c) => c.estado === 'aberto');
  $('bz-caixas-abertos').replaceChildren(...(abertos.length ? abertos.map((c) => el('article', { class: 'bz-edicao aberta' },
    el('span', {}, el('span', { class: 'bz-pill ok' }, 'Aberto')),
    el('h3', {}, c.nome),
    el('p', { class: 'dica' }, `Aberto ${dataHoraBazar(c.abertoEm)} por ${c.abertoPor} · troco ${reaisBazar(c.trocoCentavos)}`),
    linhasResumoCaixa(c.resumo),
    el('div', { class: 'bz-acoes' },
      botao('Vendas e vales', () => detalheCaixaBazar(c)),
      gerir ? botao('+ Vale', () => valeCaixaBazar(c)) : null,
      gerir ? botao('Sangria', () => movimentoCaixaBazar(c, 'sangria')) : null,
      gerir ? botao('Suprimento', () => movimentoCaixaBazar(c, 'suprimento')) : null,
      gerir ? botao('Fechar caixa', () => fecharCaixaBazar(c), 'pequeno') : null)))
    : [el('p', { class: 'bz-vazio' }, aberta ? 'Nenhum caixa aberto.' : 'Sem edição aberta, não há caixa.')]));
  const fechados = caixas.filter((c) => c.estado === 'fechado');
  const edicao = (id) => dadosBazar.edicoes.find((e) => e.id === id)?.nome || '';
  $('bz-caixas-fechados').replaceChildren(...(fechados.length ? fechados.map((c) => el('tr', {},
    el('td', {}, c.nome, el('small', {}, edicao(c.edicaoId))),
    el('td', {}, dataHoraBazar(c.abertoEm), el('small', {}, c.abertoPor)),
    el('td', {}, dataHoraBazar(c.fechamento.em), el('small', {}, c.fechamento.por)),
    el('td', { class: 'dir' }, reaisBazar(c.fechamento.resumo.totalCentavos), el('small', {}, `${c.fechamento.resumo.vendas} vendas`)),
    el('td', { class: 'dir' }, reaisBazar(c.fechamento.contadoCentavos)),
    el('td', {}, pillDiferenca(c.fechamento.diferencaCentavos)),
    el('td', {}, el('div', { class: 'bz-acoes' }, botao('Ver', () => detalheCaixaBazar(c))))))
    : [el('tr', {}, el('td', { colspan: '7', class: 'bz-vazio' }, 'Nenhum caixa fechado ainda.'))]));
  $('bz-prestacao').hidden = !pode('bazarRelatorios');
  $('bz-fundo').hidden = !gerir;
  if (gerir) carregarFundoBazar();
}

// ---------- Vales (despesas pagas com o dinheiro da gaveta) ----------

const CATEGORIAS_VALE_BAZAR = { gas: 'Gás', alimentacao: 'Alimentação', limpeza: 'Limpeza', material: 'Material', transporte: 'Transporte', outro: 'Outro' };

function valeCaixaBazar(c) {
  formularioBazar(`Vale · ${c.nome}`, [
    ['Valor (R$)', 'valor', { inputmode: 'decimal', obrigatorio: true,
      ajuda: `Dinheiro que sai da gaveta para uma despesa. Na gaveta agora: ${reaisBazar(c.resumo.dinheiroEsperadoCentavos)}.` }],
    ['Categoria', 'categoria', { valor: 'gas', opcoes: Object.entries(CATEGORIAS_VALE_BAZAR) }],
    ['Para quê?', 'descricao', { largo: true, obrigatorio: true, maximo: 160, ajuda: 'Ex.: botijão de gás P13 da cozinha' }],
    ['Quem pegou o dinheiro?', 'recebidoPor', { largo: true, obrigatorio: true, maximo: 80 }],
  ], async (v) => {
    const valor = centavosBazar(v.valor);
    if (!valor) throw new Error('Valor inválido. Exemplo: 125,00');
    await api('POST', `/api/bazar/caixas/${c.id}/vales`, { valorCentavos: valor, categoria: v.categoria, descricao: v.descricao, recebidoPor: v.recebidoPor });
    mensagem($('bz-caixa-resultado'), 'Vale registrado. A foto do comprovante pode ser enviada em "Vendas e vales".');
  }, 'Registrar vale');
}

function enviarComprovanteBazar(c, vale, aoTerminar, erro) {
  const arquivo = el('input', { type: 'file', accept: 'image/jpeg,image/png', capture: 'environment' });
  arquivo.addEventListener('change', async () => {
    const f = arquivo.files[0];
    if (!f) return;
    if (f.size > 15 * 1024 * 1024) { erro.textContent = 'Foto maior que 15 MB.'; return; }
    try {
      await api('POST', `/api/bazar/caixas/${c.id}/vales/${vale.id}/comprovante`, f, { bruto: true, tipo: f.type });
      aoTerminar();
    } catch (e) { erro.textContent = e.message; }
  });
  arquivo.click();
}

async function verComprovanteBazar(nome, erro) {
  try { window.open(await urlAutenticada(`/api/bazar/fotos/${nome}`), '_blank', 'noopener'); }
  catch (e) { erro.textContent = e.message; }
}

// ---------- Caixa próprio do Bazar (parte das edições, entradas e gastos) ----------

async function carregarFundoBazar() {
  let f;
  try { f = await api('GET', '/api/bazar/fundo'); }
  catch (e) { mensagem($('bz-fundo-resultado'), e.message, false); return; }
  $('bz-fundo-saldo').textContent = reaisBazar(f.saldoCentavos);
  const linhas = [
    ...f.partes.map((x) => ({ data: x.inicio, texto: `Parte de ${x.nome}`, sub: `${x.percentual}% ${x.base === 'lucro' ? 'do lucro líquido' : 'do faturamento'}${x.parcial ? ' · caixa ainda aberto' : ''}`, valor: x.valorCentavos })),
    ...f.lancamentos.map((l) => ({ data: l.data, texto: l.descricao, sub: `${l.tipo === 'gasto' ? 'Gasto' : 'Entrada'} · ${l.por}${l.anulado ? ` · anulado por ${l.anuladoPor}: ${l.motivoAnulacao}` : ''}`,
      valor: l.tipo === 'gasto' ? -l.valorCentavos : l.valorCentavos, lanc: l })),
  ].sort((a, b) => b.data.localeCompare(a.data));
  $('bz-fundo-lista').replaceChildren(...(linhas.length ? linhas.map((x) => {
    const acoes = el('div', { class: 'bz-acoes' });
    if (x.lanc && !x.lanc.anulado) acoes.append(botao('Anular', () => {
      const motivo = el('input', { maxlength: 200, placeholder: 'Motivo', 'aria-label': 'Motivo da anulação' });
      acoes.replaceChildren(motivo, botao('Confirmar', async () => {
        try { await api('POST', `/api/bazar/fundo/${x.lanc.id}/anular`, { motivo: motivo.value.trim() }); carregarFundoBazar(); }
        catch (e) { mensagem($('bz-fundo-resultado'), e.message, false); }
      }, 'pequeno'));
      motivo.focus();
    }));
    return el('tr', { class: x.lanc?.anulado ? 'bz-anulado' : '' },
      el('td', {}, dataBazar(x.data)), el('td', {}, x.texto, el('small', {}, x.sub)),
      el('td', { class: 'dir' }, (x.valor < 0 ? '−' : '+') + reaisBazar(Math.abs(x.valor))), el('td', {}, acoes));
  }) : [el('tr', {}, el('td', { colspan: '4', class: 'bz-vazio' }, 'Ainda não há movimento. A parte de cada edição entra sozinha conforme as vendas.'))]));
}

function lancarFundoBazar(tipo) {
  const gasto = tipo === 'gasto';
  formularioBazar(gasto ? 'Gasto do caixa do Bazar' : 'Entrada no caixa do Bazar', [
    ['Valor (R$)', 'valor', { inputmode: 'decimal', obrigatorio: true }],
    ['Data', 'data', { tipo: 'date', valor: new Date().toISOString().slice(0, 10), obrigatorio: true }],
    ['Descrição', 'descricao', { largo: true, obrigatorio: true, maximo: 160,
      ajuda: gasto ? 'Ex.: araras e cabides novos' : 'Ex.: saldo que já existia antes do sistema' }],
  ], async (v) => {
    const valor = centavosBazar(v.valor);
    if (!valor) throw new Error('Valor inválido. Exemplo: 250,00');
    await api('POST', '/api/bazar/fundo', { tipo, valorCentavos: valor, data: v.data, descricao: v.descricao });
  }, gasto ? 'Registrar gasto' : 'Registrar entrada');
}
$('bz-fundo-gasto').addEventListener('click', () => lancarFundoBazar('gasto'));
$('bz-fundo-entrada').addEventListener('click', () => lancarFundoBazar('entrada'));
$('bz-prestacao').addEventListener('click', async () => {
  try { await baixarArquivo('/api/bazar/relatorio/prestacao.pdf', 'prestacao-bazar.pdf'); }
  catch (e) { mensagem($('bz-caixa-resultado'), e.message, false); }
});

function abrirCaixaFormBazar() {
  const abertos = (dadosBazar.caixas || []).filter((c) => c.estado === 'aberto').length;
  formularioBazar('Abrir caixa', [
    ['Nome do caixa', 'nome', { valor: `Caixa ${abertos + 1}`, obrigatorio: true, maximo: 40, ajuda: 'Um por mesa ou celular que recebe dinheiro.' }],
    ['Troco inicial (R$)', 'troco', { valor: '0,00', inputmode: 'decimal', obrigatorio: true, ajuda: 'O dinheiro que já está na gaveta ao abrir.' }],
  ], async (v) => {
    const troco = v.troco ? centavosBazar(v.troco) : 0;
    if (troco == null) throw new Error('Troco inválido. Exemplo: 150,00');
    await api('POST', '/api/bazar/caixas', { nome: v.nome, trocoCentavos: troco });
  }, 'Abrir caixa');
}
$('bz-abrir-caixa').addEventListener('click', abrirCaixaFormBazar);

function movimentoCaixaBazar(c, tipo) {
  const sangria = tipo === 'sangria';
  formularioBazar(`${sangria ? 'Sangria' : 'Suprimento'} · ${c.nome}`, [
    ['Valor (R$)', 'valor', { inputmode: 'decimal', obrigatorio: true,
      ajuda: sangria ? `Dinheiro que sai da gaveta (para o cofre). Na gaveta agora: ${reaisBazar(c.resumo.dinheiroEsperadoCentavos)}.`
        : 'Dinheiro que entra na gaveta para troco.' }],
    ['Observação', 'observacao', { largo: true, maximo: 200, ajuda: sangria ? 'Ex.: entregue ao tesoureiro' : 'Ex.: moedas do cofre' }],
  ], async (v) => {
    const valor = centavosBazar(v.valor);
    if (!valor) throw new Error('Valor inválido. Exemplo: 100,00');
    await api('POST', `/api/bazar/caixas/${c.id}/movimentos`, { tipo, valorCentavos: valor, observacao: v.observacao });
  }, sangria ? 'Registrar sangria' : 'Registrar suprimento');
}

/** Tabela dos vales de um caixa, com comprovante e anulação (só com o caixa aberto). */
function tabelaValesBazar(c, vales, estadoCaixa, erro, recarregar) {
  const gerirVale = pode('bazarCaixa');
  return el('div', { class: 'bz-rolagem' }, el('table', { class: 'bz-tabela' },
    el('thead', {}, el('tr', {}, el('th', {}, 'Nº'), el('th', {}, 'Hora'), el('th', {}, 'Para quê'), el('th', {}, 'Comprovante'), el('th', { class: 'dir' }, 'Valor'), el('th', {}))),
    el('tbody', {}, ...vales.map((v) => {
      const acoes = el('div', { class: 'bz-acoes' });
      if (v.anulado) acoes.append(el('span', { class: 'bz-pill' }, 'anulado'));
      else if (gerirVale && estadoCaixa === 'aberto') acoes.append(botao('Anular', () => {
        const motivo = el('input', { maxlength: 200, placeholder: 'Motivo (ex.: valor errado)', 'aria-label': 'Motivo da anulação' });
        acoes.replaceChildren(motivo, botao('Confirmar', async () => {
          try { await api('POST', `/api/bazar/caixas/${c.id}/vales/${v.id}/anular`, { motivo: motivo.value.trim() }); await recarregar(); }
          catch (e) { erro.textContent = e.message; }
        }, 'pequeno'));
        motivo.focus();
      }));
      return el('tr', { class: v.anulado ? 'bz-anulado' : '' },
        el('td', {}, String(v.numero)),
        el('td', {}, horaBazar(v.em), el('small', {}, v.por)),
        el('td', {}, `${CATEGORIAS_VALE_BAZAR[v.categoria] || 'Outro'} · ${v.descricao}`, el('small', {}, `Pegou: ${v.recebidoPor}`),
          v.anulado ? el('small', {}, `Anulado por ${v.anuladoPor}: ${v.motivoAnulacao}`) : null),
        el('td', {}, el('div', { class: 'bz-acoes' },
          v.comprovante ? botao('Ver foto', () => verComprovanteBazar(v.comprovante, erro)) : el('span', { class: 'bz-pill aviso' }, 'falta'),
          gerirVale && !v.anulado ? botao(v.comprovante ? 'Trocar' : 'Enviar foto', () => enviarComprovanteBazar(c, v, recarregar, erro)) : null)),
        el('td', { class: 'dir' }, '−' + reaisBazar(v.valorCentavos)),
        el('td', {}, acoes));
    }))));
}

async function detalheCaixaBazar(c) {
  const { dlg, corpo } = janelaBazar(`${c.nome}${c.estado === 'fechado' ? ' (fechado)' : ''}`);
  dlg.classList.add('bz-detalhe-caixa');
  const erro = el('p', { class: 'erro', role: 'alert' });
  corpo.append(el('p', { class: 'dica' }, 'Carregando…'));
  let d;
  try { d = await api('GET', `/api/bazar/caixas/${c.id}`); } catch (e) { corpo.lastChild.textContent = e.message; return; }
  corpo.lastChild.remove();
  const f = d.fechamento;
  if (f) {
    corpo.append(el('h3', {}, 'Fechamento'),
      el('p', {}, `Fechado ${dataHoraBazar(f.em)} por ${f.por}. Esperado ${reaisBazar(f.esperadoCentavos)}, contado ${reaisBazar(f.contadoCentavos)} `, pillDiferenca(f.diferencaCentavos)),
      el('p', { class: 'dica' }, Object.entries(f.contagem).sort((a, b) => b[0] - a[0]).map(([ced, q]) => `${q} × ${nomeCedula(Number(ced))}`).join(' · ') || 'Gaveta vazia.'),
      f.observacao ? el('p', {}, f.observacao) : '');
  }
  corpo.append(el('h3', {}, 'Resumo'), linhasResumoCaixa(d.resumo));
  const movimentos = (d.movimentos || []).filter((m) => m.tipo !== 'vale');
  if (movimentos.length) {
    corpo.append(el('h3', {}, 'Sangrias e suprimentos'), el('div', { class: 'bz-historico' }, ...movimentos.map((m) => el('div', {},
      el('time', {}, dataHoraBazar(m.em)), el('span', {}, `${m.tipo === 'sangria' ? 'Sangria' : 'Suprimento'} · ${m.por}${m.observacao ? ' · ' + m.observacao : ''}`),
      el('b', {}, (m.tipo === 'sangria' ? '−' : '+') + reaisBazar(m.valorCentavos))))));
  }
  const vales = (d.movimentos || []).filter((m) => m.tipo === 'vale');
  if (vales.length) {
    const reabrir = async () => { dlg.close(); await carregarBazar(); detalheCaixaBazar(c); };
    corpo.append(el('h3', {}, `Vales (${vales.length})`), tabelaValesBazar(c, vales, d.estado, erro, reabrir));
  }
  const podeCancelar = pode('bazarCaixa') && d.estado === 'aberto';
  corpo.append(el('h3', {}, `Vendas (${d.vendas.length})`), d.vendas.length ? el('div', { class: 'bz-rolagem' }, el('table', { class: 'bz-tabela' },
    el('thead', {}, el('tr', {}, el('th', {}, 'Nº'), el('th', {}, 'Hora'), el('th', {}, 'Itens'), el('th', {}, 'Forma'), el('th', { class: 'dir' }, 'Total'), el('th', {}))),
    el('tbody', {}, ...d.vendas.map((v) => {
      const acoes = el('div', { class: 'bz-acoes' });
      if (v.cancelada) acoes.append(el('span', { class: 'bz-pill' }, 'cancelada'));
      else if (podeCancelar) acoes.append(botao('Cancelar', () => {
        const motivo = el('input', { maxlength: 200, placeholder: 'Motivo (ex.: cliente desistiu)', 'aria-label': 'Motivo do cancelamento' });
        acoes.replaceChildren(motivo, botao('Confirmar', async () => {
          try {
            await api('POST', `/api/bazar/vendas/${v.id}/cancelar`, { motivo: motivo.value.trim() });
            dlg.close(); await carregarBazar(); detalheCaixaBazar(c);
          } catch (e) { erro.textContent = e.message; }
        }, 'pequeno'));
        motivo.focus();
      }));
      return el('tr', {},
        el('td', {}, String(v.numero)),
        el('td', {}, horaBazar(v.em), el('small', {}, v.vendedor)),
        el('td', {}, v.avulsa ? `Sem etiqueta${v.descricao ? `: ${v.descricao}` : ''}` : v.itens.map((i) => `${i.quantidade > 1 ? i.quantidade + '× ' : ''}${i.nome}`).join(', '),
          v.cancelada ? el('small', {}, `Cancelada por ${v.canceladaPor}: ${v.motivoCancelamento}`) : null),
        el('td', {}, FORMAS_BAZAR[v.forma], v.trocoCentavos ? el('small', {}, `troco ${reaisBazar(v.trocoCentavos)}`) : null),
        el('td', { class: 'dir' }, reaisBazar(v.totalCentavos)),
        el('td', {}, acoes));
    })))) : el('p', { class: 'dica' }, 'Nenhuma venda neste caixa.'));
  corpo.append(erro, el('div', { class: 'dialogo-acoes' }, botao('Fechar janela', () => dlg.close(), 'secundario')));
}

function fecharCaixaBazar(c) {
  const { dlg, corpo } = janelaBazar(`Fechar ${c.nome}`);
  const r = c.resumo;
  const inputs = {};
  const grade = el('div', { class: 'bz-cedulas' }, ...CEDULAS_BAZAR.map((ced) => {
    const input = el('input', { type: 'number', min: '0', max: '100000', inputmode: 'numeric', 'aria-label': `Quantidade de ${nomeCedula(ced)}` });
    input.addEventListener('input', conta);
    inputs[ced] = input;
    return el('label', { class: 'bz-cedula' }, el('span', {}, ced >= 100 ? `R$ ${ced / 100}` : `${ced}¢`), input);
  }));
  const contado = el('strong'), diferenca = el('span');
  function soma() { return CEDULAS_BAZAR.reduce((s, ced) => s + ced * (parseInt(inputs[ced].value, 10) || 0), 0); }
  function conta() {
    const total = soma();
    contado.textContent = reaisBazar(total);
    diferenca.replaceChildren(pillDiferenca(total - r.dinheiroEsperadoCentavos));
  }
  const obs = el('textarea', { maxlength: 500, placeholder: 'Ex.: faltou troco de R$ 2,50; PIX conferido no extrato' });
  const erro = el('p', { class: 'erro', role: 'alert' });
  corpo.append(
    el('p', { class: 'dica' }, 'Conte o dinheiro da gaveta e digite quantas notas e moedas de cada valor. A diferença fica registrada.'),
    grade,
    el('dl', { class: 'bz-resumo-caixa' },
      el('dt', {}, 'Dinheiro esperado'), el('dd', {}, reaisBazar(r.dinheiroEsperadoCentavos)),
      el('dt', {}, 'Contado'), el('dd', {}, contado),
      el('dt', {}, 'Diferença'), el('dd', {}, diferenca),
      el('dt', {}, 'PIX (confira no extrato)'), el('dd', {}, reaisBazar(r.porForma.pix)),
      el('dt', {}, 'Cartão (confira na maquininha)'), el('dd', {}, reaisBazar(r.porForma.cartao))),
    el('label', {}, 'Observação', obs), erro,
    el('div', { class: 'dialogo-acoes' }, botao('Voltar', () => dlg.close(), 'secundario'), botao('Fechar caixa', async () => {
      const contagem = Object.fromEntries(CEDULAS_BAZAR.map((ced) => [String(ced), parseInt(inputs[ced].value, 10) || 0]));
      const dif = soma() - r.dinheiroEsperadoCentavos;
      if (!confirm(`Fechar o ${c.nome}? ${dif === 0 ? 'A contagem confere.' : `Diferença de ${reaisBazar(dif)}.`} Depois de fechado, ele não recebe mais vendas.`)) return;
      try {
        await api('POST', `/api/bazar/caixas/${c.id}/fechar`, { contagem, observacao: obs.value.trim() });
        if (dadosBazar.edicoes.find((x) => x.id === c.edicaoId)?.modo === 'simples') passoBazar = 's-balanco';
        dlg.close(); await carregarBazar();
        mensagem($('bz-caixa-resultado'), `${c.nome} fechado. ${dif === 0 ? 'A contagem conferiu.' : `Diferença registrada: ${reaisBazar(dif)}.`}`);
      } catch (e) { erro.textContent = e.message; }
    }, '')));
  conta();
  inputs[CEDULAS_BAZAR[0]].focus();
}

// ---------- Promoções ----------

const descricaoPromocao = (x) => `${x.tipo === 'percentual' ? `${x.valor}% de desconto` : `tudo a ${reaisBazar(x.valor)}`}` +
  ` em ${x.categoria || 'todas as categorias'} · ${dataHoraBazar(x.inicio)} até ${dataHoraBazar(x.fim)}`;

function promocoesBazar(e) {
  const { dlg, corpo } = janelaBazar(`Promoções · ${e.nome}`);
  const erro = el('p', { class: 'erro', role: 'alert' });
  const lista = el('div', { class: 'bz-promos' });
  function mostrar(promocoes) {
    lista.replaceChildren(...(promocoes.length ? promocoes.map((x) => el('div', { class: 'bz-promo' },
      el('span', {}, el('b', {}, x.nome), el('br'), el('small', { class: 'dica' }, descricaoPromocao(x))),
      botao('Apagar', async () => {
        try {
          await api('DELETE', `/api/bazar/edicoes/${e.id}/promocoes/${x.id}`);
          e.promocoes = e.promocoes.filter((y) => y.id !== x.id); mostrar(e.promocoes); await carregarBazar();
        } catch (ex) { erro.textContent = ex.message; }
      })))
      : [el('p', { class: 'dica' }, 'Nenhuma promoção. O preço vale o da etiqueta.')]));
  }
  e.promocoes = e.promocoes || [];
  mostrar(e.promocoes);
  corpo.append(el('p', { class: 'dica' }, 'A promoção entra sozinha no preço do PDV, no horário marcado. A etiqueta continua com o preço cheio. Se duas promoções valem para a mesma peça, fica a mais barata.'), lista);
  const form = el('form', { class: 'casa-form' });
  const inicioPadrao = `${e.inicio}T08:00`, fimPadrao = `${e.fim}T18:00`;
  const campos = {
    nome: el('input', { required: true, maxlength: 60, placeholder: 'Ex.: Roupas a R$ 5 no domingo' }),
    categoria: el('select', {}, el('option', { value: '' }, 'Todas as categorias'), ...categoriasBazar().map((c) => el('option', { value: c }, c))),
    tipo: el('select', {}, el('option', { value: 'percentual' }, 'Desconto em %'), el('option', { value: 'precoFixo' }, 'Preço fixo (tudo a R$ X)')),
    valor: el('input', { required: true, inputmode: 'decimal', placeholder: '50' }),
    inicio: el('input', { type: 'datetime-local', required: true, value: inicioPadrao }),
    fim: el('input', { type: 'datetime-local', required: true, value: fimPadrao }),
  };
  const rotuloValor = el('span', {}, 'Desconto (%)');
  campos.tipo.addEventListener('change', () => {
    rotuloValor.textContent = campos.tipo.value === 'percentual' ? 'Desconto (%)' : 'Preço de cada peça (R$)';
    campos.valor.placeholder = campos.tipo.value === 'percentual' ? '50' : '5,00';
  });
  form.append(
    el('label', { class: 'largo' }, 'Nome', campos.nome),
    el('label', {}, 'Vale para', campos.categoria),
    el('label', {}, 'Tipo', campos.tipo),
    el('label', {}, rotuloValor, campos.valor),
    el('span'),
    el('label', {}, 'Começa', campos.inicio),
    el('label', {}, 'Termina', campos.fim),
    erro,
    el('div', { class: 'dialogo-acoes largo' }, botao('Fechar', () => dlg.close(), 'secundario'),
      el('button', { class: 'botao', type: 'submit' }, 'Criar promoção')));
  corpo.append(el('h3', {}, 'Nova promoção'), form);
  form.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    erro.textContent = '';
    const percentual = campos.tipo.value === 'percentual';
    const valor = percentual ? Number(campos.valor.value.replace(',', '.')) : centavosBazar(campos.valor.value);
    if (!valor || (percentual && !Number.isInteger(valor))) { erro.textContent = percentual ? 'Desconto em % inteiro, de 1 a 90.' : 'Preço inválido. Exemplo: 5,00'; return; }
    try {
      const nova = await api('POST', `/api/bazar/edicoes/${e.id}/promocoes`, {
        nome: campos.nome.value.trim(), categoria: campos.categoria.value, tipo: campos.tipo.value, valor,
        inicio: campos.inicio.value, fim: campos.fim.value,
      });
      e.promocoes = [...e.promocoes, nova]; mostrar(e.promocoes);
      campos.nome.value = ''; campos.valor.value = '';
      await carregarBazar();
    } catch (ex) { erro.textContent = ex.message; }
  });
}

// ---------- Relatórios ----------

let relatorioBazar = null;

async function carregarRelatorioBazar(preferida) {
  try {
    if (!dadosBazar.edicoes.length) dadosBazar = await api('GET', '/api/bazar');
    const select = $('bz-rel-edicao');
    const atual = select.value;
    const ordenadas = [...dadosBazar.edicoes].sort((a, b) => b.inicio.localeCompare(a.inicio));
    select.replaceChildren(...ordenadas.map((e) => el('option', { value: e.id }, `${e.nome}${e.estado === 'aberta' ? ' (aberta)' : ''}`)));
    if (!ordenadas.length) {
      $('bz-rel-conteudo').hidden = true;
      mensagem($('bz-rel-resultado'), 'Nenhuma edição do Bazar cadastrada ainda.', false);
      return;
    }
    const escolhida = typeof preferida === 'string' ? preferida : atual;
    select.value = ordenadas.some((e) => e.id === escolhida) ? escolhida
      : (ordenadas.find((e) => e.estado === 'aberta') || ordenadas[0]).id;
    relatorioBazar = await api('GET', `/api/bazar/relatorio?edicao=${encodeURIComponent(select.value)}`);
    $('bz-rel-resultado').textContent = '';
    $('bz-rel-conteudo').hidden = false;
    renderRelatorioBazar();
  } catch (e) { mensagem($('bz-rel-resultado'), e.message, false); }
}
$('bz-rel-edicao').addEventListener('change', carregarRelatorioBazar);

function barrasBazar(alvo, linhas) {
  const max = Math.max(1, ...linhas.map((l) => l.valor));
  $(alvo).replaceChildren(...(linhas.length ? linhas.map((l) => el('div', { class: 'bz-barra' },
    el('span', {}, l.rotulo),
    el('div', { class: 'bz-trilho' }, el('i', { style: `width:${(l.valor / max) * 100}%` })),
    el('b', {}, reaisBazar(l.valor)),
    l.detalhe ? el('small', {}, l.detalhe) : null)) : [el('p', { class: 'dica' }, 'Nenhuma venda ainda.')]));
}

function tabelaBazar(alvo, cabecalho, linhas, direita = []) {
  $(alvo).replaceChildren(linhas.length ? el('table', { class: 'bz-tabela' },
    el('thead', {}, el('tr', {}, ...cabecalho.map((c, i) => el('th', { class: direita.includes(i) ? 'dir' : '' }, c)))),
    el('tbody', {}, ...linhas.map((l) => el('tr', {}, ...l.map((c, i) => el('td', { class: direita.includes(i) ? 'dir' : '' }, c))))))
    : el('p', { class: 'dica' }, 'Nada registrado.'));
}

function renderRelatorioBazar() {
  const r = relatorioBazar;
  const e = r.edicao;
  $('bz-rel-titulo').textContent = e.nome;
  $('bz-rel-periodo').textContent = `${periodoBazar(e)}${e.local ? ` · ${e.local}` : ''}`;
  const tile = (rotulo, valor, detalhe) => el('div', { class: 'bz-cartao bz-tile' }, el('span', {}, rotulo), el('strong', {}, valor), el('small', {}, detalhe));
  $('bz-rel-tiles').replaceChildren(
    tile('Arrecadado', reaisBazar(r.totalCentavos), `${r.vendas} venda${r.vendas === 1 ? '' : 's'}${r.canceladas ? ` · ${r.canceladas} cancelada${r.canceladas > 1 ? 's' : ''}` : ''}`),
    tile('Ticket médio', reaisBazar(r.ticketMedioCentavos), `${r.pecasVendidas} ${r.pecasVendidas === 1 ? 'peça vendida' : 'peças vendidas'}`),
    tile('Descontos', reaisBazar(r.descontosCentavos), 'dados nas promoções'),
    tile('Diferença de caixa', reaisBazar(r.diferencaCaixasCentavos),
      `${r.caixas.filter((c) => c.estado === 'fechado').length} de ${r.caixas.length} caixa${r.caixas.length === 1 ? '' : 's'} fechado${r.caixas.length === 1 ? '' : 's'}`));
  barrasBazar('bz-rel-formas', Object.entries(FORMAS_BAZAR).map(([f, nome]) => ({ rotulo: nome, valor: r.porForma[f] })));
  barrasBazar('bz-rel-categorias', r.porCategoria.map((c) => ({ rotulo: c.categoria, valor: c.totalCentavos, detalhe: `${c.quantidade} ${c.quantidade === 1 ? 'peça' : 'peças'}` })));
  barrasBazar('bz-rel-dias', r.porDia.map((d) => ({ rotulo: dataBazar(d.dia).slice(0, 5), valor: d.totalCentavos, detalhe: `${d.quantidade} ${d.quantidade === 1 ? 'venda' : 'vendas'}` })));
  barrasBazar('bz-rel-horas', r.porHora.map((h) => ({ rotulo: `${String(h.hora).padStart(2, '0')}h`, valor: h.totalCentavos, detalhe: `${h.quantidade} ${h.quantidade === 1 ? 'venda' : 'vendas'}` })));
  tabelaBazar('bz-rel-itens', ['Código', 'Item', 'Qtd', 'Total'],
    r.maisVendidos.map((i) => [el('span', { class: 'bz-codigo' }, i.codigo), i.nome, String(i.quantidade), reaisBazar(i.totalCentavos)]), [2, 3]);
  tabelaBazar('bz-rel-vendedores', ['Vendedor', 'Vendas', 'Total'],
    r.porVendedor.map((v) => [v.vendedor, String(v.quantidade), reaisBazar(v.totalCentavos)]), [1, 2]);
  tabelaBazar('bz-rel-caixas', ['Caixa', 'Aberto por', 'Fechado por', 'Vendido', 'Conferência'],
    r.caixas.map((c) => [c.nome, c.abertoPor, c.fechadoPor || 'ainda aberto', reaisBazar(c.totalCentavos),
      c.diferencaCentavos == null ? el('span', { class: 'bz-pill' }, 'aberto') : pillDiferenca(c.diferencaCentavos)]), [3]);
  tabelaBazar('bz-rel-promocoes', ['Promoção', 'Peças', 'Vendido', 'Desconto'],
    r.promocoes.map((x) => [x.promocao, String(x.quantidade), reaisBazar(x.totalCentavos), reaisBazar(x.descontoCentavos)]), [1, 2, 3]);
  tabelaBazar('bz-rel-baixas', ['Motivo', 'Peças', 'Valor de etiqueta'],
    r.baixas.map((b) => [b.motivo, String(b.quantidade), reaisBazar(b.totalCentavos)]), [1, 2]);
  tabelaBazar('bz-rel-comparativo', ['Edição', 'Início', 'Vendas', 'Ticket médio', 'Arrecadado'],
    r.comparativo.map((c) => [c.id === e.id ? el('b', {}, c.nome) : c.nome, dataBazar(c.inicio), String(c.vendas),
      reaisBazar(c.ticketMedioCentavos), reaisBazar(c.totalCentavos)]), [2, 3, 4]);
  $('bz-rel-rodape').textContent = `Estoque hoje: ${r.estoqueHoje.pecas} peças, ${reaisBazar(r.estoqueHoje.valorCentavos)} pelo preço de etiqueta. ` +
    `Doações recebidas para esta edição: ${r.doacoes.quantidade} (${r.doacoes.itens} itens cadastrados).`;
}

$('bz-rel-pdf').addEventListener('click', async () => {
  try { await baixarArquivo(`/api/bazar/relatorio.pdf?edicao=${encodeURIComponent($('bz-rel-edicao').value)}`, 'relatorio-bazar.pdf'); }
  catch (e) { mensagem($('bz-rel-resultado'), e.message, false); }
});
$('bz-rel-prestacao').addEventListener('click', async () => {
  try { await baixarArquivo(`/api/bazar/relatorio/prestacao.pdf?edicao=${encodeURIComponent($('bz-rel-edicao').value)}`, 'prestacao-bazar.pdf'); }
  catch (e) { mensagem($('bz-rel-resultado'), e.message, false); }
});
$('bz-rel-csv').addEventListener('click', async () => {
  try { await baixarArquivo(`/api/bazar/relatorio.csv?edicao=${encodeURIComponent($('bz-rel-edicao').value)}`, 'vendas-bazar.csv'); }
  catch (e) { mensagem($('bz-rel-resultado'), e.message, false); }
});

// ---------- Equipe (turnos de voluntários) ----------

const FUNCOES_BAZAR = ['Caixa', 'Arrumação', 'Triagem', 'Cozinha', 'Recepção', 'Montagem', 'Desmontagem'];
let pessoasBazar = null;

function edicaoEquipeBazar() {
  return dadosBazar.edicoes.find((e) => e.id === $('bz-eq-edicao').value);
}

async function carregarEquipeBazar(edicaoId) {
  try {
    if (!pessoasBazar) pessoasBazar = await api('GET', '/api/bazar/pessoas').catch(() => []);
    const select = $('bz-eq-edicao');
    const atual = edicaoId || select.value;
    const edicoes = [...dadosBazar.edicoes].sort((a, b) => b.inicio.localeCompare(a.inicio));
    select.replaceChildren(...edicoes.map((e) => el('option', { value: e.id }, `${e.nome}${e.estado === 'aberta' ? ' (aberta)' : e.estado === 'encerrada' ? ' (encerrada)' : ''}`)));
    if (!edicoes.length) { $('bz-eq-conteudo').hidden = true; mensagem($('bz-eq-resultado'), 'Crie uma edição do Bazar antes de montar a equipe.', false); return; }
    const preferida = edicoes.find((e) => e.estado === 'aberta') || [...edicoes].reverse().find((e) => e.estado === 'planejada') || edicoes[0];
    select.value = edicoes.some((e) => e.id === atual) ? atual : preferida.id;
    $('bz-eq-conteudo').hidden = false;
    $('bz-eq-resultado').textContent = '';
    renderEquipeBazar();
  } catch (e) { mensagem($('bz-eq-resultado'), e.message, false); }
}
$('bz-eq-edicao').addEventListener('change', renderEquipeBazar);

const diaSemanaBazar = (iso) => new Date(`${iso}T12:00:00`).toLocaleDateString('pt-BR', { weekday: 'long', day: '2-digit', month: '2-digit' });

function renderEquipeBazar() {
  const e = edicaoEquipeBazar();
  if (!e) return;
  const gerir = podeGerirBazar();
  const turnos = e.turnos || [];
  $('bz-eq-novo').hidden = !gerir;
  $('bz-eq-copiar').disabled = !turnos.length;
  $('bz-eq-whatsapp').hidden = !turnos.length;
  $('bz-eq-whatsapp').href = linkWhatsappTexto(textoEquipeBazar(e));
  const dias = [...new Set(turnos.map((t) => t.dia))];
  $('bz-eq-lista').replaceChildren(...(dias.length ? dias.map((dia) => el('div', { class: 'bz-cartao' },
    el('h2', {}, diaSemanaBazar(dia)),
    el('div', { class: 'bz-rolagem' }, el('table', { class: 'bz-tabela' },
      el('thead', {}, el('tr', {}, el('th', {}, 'Horário'), el('th', {}, 'Função'), el('th', {}, 'Quem'), el('th', {}))),
      el('tbody', {}, ...turnos.filter((t) => t.dia === dia).map((t) => el('tr', {},
        el('td', { class: 'bz-codigo' }, `${t.inicio}–${t.fim}`),
        el('td', {}, t.funcao),
        el('td', {}, t.pessoas.length ? t.pessoas.join(', ') : el('span', { class: 'bz-pill alerta' }, 'falta gente')),
        el('td', {}, gerir ? el('div', { class: 'bz-acoes' },
          botao('Editar', () => turnoBazar(e, t)),
          botao('Remover', () => salvarTurnosBazar(e, turnos.filter((x) => x !== t)).catch(() => {}))) : null))))))))
    : [el('p', { class: 'bz-vazio' }, gerir ? 'Nenhum turno ainda. Crie o primeiro: dia, horário, função e quem vai servir.' : 'A equipe desta edição ainda não foi montada.')]));
}

async function salvarTurnosBazar(e, turnos) {
  try {
    const salvo = await api('PUT', `/api/bazar/edicoes/${e.id}/turnos`, { turnos });
    Object.assign(e, salvo);
    renderEquipeBazar();
    if (abaAtual === 'bazarPassos') renderTrilhaBazar();
  } catch (ex) { mensagem($('bz-eq-resultado'), ex.message, false); throw ex; }
}

function turnoBazar(e, atual) {
  const turnos = e.turnos || [];
  const ultimo = turnos[turnos.length - 1];
  const inicioPadrao = ultimo && ultimo.fim < '22:00' ? ultimo.fim : '08:00';
  // Fim padrão: 5 horas depois, sem passar das 23h.
  const [h, m] = inicioPadrao.split(':').map(Number);
  const fimPadrao = `${String(Math.min(h + 5, 23)).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
  const { inputs, corpo } = formularioBazar(atual ? 'Editar turno' : 'Novo turno', [
    ['Dia', 'dia', { tipo: 'date', valor: atual?.dia || ultimo?.dia || e.inicio, obrigatorio: true }],
    ['Função', 'funcao', { valor: atual?.funcao || 'Caixa', obrigatorio: true, lista: 'bz-funcoes', maximo: 40 }],
    ['Começa', 'inicio', { tipo: 'time', valor: atual?.inicio || inicioPadrao, obrigatorio: true }],
    ['Termina', 'fim', { tipo: 'time', valor: atual?.fim || fimPadrao, obrigatorio: true }],
    ['Quem vai servir (separe por vírgula)', 'pessoas', { valor: (atual?.pessoas || []).join(', '), largo: true, maximo: 600 }],
  ], async (v) => {
    const pessoas = v.pessoas.split(',').map((x) => x.trim()).filter(Boolean);
    const novo = { id: atual?.id, dia: v.dia, inicio: v.inicio, fim: v.fim, funcao: v.funcao, pessoas };
    await salvarTurnosBazar(e, atual ? turnos.map((x) => (x === atual ? novo : x)) : [...turnos, novo]);
  }, atual ? 'Salvar' : 'Adicionar turno');
  corpo.append(el('datalist', { id: 'bz-funcoes' }, ...FUNCOES_BAZAR.map((f) => el('option', { value: f }))));
  // Escolher da lista acrescenta o nome ao campo de pessoas.
  const escolher = el('select', { 'aria-label': 'Acrescentar pessoa' }, el('option', { value: '' }, '+ Acrescentar pessoa da igreja'),
    ...(pessoasBazar || []).map((n) => el('option', { value: n }, n)));
  escolher.addEventListener('change', () => {
    if (!escolher.value) return;
    const atuais = inputs.pessoas.value.split(',').map((x) => x.trim()).filter(Boolean);
    if (!atuais.includes(escolher.value)) inputs.pessoas.value = [...atuais, escolher.value].join(', ');
    escolher.value = '';
  });
  inputs.pessoas.closest('label').after(el('label', { class: 'largo' }, escolher));
}
$('bz-eq-novo').addEventListener('click', () => { const e = edicaoEquipeBazar(); if (e) turnoBazar(e, null); });

/** Texto da escala para o WhatsApp. Sem links (os avisos aos membros levam só o da Minha Escala). */
function textoEquipeBazar(e) {
  const turnos = e.turnos || [];
  const linhas = [`*Escala do ${e.nome}*`];
  if (e.local) linhas.push(e.local);
  for (const dia of [...new Set(turnos.map((t) => t.dia))]) {
    const nome = diaSemanaBazar(dia);
    linhas.push('', `*${nome.charAt(0).toUpperCase()}${nome.slice(1)}*`);
    for (const t of turnos.filter((x) => x.dia === dia)) linhas.push(`${t.inicio}–${t.fim} · ${t.funcao}: ${t.pessoas.join(', ') || 'falta gente'}`);
  }
  linhas.push('', 'Obrigado por servir! Se não puder ir, avise a coordenação do Bazar.');
  return linhas.join('\n');
}
$('bz-eq-copiar').addEventListener('click', async () => {
  const e = edicaoEquipeBazar();
  try { await navigator.clipboard.writeText(textoEquipeBazar(e)); mensagem($('bz-eq-resultado'), 'Texto da escala copiado.'); }
  catch (ex) { mensagem($('bz-eq-resultado'), 'Não foi possível copiar. Use o botão do WhatsApp.', false); }
});

// ---------- Resumo da edição ----------

const ROTULOS_ATENCAO = { estoque: 'Estoque', etiquetas: 'Etiquetas', doacoes: 'Doações', caixa: 'Caixa', equipe: 'Equipe', promocao: 'Promoção' };
// Para onde cada aviso leva: um passo da edição ou, no caso do estoque, a página do estoque geral.
const ACOES_ATENCAO = { estoque: 'aba:bazar', etiquetas: 'etiquetas', doacoes: 'doacoes', caixa: 'fechar', equipe: 'equipe', promocao: 'preparar' };

async function carregarResumoBazar() {
  try {
    renderResumoBazar(await api('GET', '/api/bazar/resumo'));
    $('bz-res-resultado').textContent = '';
  } catch (e) { mensagem($('bz-res-resultado'), e.message, false); }
}

function renderResumoBazar(r) {
  const e = r.edicao;

  const tile = (rotulo, valor, detalhe) => el('div', { class: 'bz-cartao bz-tile' }, el('span', {}, rotulo), el('strong', {}, valor), el('small', {}, detalhe));
  const v = r.vendasHoje;
  const tiles = [];
  if (v) {
    tiles.push(tile('Vendido hoje', reaisBazar(v.totalCentavos), `${v.vendas} ${v.vendas === 1 ? 'venda' : 'vendas'} · ${v.pecas} ${v.pecas === 1 ? 'peça' : 'peças'}`));
    tiles.push(tile('Ticket médio', reaisBazar(v.ticketMedioCentavos), 'por venda, hoje'));
  }
  tiles.push(tile('Itens no estoque', String(r.estoque.pecas),
    `${r.estoque.categorias} ${r.estoque.categorias === 1 ? 'categoria' : 'categorias'}`));
  tiles.push(tile('Doações na edição', String(r.doacoes.quantidade), `${r.doacoes.itens} ${r.doacoes.itens === 1 ? 'item cadastrado' : 'itens cadastrados'}`));
  $('bz-res-tiles').replaceChildren(...tiles);

  // Vendas por hora: só para quem cuida do caixa ou vê relatórios.
  $('bz-res-horas-cartao').hidden = !v;
  if (v) {
    barrasBazar('bz-res-horas', v.porHora.map((h) => ({ rotulo: `${String(h.hora).padStart(2, '0')}h`, valor: h.totalCentavos,
      detalhe: `${h.quantidade} ${h.quantidade === 1 ? 'venda' : 'vendas'}` })));
    if (v.caixasAbertos.length) {
      $('bz-res-horas').append(el('p', { class: 'dica' }, 'Caixas abertos: ' + v.caixasAbertos.map((c) =>
        `${c.nome} (${c.abertoPor}, desde ${horaBazar(c.abertoEm)}, ${reaisBazar(c.totalCentavos)})`).join('; ') + '.'));
    }
  }

  $('bz-res-atencao').replaceChildren(...(r.atencao.length ? r.atencao.map((a) => {
    const destino = ACOES_ATENCAO[a.tipo];
    const ir = !destino ? null : destino.startsWith('aba:') ? () => mostrarAba(destino.slice(4)) : () => irPassoBazar(destino);
    return el('div', {},
      el('span', {}, a.texto),
      ir ? el('button', { type: 'button', class: `bz-pill ${a.nivel}`, onclick: ir, title: 'Abrir' }, ROTULOS_ATENCAO[a.tipo] || a.tipo)
        : el('span', { class: `bz-pill ${a.nivel}` }, ROTULOS_ATENCAO[a.tipo] || a.tipo));
  }) : [el('p', { class: 'bz-vazio' }, 'Tudo em ordem.')]));

  const turnos = r.equipeHoje;
  $('bz-res-equipe').replaceChildren(turnos.length ? el('table', { class: 'bz-tabela' },
    el('thead', {}, el('tr', {}, el('th', {}, 'Horário'), el('th', {}, 'Função'), el('th', {}, 'Pessoas'), el('th', { class: 'dir' }, 'Vendas'))),
    el('tbody', {}, ...turnos.map((t) => el('tr', { class: t.agora ? 'bz-agora' : '' },
      el('td', {}, `${t.inicio}–${t.fim}`, t.agora ? el('small', {}, 'agora') : null),
      el('td', {}, t.funcao),
      el('td', {}, t.pessoas.length ? t.pessoas.join(', ') : el('span', { class: 'bz-pill alerta' }, 'ninguém escalado')),
      el('td', { class: 'dir' }, String(t.vendas))))))
    : el('p', { class: 'bz-vazio' }, e ? 'Nenhum turno marcado para hoje.' : 'Sem edição.'));
}

$('bz-res-caixa').addEventListener('click', () => mostrarAba('bazarCaixa'));

// ---------- Passo a passo da edição ----------
// Uma página por edição com os 8 passos do trabalho, do preparo à prestação de contas.
// Nenhum passo trava o seguinte; a situação de cada um sai dos dados, ninguém marca à mão.

const PASSOS_BAZAR = [
  { id: 'preparar', nome: 'Preparar', texto: 'Nome, datas, horário, local, a parte que fica para o caixa do Bazar e quem assina a prestação de contas.' },
  { id: 'doacoes', nome: 'Doações e peças', texto: 'Registre quem doou e cadastre as peças na triagem. O formulário continua aberto e o código da etiqueta sai sozinho.' },
  { id: 'etiquetas', nome: 'Etiquetas', texto: 'PDF em folha A4 comum, 24 etiquetas por folha, com QR, nome e preço. Depois de imprimir, confirme para tirar as peças da fila.' },
  { id: 'equipe', nome: 'Equipe', texto: 'Os turnos de voluntários: quem fica no caixa, na arrumação e na triagem. O texto pronto vai para o grupo.' },
  { id: 'abrir', nome: 'Abrir o bazar', texto: 'No dia, abra a edição e o caixa com o troco contado. A vitrine passa a dizer "Acontecendo agora".' },
  { id: 'vender', nome: 'Vender', texto: 'As vendas acontecem no PDV do celular. Aqui fica o acompanhamento do dia.' },
  { id: 'fechar', nome: 'Fechar', texto: 'Conte as cédulas de cada caixa e encerre a edição. O que sobrou continua no estoque para a próxima.' },
  { id: 'contas', nome: 'Prestar contas', texto: 'O relatório da edição e o PDF da prestação de contas para os pastores e a liderança assinarem.' },
];
const ROTULO_SITUACAO_PASSO = { feito: ['ok', 'feito'], anda: ['aviso', 'em andamento'], falta: ['', 'a fazer'], pronto: ['primaria', 'pronto'], espera: ['', 'mais tarde'] };

// Edição simplificada: só o básico. Os ids começam com "s-" para casar com os blocos do painel.
const PASSOS_SIMPLES_BAZAR = [
  { id: 's-vendas', nome: 'Lançar vendas', texto: 'Some o que foi vendido no dia e informe quanto entrou em dinheiro, PIX e cartão. Pode lançar de manhã, à noite ou no fim do bazar.' },
  { id: 's-despesas', nome: 'Despesas', texto: 'Dinheiro que saiu da gaveta para pagar algo na hora, como gás ou gelo. Entra no balanço como despesa e diminui o dinheiro esperado no fechamento.' },
  { id: 's-fechar', nome: 'Fechar o caixa', texto: 'Conte as cédulas e moedas da gaveta. O sistema compara com o esperado: troco inicial, mais o dinheiro das vendas, menos as despesas.' },
  { id: 's-balanco', nome: 'Balanço', texto: 'O que a edição arrecadou, gastou e quanto sobra. A parte do Bazar vai para o caixa próprio, e a prestação de contas sai em PDF.' },
];
const passosDaEdicaoBazar = (e) => (e?.modo === 'simples' ? PASSOS_SIMPLES_BAZAR : PASSOS_BAZAR);

let passoBazar = null;      // passo aberto; null = o que a situação sugere
let edicaoPassosId = '';    // edição mostrada no Passo a passo

/** "2026-12-13" → "13/12". */
const diaMesBazar = (iso) => `${iso.slice(8, 10)}/${iso.slice(5, 7)}`;
const pluralBazar = (n, um, varios) => `${n} ${n === 1 ? um : varios}`;

/** Aberta primeiro, depois as planejadas (a mais próxima antes) e as encerradas (a mais recente antes). */
function ordenarEdicoesBazar(edicoes) {
  const ordem = { aberta: 0, planejada: 1, encerrada: 2 };
  return [...edicoes].sort((a, b) => ordem[a.estado] - ordem[b.estado] ||
    (a.estado === 'encerrada' ? b.inicio.localeCompare(a.inicio) : a.inicio.localeCompare(b.inicio)));
}

/** Situação de cada passo: { id: { st, resumo, falta: [[cumprido, texto]] } }. Função pura. */
function situacaoPassosBazar(e, dados, hoje) {
  const r = {};
  const n = pluralBazar;
  const itens = dados.itens.filter((i) => i.quantidade > 0);
  const pecas = itens.reduce((s, i) => s + i.quantidade, 0);
  const doacoes = dados.doacoes;
  const semAgradecer = doacoes.filter((d) => !d.agradecido).length;
  if (!e) {
    r.preparar = { st: 'falta', resumo: 'Crie a edição', falta: [[false, 'Criar a edição, com datas, horário e local']] };
  } else {
    const ass = e.assinaturas || {};
    const assinaturas = ['pastor1', 'pastor2', 'lider1', 'lider2'].filter((k) => ass[k]).length;
    const falta = [[true, `Datas: ${periodoBazar(e)}`], [!!(e.horario && e.local), 'Horário e local'],
      [assinaturas === 4, assinaturas === 4 ? 'Quem assina a prestação de contas' : `Quem assina a prestação de contas (${assinaturas} de 4 nomes)`]];
    r.preparar = { st: falta.every((f) => f[0]) ? 'feito' : 'anda', resumo: e.inicio === e.fim ? diaMesBazar(e.inicio) : `${diaMesBazar(e.inicio)} a ${diaMesBazar(e.fim)}`, falta };
  }
  {
    const falta = [[doacoes.length > 0, doacoes.length ? n(doacoes.length, 'doação registrada', 'doações registradas') : 'Nenhuma doação registrada'],
      [pecas > 0, pecas ? n(pecas, 'peça no estoque', 'peças no estoque') : 'Nenhuma peça no estoque'],
      [semAgradecer === 0, semAgradecer ? `${n(semAgradecer, 'doação espera', 'doações esperam')} o agradecimento` : 'Doadores agradecidos']];
    const st = !doacoes.length && !pecas ? 'falta' : falta.every((f) => f[0]) ? 'feito' : 'anda';
    r.doacoes = { st, resumo: `${n(doacoes.length, 'doação', 'doações')} · ${n(pecas, 'peça', 'peças')}`, falta };
  }
  {
    const sem = itens.filter((i) => !i.etiquetaImpressa).length;
    const com = itens.length - sem;
    r.etiquetas = !itens.length ? { st: 'falta', resumo: 'Nenhuma peça ainda', falta: [[false, 'Cadastrar as peças antes']] }
      : { st: !sem ? 'feito' : com ? 'anda' : 'falta', resumo: sem ? `${n(sem, 'peça', 'peças')} sem etiqueta` : 'Todas etiquetadas',
        falta: [[com > 0, n(com, 'peça etiquetada', 'peças etiquetadas')], [!sem, sem ? `${n(sem, 'peça', 'peças')} sem etiqueta` : 'Nenhuma peça na fila']] };
  }
  const turnos = e?.turnos || [];
  const vazios = turnos.filter((t) => !t.pessoas.length).length;
  r.equipe = !turnos.length ? { st: 'falta', resumo: 'Nenhum turno', falta: [[false, 'Criar os turnos de cada dia']] }
    : { st: vazios ? 'anda' : 'feito', resumo: `${n(turnos.length, 'turno', 'turnos')}${vazios ? ` · ${vazios} sem ninguém` : ''}`,
      falta: [[true, n(turnos.length, 'turno criado', 'turnos criados')], [!vazios, vazios ? `${n(vazios, 'turno', 'turnos')} sem ninguém` : 'Todos os turnos com gente']] };
  const caixas = (dados.caixas || []).filter((c) => e && c.edicaoId === e.id);
  const abertos = caixas.filter((c) => c.estado === 'aberto').length;
  const aberta = e?.estado === 'aberta', encerrada = e?.estado === 'encerrada';
  {
    const falta = [[aberta || encerrada, 'Abrir a edição'], [caixas.length > 0, 'Abrir o caixa com o troco contado']];
    const feitos = falta.filter((f) => f[0]).length;
    r.abrir = { st: feitos === 2 ? 'feito' : feitos ? 'anda' : e && hoje < e.inicio ? 'espera' : 'falta',
      resumo: !e ? 'Depois de preparar' : e.estado === 'planejada' ? `Começa em ${diaMesBazar(e.inicio)}` : 'Edição aberta', falta };
  }
  r.vender = encerrada ? { st: 'feito', resumo: 'Edição encerrada', falta: [[true, 'Vendas encerradas']] }
    : aberta ? { st: abertos ? 'anda' : 'falta', resumo: abertos ? n(abertos, 'caixa aberto', 'caixas abertos') : 'Nenhum caixa aberto', falta: [[abertos > 0, 'Caixa aberto para vender']] }
      : { st: 'espera', resumo: 'Quando a edição abrir', falta: [[false, 'Abrir a edição e o caixa']] };
  {
    const falta = [[caixas.length > 0 && !abertos, abertos ? n(abertos, 'caixa ainda aberto', 'caixas ainda abertos') : 'Caixas fechados e conferidos'],
      [encerrada, 'Encerrar a edição']];
    r.fechar = { st: encerrada && !abertos ? 'feito' : encerrada || caixas.some((c) => c.estado === 'fechado') ? 'anda' : aberta ? 'falta' : 'espera',
      resumo: encerrada ? (abertos ? 'Falta fechar caixa' : 'Edição encerrada') : aberta ? 'Depois do último dia' : 'Quando a edição abrir', falta };
  }
  r.contas = encerrada ? { st: 'pronto', resumo: 'Pronto para gerar', falta: [[true, 'Edição encerrada'], [false, 'Gerar o PDF e colher as assinaturas']] }
    : { st: 'espera', resumo: 'Depois de fechar', falta: [[false, 'Encerrar a edição antes']] };
  return r;
}

/** Situação dos 4 passos da edição simplificada, a partir do caixa dela. Função pura. */
function situacaoSimplesBazar(e, dados) {
  const caixa = (dados.caixas || []).find((c) => c.edicaoId === e.id);
  const total = caixa?.resumo?.totalCentavos || 0;
  const vales = (caixa?.movimentos || []).filter((m) => m.tipo === 'vale' && !m.anulado);
  const fechado = caixa?.estado === 'fechado';
  const n = pluralBazar;
  const dif = caixa?.fechamento?.diferencaCentavos;
  return {
    's-vendas': { st: fechado ? 'feito' : total ? 'anda' : 'falta', resumo: total ? `${reaisBazar(total)} lançados` : 'Nada lançado',
      falta: [[total > 0, total ? `${reaisBazar(total)} lançados` : 'Lançar o total de cada dia'], [fechado, fechado ? 'Caixa fechado: vendas travadas' : 'Os dias entram até o caixa fechar']] },
    's-despesas': { st: fechado ? 'feito' : vales.length ? 'anda' : 'espera', resumo: vales.length ? n(vales.length, 'despesa', 'despesas') : 'Se houver',
      falta: [[vales.length > 0, vales.length ? n(vales.length, 'despesa registrada', 'despesas registradas') : 'Nenhuma despesa (se não houve, é só seguir)']] },
    's-fechar': { st: fechado ? 'feito' : caixa ? 'falta' : 'espera', resumo: fechado ? (dif ? `Diferença ${reaisBazar(dif)}` : 'Conferiu') : 'Caixa aberto',
      falta: [[fechado, fechado ? 'Caixa fechado e conferido' : 'Contar a gaveta e fechar o caixa']] },
    's-balanco': { st: fechado ? 'pronto' : total ? 'anda' : 'espera', resumo: fechado ? 'Final' : total ? 'Parcial' : 'Depois das vendas',
      falta: [[fechado, fechado ? 'Pronto para a prestação de contas' : 'Feche o caixa para o balanço final']] },
  };
}

/** Passo que a página abre sozinha: o que importa agora. Função pura. */
function passoSugeridoBazar(e, situacao, hoje) {
  if (e?.modo === 'simples') return e.estado === 'encerrada' ? 's-balanco' : 's-vendas';
  if (!e) return 'preparar';
  if (e.estado === 'encerrada') return situacao.fechar.st === 'feito' ? 'contas' : 'fechar';
  if (e.estado === 'aberta') {
    if (hoje > e.fim) return 'fechar';
    return situacao.abrir.st === 'feito' ? 'vender' : 'abrir';
  }
  return ['preparar', 'doacoes', 'etiquetas', 'equipe'].find((id) => situacao[id].st !== 'feito') || 'abrir';
}

function edicaoPassosBazar() { return dadosBazar.edicoes.find((e) => e.id === edicaoPassosId); }

// Pedaços de outras páginas (cadastro rápido, caixas abertos, relatório) que o Passo a passo usa emprestados.
const casasBlocosBazar = new Map();
function emprestarBlocoBazar(bloco, vaga) {
  const b = $(bloco);
  if (!casasBlocosBazar.has(bloco)) { const marca = document.createComment(bloco); b.before(marca); casasBlocosBazar.set(bloco, marca); }
  if (b.parentNode !== $(vaga)) $(vaga).append(b);
}
function devolverBlocosBazar() {
  for (const [bloco, marca] of casasBlocosBazar) if (marca.nextSibling !== $(bloco)) marca.after($(bloco));
}

function irPassoBazar(id) {
  passoBazar = id;
  renderPassosBazar();
  $('bz-passo').scrollIntoView({ behavior: 'smooth', block: 'start' });
}

/** Cabeçalho, trilha e o topo do passo (sem recarregar o corpo). */
function renderTrilhaBazar() {
  const ordenadas = ordenarEdicoesBazar(dadosBazar.edicoes);
  if (!ordenadas.some((e) => e.id === edicaoPassosId)) edicaoPassosId = ordenadas[0]?.id || '';
  const select = $('bz-p-edicao');
  select.replaceChildren(...ordenadas.map((e) => el('option', { value: e.id },
    `${e.nome}${e.estado === 'aberta' ? ' (aberta)' : e.estado === 'encerrada' ? ' (encerrada)' : ''}`)));
  select.value = edicaoPassosId;
  select.closest('label').hidden = ordenadas.length < 2;
  const e = edicaoPassosBazar();
  const hoje = diaIso(new Date());
  $('bz-p-estado').textContent = !e ? '' : e.modo === 'simples' ? { aberta: 'Edição simplificada aberta', encerrada: 'Edição simplificada encerrada', planejada: 'Edição simplificada' }[e.estado]
    : { aberta: 'Edição aberta', planejada: 'Próxima edição', encerrada: 'Edição encerrada' }[e.estado];
  $('bz-p-titulo').textContent = e ? e.nome : 'Bazar';
  $('bz-p-sub').textContent = e ? [periodoBazar(e), e.horario, e.local].filter(Boolean).join(' · ')
    : 'Nenhuma edição ainda. Comece pelo primeiro passo.';

  const simples = e?.modo === 'simples';
  const passos = passosDaEdicaoBazar(e);
  const situacao = simples ? situacaoSimplesBazar(e, dadosBazar) : situacaoPassosBazar(e, dadosBazar, hoje);
  if (!passoBazar || !passos.some((p) => p.id === passoBazar)) passoBazar = passoSugeridoBazar(e, situacao, hoje);
  const indice = passos.findIndex((p) => p.id === passoBazar);
  $('bz-trilha').classList.toggle('simples', simples);
  $('bz-fases').hidden = simples;
  $('bz-p-promover').hidden = !simples || !podeGerirBazar();
  $('bz-passo-corpo').hidden = false;
  $('bz-trilha').replaceChildren(...passos.map((p, i) => {
    const s = situacao[p.id];
    const b = el('button', { type: 'button', class: `bz-pa ${s.st}${i === indice ? ' atual' : ''}`, 'aria-current': i === indice ? 'step' : null },
      el('span', { class: 'bz-bola', 'aria-hidden': 'true' }, s.st === 'feito' ? '✓' : String(i + 1)),
      el('span', { class: 'bz-pa-nome' }, p.nome),
      el('span', { class: 'bz-pa-st' }, s.resumo));
    b.addEventListener('click', () => irPassoBazar(p.id));
    return el('li', {}, b);
  }));

  const p = passos[indice], s = situacao[p.id];
  const [classe, rotulo] = ROTULO_SITUACAO_PASSO[s.st];
  $('bz-passo-titulo').textContent = `${indice + 1}. ${p.nome}`;
  $('bz-passo-texto').textContent = p.texto;
  $('bz-passo-pill').replaceChildren(el('span', { class: `bz-pill ${classe}` }, rotulo));
  $('bz-passo-falta').replaceChildren(...s.falta.map(([ok, texto]) => el('li', { class: ok ? 'ok' : '' },
    el('span', { class: 'bz-chk', 'aria-hidden': 'true' }, ok ? '✓' : ''), el('span', {}, texto))));
  const anterior = passos[indice - 1], proximo = passos[indice + 1];
  $('bz-passo-voltar').hidden = !anterior;
  $('bz-passo-voltar').textContent = anterior ? `← ${anterior.nome}` : '';
  $('bz-passo-proximo').hidden = !proximo;
  $('bz-passo-proximo').textContent = proximo ? `Próximo: ${proximo.nome} →` : '';
  return { e, p };
}

function renderPassosBazar() {
  devolverBlocosBazar();
  const { e, p } = renderTrilhaBazar();
  document.querySelectorAll('#bz-passo-corpo [data-corpo]').forEach((c) => (c.hidden = c.dataset.corpo !== p.id));
  $('bz-passo-resultado').textContent = '';
  if (e?.modo === 'simples') { renderPassoSimplesBazar(e, p); return; }
  const gerir = podeGerirBazar();
  const acoes = [];
  const aviso = (texto) => acoes.push(el('p', { class: 'dica' }, texto));
  const vitrine = () => el('a', { class: 'botao secundario pequeno', href: '/bazar', target: '_blank', rel: 'noopener' }, 'Ver a vitrine');

  if (p.id === 'preparar') {
    if (!e) {
      if (gerir) acoes.push(botao('Criar a edição', () => formEdicaoBazar(null), 'pequeno'));
      else aviso('A coordenação do Bazar cria a edição.');
    } else {
      if (gerir) acoes.push(botao('Editar os dados', () => formEdicaoBazar(e), 'pequeno'));
      if (gerir && e.estado !== 'encerrada') acoes.push(botao('Promoções', () => promocoesBazar(e)));
      acoes.push(vitrine());
      const ass = e.assinaturas || {};
      const linha = (rotulo, valor) => [el('dt', {}, rotulo), el('dd', {}, valor || '—')];
      $('bz-p-dados').replaceChildren(
        ...linha('Datas', periodoBazar(e)), ...linha('Horário', e.horario), ...linha('Local', e.local),
        ...linha('Parte do Bazar', `${e.partePercentual ?? 10}% ${e.parteBase === 'lucro' ? 'do lucro líquido' : 'do faturamento'}`),
        ...linha('Divulgação', [e.mostrarNoSite === false ? 'fora do site' : 'no site /bazar', e.mostrarNaTv === false ? 'fora da TV' : 'na TV'].join(' · ')),
        ...linha('Promoções', (e.promocoes || []).map((x) => x.nome).join(', ') || 'nenhuma'),
        ...linha('Assinaturas', [ass.pastor1, ass.pastor2, ass.lider1, ass.lider2].filter(Boolean).join(', ')));
    }
    $('bz-p-dados').hidden = !e;
  } else if (p.id === 'doacoes') {
    emprestarBlocoBazar('bz-bloco-cadastro', 'bz-vaga-cadastro');
  } else if (p.id === 'equipe') {
    if (e) carregarEquipeBazar(e.id); else aviso('Crie a edição antes de montar a equipe.');
    $('bz-eq-conteudo').hidden = !e;
  } else if (p.id === 'abrir') {
    if (!e) aviso('Crie a edição primeiro.');
    else if (e.estado === 'planejada') {
      if (gerir) {
        acoes.push(botao('Abrir a edição', () => {
          if (confirm(`Abrir ${e.nome}? A vitrine passa a dizer "Acontecendo agora" e o PDV libera as vendas.`)) estadoPassoBazar(e, 'aberta');
        }, 'pequeno'));
      } else aviso('A coordenação do Bazar abre a edição no dia.');
    } else if (e.estado === 'aberta') {
      if (pode('bazarCaixa')) acoes.push(botao('+ Abrir caixa', abrirCaixaFormBazar, 'pequeno'));
      else aviso('Quem cuida do caixa abre o caixa com o troco.');
    } else aviso('Esta edição já foi encerrada.');
    acoes.push(vitrine());
  } else if (p.id === 'vender') {
    $('bz-passo-corpo').querySelector('[data-corpo="vender"]').hidden = e?.estado !== 'aberta';
    if (e?.estado === 'aberta') carregarResumoBazar();
    else aviso(e?.estado === 'encerrada' ? 'A edição está encerrada. O resultado fica em Prestar contas.' : 'O acompanhamento aparece quando a edição abrir.');
  } else if (p.id === 'fechar') {
    if (pode('bazarCaixa') && e && e.estado !== 'planejada') emprestarBlocoBazar('bz-bloco-caixas', 'bz-vaga-caixas');
    if (e?.estado === 'aberta' && gerir) {
      acoes.push(botao('Encerrar a edição', () => {
        const abertos = (dadosBazar.caixas || []).filter((c) => c.edicaoId === e.id && c.estado === 'aberto').length;
        const aviso = abertos ? ` Ainda há ${pluralBazar(abertos, 'caixa aberto', 'caixas abertos')}.` : '';
        if (confirm(`Encerrar ${e.nome}?${aviso} O que sobrou continua no estoque para a próxima edição.`)) estadoPassoBazar(e, 'encerrada');
      }, 'pequeno'));
      acoes.push(botao('Promoção de última hora', () => promocoesBazar(e)));
    }
    if (e?.estado === 'encerrada' && gerir) acoes.push(botao('Reabrir a edição', () => estadoPassoBazar(e, 'aberta')));
    if (!e || e.estado === 'planejada') aviso('Disponível depois que a edição abrir.');
    else if (!pode('bazarCaixa')) aviso('Os caixas são fechados por quem cuida do caixa.');
  } else if (p.id === 'contas') {
    if (!e) aviso('Crie a edição primeiro.');
    else if (pode('bazarRelatorios')) {
      const baixar = (caminho, nome) => async () => {
        try { await baixarArquivo(`${caminho}?edicao=${encodeURIComponent(e.id)}`, nome); }
        catch (ex) { mensagem($('bz-passo-resultado'), ex.message, false); }
      };
      acoes.push(botao('Prestação de contas (PDF)', baixar('/api/bazar/relatorio/prestacao.pdf', 'prestacao-bazar.pdf'), 'pequeno'),
        botao('Relatório (PDF)', baixar('/api/bazar/relatorio.pdf', 'relatorio-bazar.pdf')),
        botao('Planilha (CSV)', baixar('/api/bazar/relatorio.csv', 'vendas-bazar.csv')));
      if (pode('bazarCaixa')) acoes.push(botao('Caixa próprio do Bazar', () => mostrarAba('bazarCaixa')));
      emprestarBlocoBazar('bz-bloco-relatorio', 'bz-vaga-relatorio');
      carregarRelatorioBazar(e.id);
    } else aviso('O relatório e a prestação de contas ficam com quem tem acesso aos relatórios do Bazar.');
  }
  $('bz-passo-acoes').replaceChildren(...acoes);
  $('bz-passo-acoes').hidden = !acoes.length;
}

async function estadoPassoBazar(e, estado) {
  try { await api('PUT', `/api/bazar/edicoes/${e.id}`, { estado }); passoBazar = null; await carregarBazar(); }
  catch (ex) { mensagem($('bz-passo-resultado'), ex.message, false); }
}

$('bz-p-edicao').addEventListener('change', () => { edicaoPassosId = $('bz-p-edicao').value; passoBazar = null; renderPassosBazar(); });
$('bz-p-nova').addEventListener('click', () => formEdicaoBazar(null));
$('bz-passo-voltar').addEventListener('click', () => {
  const passos = passosDaEdicaoBazar(edicaoPassosBazar());
  const i = passos.findIndex((p) => p.id === passoBazar);
  if (i > 0) irPassoBazar(passos[i - 1].id);
});
$('bz-passo-proximo').addEventListener('click', () => {
  const passos = passosDaEdicaoBazar(edicaoPassosBazar());
  const i = passos.findIndex((p) => p.id === passoBazar);
  if (i < passos.length - 1) irPassoBazar(passos[i + 1].id);
});
$('bz-p-promover').addEventListener('click', () => { const e = edicaoPassosBazar(); if (e) promoverEdicaoBazar(e); });

// ---------- Passo a passo da edição simplificada ----------

let simplesBazar = null; // { caixa, detalhe, prestacao } da edição mostrada

const caixaSimplesBazar = (e) => (dadosBazar.caixas || []).find((c) => c.edicaoId === e.id);
const diaSemanaCurtoBazar = (iso) => new Date(`${iso}T12:00:00`).toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' });
/** "" → 0; "15,50" → 1550; texto que não é valor → null. */
const valorOuZeroBazar = (texto) => (texto.trim() === '' ? 0 : centavosBazar(texto));

function tileBazar(rotulo, valor, detalhe) {
  return el('div', { class: 'bz-cartao bz-tile' }, el('span', {}, rotulo), el('strong', {}, valor), el('small', {}, detalhe || ''));
}

function renderPassoSimplesBazar(e, p) {
  const caixa = caixaSimplesBazar(e);
  const acoes = $('bz-passo-acoes');
  acoes.replaceChildren(); acoes.hidden = true;
  if (!pode('bazarCaixa')) {
    $('bz-passo-corpo').hidden = true;
    $('bz-passo-resultado').textContent = 'Os totais, as despesas e o balanço ficam com quem cuida do caixa do Bazar.';
    return;
  }
  if (!caixa) {
    $('bz-passo-corpo').hidden = true;
    mensagem($('bz-passo-resultado'), 'Esta edição não tem caixa. Fale com a administração.', false);
    return;
  }
  if (p.id === 's-vendas') carregarVendasSimplesBazar(e, caixa);
  else if (p.id === 's-despesas') renderDespesasSimplesBazar(e, caixa);
  else if (p.id === 's-fechar') renderFecharSimplesBazar(e, caixa);
  else carregarBalancoSimplesBazar(e, caixa);
}

async function carregarVendasSimplesBazar(e, caixa) {
  const fechado = caixa.estado === 'fechado';
  $('bzs-form').hidden = fechado;
  $('bzs-travado').hidden = !fechado;
  const dia = $('bzs-dia');
  dia.min = e.inicio; dia.max = e.fim;
  if (!dia.value || dia.value < e.inicio || dia.value > e.fim) {
    const hoje = diaIso(new Date());
    dia.value = hoje < e.inicio ? e.inicio : hoje > e.fim ? e.fim : hoje;
  }
  let d;
  try { d = await api('GET', `/api/bazar/caixas/${caixa.id}`); }
  catch (ex) { mensagem($('bzs-resultado'), ex.message, false); return; }
  if (passoBazar !== 's-vendas') return; // trocou de passo enquanto carregava
  const r = d.resumo;
  $('bzs-tiles').replaceChildren(
    tileBazar('Total vendido', reaisBazar(r.totalCentavos), `${pluralBazar(d.lancamentos.filter((l) => !l.anulado).length, 'dia lançado', 'dias lançados')}`),
    tileBazar('Dinheiro', reaisBazar(r.porForma.dinheiro)), tileBazar('PIX', reaisBazar(r.porForma.pix)), tileBazar('Cartão', reaisBazar(r.porForma.cartao)));
  const lista = d.lancamentos;
  $('bzs-lista').replaceChildren(...(lista.length ? lista.map((l) => {
    const acoesLinha = el('div', { class: 'bz-acoes' });
    if (l.anulado) acoesLinha.append(el('span', { class: 'bz-pill' }, 'anulado'));
    else if (!fechado) acoesLinha.append(botao('Anular', () => {
      const motivo = el('input', { maxlength: 200, placeholder: 'Motivo (ex.: valor errado)', 'aria-label': 'Motivo da anulação' });
      acoesLinha.replaceChildren(motivo, botao('Confirmar', async () => {
        try {
          await api('POST', `/api/bazar/caixas/${caixa.id}/lancamentos/${l.id}/anular`, { motivo: motivo.value.trim() });
          mensagem($('bzs-resultado'), 'Lançamento anulado. Ele continua no histórico, com o motivo.');
          await carregarBazar();
        } catch (ex) { mensagem($('bzs-resultado'), ex.message, false); }
      }, 'pequeno'));
      motivo.focus();
    }));
    return el('tr', { class: l.anulado ? 'bz-anulado' : '' },
      el('td', {}, diaSemanaCurtoBazar(l.dia), l.observacao ? el('small', {}, l.observacao) : null,
        l.anulado ? el('small', {}, `Anulado por ${l.anuladoPor}: ${l.motivoAnulacao}`) : null),
      el('td', { class: 'dir' }, reaisBazar(l.porForma.dinheiro)), el('td', { class: 'dir' }, reaisBazar(l.porForma.pix)),
      el('td', { class: 'dir' }, reaisBazar(l.porForma.cartao)), el('td', { class: 'dir' }, el('b', {}, reaisBazar(l.totalCentavos))),
      el('td', {}, l.por), el('td', {}, acoesLinha));
  }) : [el('tr', {}, el('td', { colspan: '7', class: 'bz-vazio' }, fechado ? 'Nenhuma venda foi lançada.' : 'Nada lançado ainda. Informe os totais do primeiro dia acima.'))]));
}

$('bzs-form').addEventListener('submit', async (ev) => {
  ev.preventDefault();
  const e = edicaoPassosBazar(), caixa = e && caixaSimplesBazar(e);
  if (!caixa) return;
  const valores = { dinheiro: $('bzs-dinheiro').value, pix: $('bzs-pix').value, cartao: $('bzs-cartao').value };
  const corpo = { dia: $('bzs-dia').value, observacao: $('bzs-obs').value.trim() };
  for (const [forma, texto] of Object.entries(valores)) {
    const c = valorOuZeroBazar(texto);
    if (c == null) { mensagem($('bzs-resultado'), `${FORMAS_BAZAR[forma]}: valor inválido. Use números como 150,00.`, false); $(`bzs-${forma}`).focus(); return; }
    corpo[forma] = c;
  }
  try {
    const l = await api('POST', `/api/bazar/caixas/${caixa.id}/lancamentos`, corpo);
    for (const id of ['bzs-dinheiro', 'bzs-pix', 'bzs-cartao', 'bzs-obs']) $(id).value = '';
    mensagem($('bzs-resultado'), `Lançado: ${reaisBazar(l.totalCentavos)} em ${diaSemanaCurtoBazar(l.dia)}.`);
    $('bzs-dinheiro').focus();
    await carregarBazar();
  } catch (ex) { mensagem($('bzs-resultado'), ex.message, false); }
});

function renderDespesasSimplesBazar(e, caixa) {
  const vales = (caixa.movimentos || []).filter((m) => m.tipo === 'vale');
  const fechado = caixa.estado === 'fechado';
  $('bzs-vale').hidden = fechado;
  $('bzs-vale').onclick = () => valeCaixaBazar(caixa);
  const erro = el('p', { class: 'erro', role: 'alert' });
  $('bzs-vales').replaceChildren(
    vales.length ? tabelaValesBazar(caixa, vales, caixa.estado, erro, carregarBazar) : el('p', { class: 'bz-vazio' }, 'Nenhuma despesa registrada. Se não houve, é só seguir para o fechamento.'),
    erro,
    el('p', { class: 'dica' }, `Na gaveta deveria haver ${reaisBazar(caixa.resumo.dinheiroEsperadoCentavos)} em dinheiro${fechado ? ' no fechamento' : ''}.`));
}

function renderFecharSimplesBazar(e, caixa) {
  const alvo = $('bzs-fechar');
  const f = caixa.fechamento;
  if (f) {
    alvo.replaceChildren(
      el('p', {}, `Fechado ${dataHoraBazar(f.em)} por ${f.por}. Esperado ${reaisBazar(f.esperadoCentavos)}, contado ${reaisBazar(f.contadoCentavos)} `, pillDiferenca(f.diferencaCentavos)),
      el('p', { class: 'dica' }, Object.entries(f.contagem).sort((a, b) => b[0] - a[0]).map(([ced, q]) => `${q} × ${nomeCedula(Number(ced))}`).join(' · ') || 'Gaveta vazia.'),
      f.observacao ? el('p', {}, f.observacao) : '',
      el('div', { class: 'bz-passo-acoes' }, botao('Ver o balanço', () => irPassoBazar('s-balanco'), 'pequeno')));
    return;
  }
  const r = caixa.resumo;
  alvo.replaceChildren(
    el('p', { class: 'dica' }, 'Confira o esperado abaixo, conte a gaveta e feche. A diferença, se houver, fica registrada e vai para a prestação de contas. Ao fechar, a edição se encerra.'),
    el('dl', { class: 'bz-resumo-caixa bz-conta' },
      el('dt', {}, 'Troco inicial'), el('dd', {}, reaisBazar(caixa.trocoCentavos)),
      el('dt', {}, 'Dinheiro das vendas'), el('dd', {}, '+' + reaisBazar(r.porForma.dinheiro)),
      el('dt', {}, 'Despesas pagas da gaveta'), el('dd', {}, '−' + reaisBazar(r.valesCentavos)),
      el('dt', {}, el('b', {}, 'Esperado na gaveta')), el('dd', {}, el('b', {}, reaisBazar(r.dinheiroEsperadoCentavos))),
      el('dt', {}, 'PIX (confira no extrato)'), el('dd', {}, reaisBazar(r.porForma.pix)),
      el('dt', {}, 'Cartão (confira na maquininha)'), el('dd', {}, reaisBazar(r.porForma.cartao))),
    el('div', { class: 'bz-passo-acoes' }, botao('Contar e fechar o caixa', () => fecharCaixaBazar(caixa), 'pequeno')));
}

async function carregarBalancoSimplesBazar(e, caixa) {
  const alvo = $('bzs-balanco');
  if (!pode('bazarRelatorios')) {
    alvo.replaceChildren(el('p', { class: 'dica' }, 'O balanço e a prestação de contas ficam com quem tem acesso aos relatórios do Bazar.'));
    return;
  }
  let d;
  try { d = await api('GET', `/api/bazar/relatorio/prestacao?edicao=${encodeURIComponent(e.id)}`); }
  catch (ex) { alvo.replaceChildren(el('p', { class: 'erro', role: 'alert' }, ex.message)); return; }
  if (passoBazar !== 's-balanco') return;
  const parcial = d.caixasAbertos.length > 0;
  const total = d.vendidoCentavos;
  const baixar = (caminho, nome) => async () => {
    try { await baixarArquivo(`${caminho}?edicao=${encodeURIComponent(e.id)}`, nome); }
    catch (ex) { mensagem($('bz-passo-resultado'), ex.message, false); }
  };
  alvo.replaceChildren(
    parcial ? el('p', { class: 'aviso-parcial' }, 'Balanço parcial: o caixa ainda está aberto. O dinheiro entra pelo valor esperado, sem contagem.') : '',
    el('div', { class: 'bz-tiles' },
      tileBazar('Entradas', reaisBazar(total), pluralBazar(d.vendas, 'dia lançado', 'dias lançados')),
      tileBazar('Despesas', reaisBazar(d.valesCentavos), pluralBazar(d.vales.length, 'despesa', 'despesas')),
      tileBazar('Resultado', reaisBazar(d.liquidoCentavos), 'entradas menos despesas'),
      tileBazar(`Parte do Bazar (${d.parte.percentual}%)`, reaisBazar(d.parte.valorCentavos), d.parte.baseTexto)),
    el('div', { class: 'bz-rolagem' }, el('table', { class: 'bz-tabela' },
      el('thead', {}, el('tr', {}, el('th', {}, 'Entradas por forma'), el('th', { class: 'dir' }, 'Valor'), el('th', { class: 'dir' }, '%'))),
      el('tbody', {}, ...Object.entries(FORMAS_BAZAR).map(([f, nome]) => el('tr', {},
        el('td', {}, nome), el('td', { class: 'dir' }, reaisBazar(d.porForma[f].totalCentavos)),
        el('td', { class: 'dir' }, `${total ? Math.round(d.porForma[f].totalCentavos * 100 / total) : 0}%`))))),
    ),
    el('dl', { class: 'bz-resumo-caixa bz-conta' },
      el('dt', {}, 'Total vendido'), el('dd', {}, reaisBazar(total)),
      el('dt', {}, 'Despesas (vales)'), el('dd', {}, '−' + reaisBazar(d.valesCentavos)),
      el('dt', {}, el('b', {}, 'Resultado da edição')), el('dd', {}, el('b', {}, reaisBazar(d.liquidoCentavos))),
      el('dt', {}, `Parte do Bazar, ${d.parte.percentual}% ${d.parte.base === 'lucro' ? 'do lucro' : 'do faturamento'}`), el('dd', {}, reaisBazar(d.parte.valorCentavos)),
      el('dt', {}, 'Repasse à igreja'), el('dd', {}, reaisBazar(d.repasseIgrejaCentavos)),
      el('dt', {}, 'Diferença da contagem do caixa'), el('dd', {}, parcial ? 'caixa aberto' : reaisBazar(d.dinheiro.diferencaCentavos))),
    el('div', { class: 'bz-passo-acoes' },
      botao('Prestação de contas (PDF)', baixar('/api/bazar/relatorio/prestacao.pdf', 'prestacao-bazar.pdf'), 'pequeno'),
      botao('Planilha (CSV)', baixar('/api/bazar/relatorio.csv', 'vendas-bazar.csv')),
      botao('Caixa próprio do Bazar', () => mostrarAba('bazarCaixa'))),
    el('p', { class: 'dica' }, 'A prestação de contas traz as linhas de assinatura dos pastores e da liderança, preenchidas nos dados da edição.'));
}
