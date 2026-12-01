'use strict';

// PDV do Bazar no celular. Usa a mesma sessão do painel (diako_token): quem já está
// logado no painel entra direto. O preço vale o do cadastro; o servidor confere o total.

const CHAVE = 'diako_token';
const CHAVE_CAIXA = 'diako_bazar_caixa';
const $ = (id) => document.getElementById(id);
let token = null;
try { token = localStorage.getItem(CHAVE); } catch (e) { /* sem armazenamento: pede login a cada vez */ }

const estado = { eu: null, dados: { itens: [], caixas: [], edicao: null, vendas: [] }, carrinho: [], forma: 'dinheiro', enviando: false,
  modo: 'item', categoriaVale: 'gas', caixa: null };
const CATEGORIAS_VALE = { gas: 'Gás', alimentacao: 'Alimentação', limpeza: 'Limpeza', material: 'Material', transporte: 'Transporte', outro: 'Outro' };

const reais = (c) => 'R$ ' + (c / 100).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
function centavos(texto) {
  let s = String(texto ?? '').replace(/R\$|\s/g, '');
  if (!s) return null;
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.');
  if (!/^\d+(\.\d{1,2})?$/.test(s)) return null;
  return Math.round(Number(s) * 100);
}
function el(tag, props = {}, ...filhos) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (v === undefined || v === null || v === false) continue;
    if (k === 'class') e.className = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else e.setAttribute(k, v === true ? '' : v);
  }
  for (const f of filhos.flat()) if (f !== null && f !== undefined && f !== false) e.append(f);
  return e;
}

async function api(metodo, caminho, corpo) {
  const r = await fetch(caminho, {
    method: metodo,
    headers: { Authorization: 'Bearer ' + token, ...(corpo ? { 'Content-Type': 'application/json' } : {}) },
    body: corpo ? JSON.stringify(corpo) : undefined,
  });
  if (r.status === 401) { sair(); throw new Error('Sessão expirada. Entre novamente.'); }
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.erro || 'Erro ' + r.status);
  return j;
}

function sair() {
  if (token) fetch('/api/logout', { method: 'POST', headers: { Authorization: 'Bearer ' + token } }).catch(() => {});
  token = null;
  try { localStorage.removeItem(CHAVE); } catch (e) { /* ok */ }
  fecharCamera();
  $('app').hidden = true;
  $('entrar').hidden = false;
}
$('sair').addEventListener('click', () => {
  if ((estado.carrinho.length || $('pdv-valor-avulso').value.trim()) && !confirm('Há uma venda em andamento. Sair mesmo assim?')) return;
  sair();
});

$('form-entrar').addEventListener('submit', async (e) => {
  e.preventDefault();
  $('erro-entrar').hidden = true;
  try {
    const r = await fetch('/api/login', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ usuario: $('usuario').value.trim(), senha: $('senha').value }),
    });
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(j.erro || 'Não foi possível entrar.');
    token = j.token;
    try { localStorage.setItem(CHAVE, token); } catch (e2) { /* ok */ }
    if (j.trocarSenha) PrimeiroAcesso.lembrar($('senha').value);
    $('senha').value = '';
    await iniciar();
  } catch (err) {
    $('erro-entrar').textContent = err.message === 'Failed to fetch' ? 'Sem conexão com o servidor.' : err.message;
    $('erro-entrar').hidden = false;
  }
});

async function iniciar() {
  try {
    estado.eu = await PrimeiroAcesso.garantir({ token, buscarEu: () => api('GET', '/api/eu'), aoSair: sair });
  } catch (e) {
    sair();
    return;
  }
  const permissoes = estado.eu.permissoes || [];
  if (!permissoes.includes('bazar')) {
    sair();
    $('erro-entrar').textContent = 'Este usuário não vende no Bazar. Peça à coordenação o perfil "Bazar".';
    $('erro-entrar').hidden = false;
    return;
  }
  $('pdv-quem').textContent = estado.eu.nome;
  // Quem tem mais coisas além de vender (coordenação) ganha o atalho para o painel.
  $('pdv-painel').hidden = !permissoes.some((p) => !['sessao', 'bazar', 'minhaEscala', 'indisponibilidade'].includes(p));
  $('pdv-painel').href = permissoes.includes('bazarCaixa') ? '/painel?aba=bazarCaixa' : '/painel?aba=bazar';
  $('entrar').hidden = true;
  $('app').hidden = false;
  $('pdv-ler').hidden = !('BarcodeDetector' in window && navigator.mediaDevices?.getUserMedia);
  // Vale (dinheiro que sai da gaveta para uma despesa) é só de quem cuida do caixa.
  document.querySelector('[data-modo="vale"]').hidden = !permissoes.includes('bazarCaixa');
  await carregar();
}

function caixaAtual() { return $('pdv-caixa').value; }

async function carregar() {
  let salvo = null;
  try { salvo = localStorage.getItem(CHAVE_CAIXA); } catch (e) { /* ok */ }
  const escolhido = caixaAtual() || salvo || '';
  try {
    estado.dados = await api('GET', '/api/bazar/pdv' + (escolhido ? '?caixa=' + encodeURIComponent(escolhido) : ''));
  } catch (e) { mostrarErro(e.message); return; }
  const { edicao, caixas } = estado.dados;
  $('pdv-edicao').textContent = edicao ? edicao.nome : 'Bazar';
  $('pdv-caixa').replaceChildren(...caixas.map((c) => el('option', { value: c.id }, c.nome)));
  $('pdv-caixa').hidden = caixas.length < 2;
  if (caixas.some((c) => c.id === escolhido)) $('pdv-caixa').value = escolhido;
  // Trocou de caixa (ou o escolhido fechou): busca as vendas do caixa certo.
  if (caixas.length && caixaAtual() !== escolhido) {
    try { localStorage.setItem(CHAVE_CAIXA, caixaAtual()); } catch (e) { /* ok */ }
    return carregar();
  }
  const pode = (p) => (estado.eu.permissoes || []).includes(p);
  const aviso = !edicao ? 'Nenhuma edição do Bazar está aberta. A coordenação abre a edição no painel, em Bazar › Edições.'
    : !caixas.length ? (pode('bazarCaixa') ? 'Nenhum caixa aberto. Abra o caixa no painel, em Bazar › Caixa, com o troco inicial.'
      : 'Nenhum caixa aberto. Peça à coordenação do Bazar para abrir o caixa.') : '';
  $('pdv-aviso').replaceChildren(aviso, aviso && pode('bazarCaixa') ? el('span', {}, ' ', el('a', { href: '/painel?aba=bazarCaixa' }, 'Abrir caixa')) : '');
  $('pdv-aviso').hidden = !aviso;
  $('pdv-modos').hidden = !!aviso;
  if (aviso) { $('pdv-venda').hidden = true; $('pdv-vale').hidden = true; }
  else mostrarModo();
  // Itens do carrinho que sumiram do estoque (vendidos em outro celular) saem com aviso.
  const sumiram = estado.carrinho.filter((c) => !itemPorId(c.id));
  if (sumiram.length) {
    estado.carrinho = estado.carrinho.filter((c) => itemPorId(c.id));
    mostrarErro(`Saiu do carrinho porque não está mais disponível: ${sumiram.map((c) => c.nome).join(', ')}.`);
  }
  for (const c of estado.carrinho) c.quantidade = Math.min(c.quantidade, itemPorId(c.id).quantidade);
  render();
}
$('pdv-caixa').addEventListener('change', () => {
  try { localStorage.setItem(CHAVE_CAIXA, caixaAtual()); } catch (e) { /* ok */ }
  carregar();
});

const itemPorId = (id) => estado.dados.itens.find((i) => i.id === id);

/** "42", "bz42", "BZ-0042" → item; senão null. */
function itemPorCodigo(texto) {
  const m = String(texto).trim().toUpperCase().match(/^(?:BZ-?)?0*(\d{1,6})$/);
  return m ? estado.dados.itens.find((i) => i.numero === Number(m[1])) || null : null;
}

function mostrarErro(texto) {
  $('pdv-erro').textContent = texto;
  $('pdv-erro').hidden = !texto;
}

function adicionar(item) {
  mostrarErro('');
  $('pdv-feito').hidden = true;
  const atual = estado.carrinho.find((c) => c.id === item.id);
  const noCarrinho = atual ? atual.quantidade : 0;
  if (noCarrinho >= item.quantidade) {
    mostrarErro(item.tipo === 'unico' ? `${item.codigo} já está no carrinho.` : `Só há ${item.quantidade} de ${item.nome}.`);
    return false;
  }
  if (atual) atual.quantidade++;
  else estado.carrinho.push({ id: item.id, nome: item.nome, quantidade: 1 });
  if (navigator.vibrate) navigator.vibrate(40);
  render();
  return true;
}

function buscar() {
  const texto = $('pdv-busca').value.trim();
  const caixa = $('pdv-resultados');
  if (!texto) { caixa.hidden = true; return; }
  const exato = itemPorCodigo(texto);
  const t = texto.toLocaleLowerCase('pt-BR');
  const lista = exato ? [exato] : estado.dados.itens.filter((i) =>
    i.nome.toLocaleLowerCase('pt-BR').includes(t) || i.codigo.toLowerCase().includes(t)).slice(0, 8);
  caixa.replaceChildren(...(lista.length ? lista.map((i) => el('button', { type: 'button', onclick: () => {
    if (adicionar(i)) { $('pdv-busca').value = ''; caixa.hidden = true; }
  } }, el('span', {}, i.nome, el('br'), el('small', {}, `${i.codigo}${i.tipo === 'quantidade' ? ` · ${i.quantidade} disponíveis` : ''}`)),
  el('b', {}, reais(i.precoCentavos)))) : [el('p', { class: 'pdv-vazio' }, 'Nenhum item disponível com esse código ou nome.')]));
  caixa.hidden = false;
}
$('pdv-busca').addEventListener('input', buscar);
$('pdv-busca-form').addEventListener('submit', (e) => {
  e.preventDefault();
  const texto = $('pdv-busca').value.trim();
  const exato = itemPorCodigo(texto);
  const unico = exato || (() => {
    const t = texto.toLocaleLowerCase('pt-BR');
    const l = estado.dados.itens.filter((i) => i.nome.toLocaleLowerCase('pt-BR').includes(t));
    return l.length === 1 ? l[0] : null;
  })();
  if (unico && adicionar(unico)) { $('pdv-busca').value = ''; $('pdv-resultados').hidden = true; }
  else if (!unico) buscar();
});

function total() {
  if (estado.modo === 'valor') return centavos($('pdv-valor-avulso').value) || 0;
  return estado.carrinho.reduce((s, c) => s + itemPorId(c.id).precoCentavos * c.quantidade, 0);
}

// ---------- modos: por item, só valor e vale ----------
function mostrarModo() {
  document.querySelectorAll('[data-modo]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.modo === estado.modo)));
  $('pdv-venda').hidden = estado.modo === 'vale';
  $('pdv-vale').hidden = estado.modo !== 'vale';
  $('pdv-por-item').hidden = estado.modo !== 'item';
  $('pdv-so-valor').hidden = estado.modo !== 'valor';
  if (estado.modo === 'vale') carregarVales();
  else render();
}
document.querySelectorAll('[data-modo]').forEach((b) => b.addEventListener('click', () => {
  estado.modo = b.dataset.modo;
  mostrarErro('');
  $('pdv-feito').hidden = true;
  mostrarModo();
  if (estado.modo === 'valor') $('pdv-valor-avulso').focus();
}));
$('pdv-valor-avulso').addEventListener('input', () => render());
$('pdv-valor-atalhos').replaceChildren(...[200, 500, 1000, 2000, 5000].map((c) => el('button', { type: 'button', onclick: () => {
  $('pdv-valor-avulso').value = (c / 100).toFixed(2).replace('.', ','); render();
} }, reais(c).replace(',00', ''))));

async function carregarVales() {
  if (!caixaAtual()) return;
  try {
    estado.caixa = await api('GET', '/api/bazar/caixas/' + encodeURIComponent(caixaAtual()));
  } catch (e) { mostrarErroVale(e.message); return; }
  const c = estado.caixa;
  $('pdv-gaveta').textContent = `${c.nome}: na gaveta agora ${reais(c.resumo.dinheiroEsperadoCentavos)} em dinheiro.`;
  const vales = c.movimentos.filter((m) => m.tipo === 'vale').reverse();
  $('vale-lista').replaceChildren(...(vales.length ? vales.map((v) => el('div', { class: 'vale' + (v.anulado ? ' anulado' : '') },
    el('time', {}, new Date(v.em).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })),
    el('span', {}, `Vale ${v.numero} · ${v.descricao} · ${v.recebidoPor}${v.comprovante ? ' · com foto' : ''}${v.anulado ? ' · anulado' : ''}`),
    el('b', {}, '−' + reais(v.valorCentavos)))) : [el('p', { class: 'dica' }, 'Nenhum vale neste caixa.')]));
  desenharCategorias();
}
function desenharCategorias() {
  $('vale-categorias').replaceChildren(...Object.entries(CATEGORIAS_VALE).map(([k, nome]) => el('button', {
    type: 'button', 'aria-pressed': String(estado.categoriaVale === k), onclick: () => { estado.categoriaVale = k; desenharCategorias(); },
  }, nome)));
}
function mostrarErroVale(texto) { $('vale-erro').textContent = texto; $('vale-erro').hidden = !texto; }

$('pdv-vale').addEventListener('submit', async (e) => {
  e.preventDefault();
  if (estado.enviando) return;
  mostrarErroVale('');
  $('vale-feito').hidden = true;
  const valor = centavos($('vale-valor').value);
  const descricao = $('vale-descricao').value.trim();
  const quem = $('vale-quem').value.trim();
  if (!valor) { mostrarErroVale('Informe o valor do vale.'); return; }
  if (!descricao || !quem) { mostrarErroVale('Diga para quê é o dinheiro e quem pegou.'); return; }
  const foto = $('vale-foto').files[0];
  if (foto && foto.size > 15 * 1024 * 1024) { mostrarErroVale('Foto maior que 15 MB.'); return; }
  estado.enviando = true;
  $('vale-registrar').disabled = true;
  try {
    const vale = await api('POST', `/api/bazar/caixas/${encodeURIComponent(caixaAtual())}/vales`,
      { valorCentavos: valor, categoria: estado.categoriaVale, descricao, recebidoPor: quem });
    let aviso = '';
    if (foto) {
      const r = await fetch(`/api/bazar/caixas/${encodeURIComponent(caixaAtual())}/vales/${vale.id}/comprovante`, {
        method: 'POST', headers: { Authorization: 'Bearer ' + token, 'Content-Type': foto.type }, body: foto });
      if (!r.ok) aviso = ' A foto não foi enviada: mande pelo painel, em Bazar › Caixa.';
    }
    $('vale-feito').textContent = `Vale nº ${vale.numero} registrado: ${reais(vale.valorCentavos)} saiu da gaveta.${aviso}`;
    $('vale-feito').hidden = false;
    for (const id of ['vale-valor', 'vale-descricao', 'vale-quem', 'vale-foto']) $(id).value = '';
  } catch (err) {
    mostrarErroVale(err.message);
  } finally {
    estado.enviando = false;
    $('vale-registrar').disabled = false;
    await carregarVales();
  }
});

function render() {
  const { itens, vendas = [] } = estado.dados;
  $('pdv-atalhos').replaceChildren(...itens.filter((i) => i.tipo === 'quantidade')
    .sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR'))
    .map((i) => el('button', { type: 'button', class: i.promocao ? 'promo' : '', onclick: () => adicionar(i) }, el('b', {}, i.nome), reais(i.precoCentavos))));
  const promocoes = estado.dados.promocoes || [];
  $('pdv-promocoes').replaceChildren(...promocoes.map((x) => el('span', {}, `${x.nome}${x.categoria ? ` (${x.categoria})` : ''}`)));
  $('pdv-promocoes').hidden = !promocoes.length;
  $('pdv-atalhos').hidden = !$('pdv-atalhos').children.length;

  $('pdv-carrinho').replaceChildren(...(estado.carrinho.length ? estado.carrinho.map((c) => {
    const i = itemPorId(c.id);
    const menos = () => { c.quantidade--; if (c.quantidade <= 0) estado.carrinho = estado.carrinho.filter((x) => x !== c); render(); };
    return el('div', { class: 'pdv-item' },
      el('div', {}, el('div', { class: 'nome' }, i.nome), el('div', { class: 'det' }, `${i.codigo} · `,
        i.promocao ? [el('s', {}, reais(i.precoOriginalCentavos)), ' '] : null, reais(i.precoCentavos),
        i.tipo === 'unico' ? ' · peça única' : '', i.promocao ? el('span', { class: 'pdv-promo' }, i.promocao) : null)),
      el('div', { class: 'preco' }, reais(i.precoCentavos * c.quantidade)),
      el('span'),
      el('div', { class: 'pdv-qtd' },
        el('button', { type: 'button', onclick: menos, 'aria-label': i.tipo === 'unico' ? `Tirar ${i.nome}` : `Menos ${i.nome}` }, i.tipo === 'unico' ? '×' : '−'),
        i.tipo === 'quantidade' ? el('span', {}, String(c.quantidade)) : null,
        i.tipo === 'quantidade' ? el('button', { type: 'button', onclick: () => adicionar(i), 'aria-label': `Mais ${i.nome}` }, '+') : null));
  }) : [el('p', { class: 'pdv-vazio' }, 'Leia o QR da etiqueta, digite o número do código ou toque num produto acima.')]));

  const t = total();
  const qtd = estado.carrinho.reduce((s, c) => s + c.quantidade, 0);
  $('pdv-qtd').textContent = estado.modo === 'valor' ? 'Venda sem etiqueta' : `${qtd} ${qtd === 1 ? 'item' : 'itens'}`;
  $('pdv-valor').textContent = reais(t);
  document.querySelectorAll('[data-forma]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.forma === estado.forma)));
  $('pdv-dinheiro').hidden = estado.forma !== 'dinheiro' || !t;
  $('pdv-pix').hidden = estado.forma !== 'pix' || !t;
  $('pdv-cartao').hidden = estado.forma !== 'cartao' || !t;
  atualizarTroco();
  if (estado.forma === 'pix' && t) mostrarPix(t);
  $('pdv-confirmar').disabled = !t || estado.enviando;
  $('pdv-confirmar').textContent = estado.enviando ? 'Registrando…' : t ? `Confirmar venda de ${reais(t)}` : 'Confirmar venda';

  $('pdv-ultimas').replaceChildren(...(vendas.length ? vendas.map((v) => el('div', { class: v.cancelada ? 'cancelada' : '' },
    el('time', {}, new Date(v.em).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })),
    el('span', {}, `Nº ${v.numero} · ${v.avulsa ? `sem etiqueta${v.descricao ? ` (${v.descricao})` : ''}` : `${v.itens.reduce((s, i) => s + i.quantidade, 0)} item(ns)`} · ${{ dinheiro: 'Dinheiro', pix: 'PIX', cartao: 'Cartão' }[v.forma]}${v.cancelada ? ' · cancelada' : ''}`),
    el('b', {}, reais(v.totalCentavos)))) : [el('p', { class: 'dica' }, 'Nenhuma venda neste caixa ainda.')]));
}

function atualizarTroco() {
  const t = total();
  const recebido = centavos($('pdv-recebido').value);
  $('pdv-troco').textContent = recebido == null ? '—' : recebido < t ? `faltam ${reais(t - recebido)}` : reais(recebido - t);
  // Atalhos das notas que cobrem o total.
  const notas = [t, ...[1000, 2000, 5000, 10000, 20000].filter((n) => n > t)].slice(0, 4);
  $('pdv-notas').replaceChildren(...(t ? notas.map((n, k) => el('button', { type: 'button', onclick: () => {
    $('pdv-recebido').value = (n / 100).toFixed(2).replace('.', ','); atualizarTroco();
  } }, k === 0 ? 'Exato' : reais(n).replace(',00', ''))) : []));
}
$('pdv-recebido').addEventListener('input', atualizarTroco);

document.querySelectorAll('[data-forma]').forEach((b) => b.addEventListener('click', () => { estado.forma = b.dataset.forma; render(); }));

let pixAtual = { valor: 0, url: null, codigo: '' };
async function mostrarPix(valor) {
  if (pixAtual.valor === valor) return;
  pixAtual.valor = valor;
  $('pdv-pix-qr').removeAttribute('src');
  $('pdv-pix-texto').textContent = 'Gerando o QR…';
  try {
    const [r, dados] = await Promise.all([
      fetch('/api/bazar/pix.png?valor=' + valor, { headers: { Authorization: 'Bearer ' + token } }),
      api('GET', '/api/bazar/pix?valor=' + valor),
    ]);
    if (!r.ok) throw new Error((await r.json().catch(() => ({}))).erro || 'Não foi possível gerar o QR.');
    if (pixAtual.valor !== valor) return; // o carrinho mudou enquanto gerava
    if (pixAtual.url) URL.revokeObjectURL(pixAtual.url);
    pixAtual.url = URL.createObjectURL(await r.blob());
    pixAtual.codigo = dados.copiaECola;
    $('pdv-pix-qr').src = pixAtual.url;
    $('pdv-pix-texto').textContent = `${reais(valor)} para ${dados.nome}. Mostre o QR ao cliente e confira o comprovante antes de confirmar.`;
  } catch (e) {
    pixAtual.valor = 0;
    $('pdv-pix-texto').textContent = e.message;
  }
}
$('pdv-pix-copiar').addEventListener('click', async () => {
  try { await navigator.clipboard.writeText(pixAtual.codigo); $('pdv-pix-copiar').textContent = 'Copiado'; }
  catch (e) { $('pdv-pix-copiar').textContent = 'Não foi possível copiar'; }
  setTimeout(() => { $('pdv-pix-copiar').textContent = 'Copiar código PIX'; }, 2000);
});

$('pdv-confirmar').addEventListener('click', async () => {
  const t = total();
  if (!t || estado.enviando) return;
  const recebido = estado.forma === 'dinheiro' ? centavos($('pdv-recebido').value) : null;
  if (recebido != null && recebido < t) { mostrarErro(`Faltam ${reais(t - recebido)} para fechar o total.`); return; }
  estado.enviando = true; mostrarErro(''); render();
  try {
    const venda = await api('POST', '/api/bazar/vendas', estado.modo === 'valor'
      ? { caixaId: caixaAtual(), forma: estado.forma, avulsa: true, valorCentavos: t, descricao: $('pdv-desc-avulso').value.trim(),
        ...(recebido != null ? { recebidoCentavos: recebido } : {}) }
      : { caixaId: caixaAtual(), forma: estado.forma, totalEsperado: t,
        itens: estado.carrinho.map((c) => ({ itemId: c.id, quantidade: c.quantidade })),
        ...(recebido != null ? { recebidoCentavos: recebido } : {}) });
    if (estado.modo === 'valor') { $('pdv-valor-avulso').value = ''; $('pdv-desc-avulso').value = ''; }
    else estado.carrinho = [];
    $('pdv-recebido').value = '';
    $('pdv-feito').replaceChildren(`Venda nº ${venda.numero} registrada: ${reais(venda.totalCentavos)}`,
      venda.trocoCentavos != null ? el('strong', {}, `Troco ${reais(venda.trocoCentavos)}`) : '');
    $('pdv-feito').hidden = false;
    estado.forma = 'dinheiro';
  } catch (e) {
    mostrarErro(e.message);
  } finally {
    estado.enviando = false;
    await carregar();
  }
});

// ---------- leitura do QR pela câmera ----------
let camera = null;
async function abrirCamera() {
  try {
    const detector = new BarcodeDetector({ formats: ['qr_code'] });
    const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
    camera = { stream, detector, ultimo: '', quando: 0, ativo: true };
    $('pdv-video').srcObject = stream;
    await $('pdv-video').play();
    $('pdv-camera').hidden = false;
    $('pdv-camera-msg').textContent = 'Aponte para o QR da etiqueta';
    ler();
  } catch (e) {
    fecharCamera();
    mostrarErro(e.name === 'NotAllowedError' ? 'O celular não deixou usar a câmera. Permita a câmera para este site ou digite o código.'
      : 'Não foi possível abrir a câmera. Digite o número do código.');
  }
}
async function ler() {
  if (!camera?.ativo) return;
  try {
    const achados = await camera.detector.detect($('pdv-video'));
    for (const a of achados) {
      const agora = Date.now();
      if (a.rawValue === camera.ultimo && agora - camera.quando < 2500) continue; // mesma etiqueta ainda na frente
      camera.ultimo = a.rawValue; camera.quando = agora;
      const item = itemPorCodigo(a.rawValue);
      if (!item) { $('pdv-camera-msg').textContent = `${a.rawValue}: não está disponível`; continue; }
      $('pdv-camera-msg').textContent = adicionar(item) ? `${item.codigo} · ${item.nome} ✓` : $('pdv-erro').textContent;
    }
  } catch (e) { /* quadro sem imagem ainda */ }
  setTimeout(ler, 250);
}
function fecharCamera() {
  if (camera) { camera.ativo = false; camera.stream.getTracks().forEach((t) => t.stop()); camera = null; }
  $('pdv-camera').hidden = true;
}
$('pdv-ler').addEventListener('click', abrirCamera);
$('pdv-camera-fechar').addEventListener('click', fecharCamera);

// Outros celulares vendem ao mesmo tempo: atualiza o estoque quando o carrinho está vazio.
setInterval(() => {
  if (token && !$('app').hidden && !estado.carrinho.length && !estado.enviando && !camera && estado.modo !== 'vale') carregar();
}, 30000);

if (token) iniciar(); else $('entrar').hidden = false;
