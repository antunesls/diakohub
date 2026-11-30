'use strict';

// Patrimônio no celular: conferir, retirar e devolver lendo as etiquetas em sequência.
// Mesma sessão do painel (diako_token). O servidor confere cada permissão; aqui só organizamos.

const CHAVE = 'diako_token';
const $ = (id) => document.getElementById(id);
let token = null;
try { token = localStorage.getItem(CHAVE); } catch (e) { /* sem armazenamento: pede login */ }

const estado = {
  eu: null, contexto: { global: false, escopos: [] }, dados: { bens: [], emprestimos: [], conferencias: [], locais: [] },
  pessoas: [], ministerios: [], modo: 'conferir', conferenciaId: '', retirar: [], devolver: [], enviando: false,
};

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

/** Etiqueta lida → equipamento: endereço do QR (…?bem=ID), PAT-0042, pat 42 ou só 42. */
function pcResolver(valor, bens) {
  const texto = String(valor || '').trim();
  if (!texto) return null;
  try {
    const id = new URL(texto).searchParams.get('bem');
    if (id) return bens.find((b) => b.id === id) || null;
  } catch { /* não é endereço */ }
  const m = texto.toUpperCase().replace(/\s+/g, '').match(/^(?:PAT-?)?(\d{1,6})$/);
  if (!m) return null;
  const codigo = 'PAT-' + m[1].padStart(4, '0');
  return bens.find((b) => b.codigo === codigo) || null;
}

/** Empréstimo aberto em que o bem ainda está fora. */
function pcEmprestimoDo(bem, emprestimos) {
  return emprestimos.find((e) => e.estado === 'aberto' && (e.itens || []).some((i) => i.bemId === bem.id && !i.devolvidoEm)) || null;
}

const pcGestao = (id) => estado.contexto.global || estado.contexto.escopos.some((e) => e.id === id && e.nivel === 'gestao');
const pcNomeEscopo = (id) => estado.contexto.escopos.find((e) => e.id === id)?.nome || (id === 'igreja' ? 'Igreja / Uso geral' : id);
const pcDiaIso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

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

function retorno(texto, tipo = 'ok') {
  const p = $('pc-retorno');
  p.textContent = texto; p.className = 'pc-retorno ' + tipo; p.hidden = !texto;
  if (camera) $('pc-camera-msg').textContent = texto;
  if (texto && navigator.vibrate) navigator.vibrate(tipo === 'ok' ? 40 : [60, 60, 60]);
}

function sair() {
  if (token) fetch('/api/logout', { method: 'POST', headers: { Authorization: 'Bearer ' + token } }).catch(() => {});
  token = null;
  try { localStorage.removeItem(CHAVE); } catch (e) { /* ok */ }
  fecharCamera();
  $('app').hidden = true;
  $('entrar').hidden = false;
}
$('sair').addEventListener('click', sair);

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
  } catch (e) { sair(); return; }
  if (!(estado.eu.permissoes || []).includes('patrimonio')) {
    sair();
    $('erro-entrar').textContent = 'Este usuário não acompanha o patrimônio. Peça acesso à gestão do patrimônio.';
    $('erro-entrar').hidden = false;
    return;
  }
  $('pc-quem').textContent = estado.eu.nome;
  $('entrar').hidden = true;
  $('app').hidden = false;
  $('pc-camera-abrir').hidden = !('BarcodeDetector' in window && navigator.mediaDevices?.getUserMedia);
  const pedida = new URLSearchParams(location.search).get('conferencia');
  if (pedida) estado.conferenciaId = pedida;
  const data = new Date(); data.setDate(data.getDate() + 7);
  $('pc-ret-data').value = pcDiaIso(data);
  await carregar();
}

async function carregar() {
  try {
    const [contexto, dados, pessoas, ministerios] = await Promise.all([api('GET', '/api/patrimonio/contexto'), api('GET', '/api/patrimonio'),
      estado.pessoas.length ? estado.pessoas : api('GET', '/api/patrimonio/pessoas'),
      estado.ministerios.length ? estado.ministerios : api('GET', '/api/patrimonio/ministerios')]);
    Object.assign(estado, { contexto, dados, pessoas, ministerios });
  } catch (e) { retorno(e.message, 'erro'); return; }
  $('pc-locais').replaceChildren(...(estado.dados.locais || []).map((l) => el('option', { value: l })));
  desenhar();
}

function desenhar() {
  const gestor = estado.contexto.global || estado.contexto.escopos.some((e) => e.nivel === 'gestao');
  document.querySelectorAll('.pc-modos button').forEach((b) => b.setAttribute('aria-selected', String(b.dataset.modo === estado.modo)));
  for (const m of ['conferir', 'retirar', 'devolver']) $('pc-' + m).hidden = estado.modo !== m;
  const aviso = !gestor ? 'Seu acesso é de consulta: dá para localizar equipamentos, mas conferir, retirar e devolver é da gestão da área.' : '';
  $('pc-aviso').textContent = aviso; $('pc-aviso').hidden = !aviso;
  if (estado.modo === 'conferir') desenharConferir();
  else if (estado.modo === 'retirar') desenharRetirar();
  else desenharDevolver();
}
document.querySelectorAll('.pc-modos button').forEach((b) => b.addEventListener('click', () => {
  estado.modo = b.dataset.modo; retorno(''); desenhar();
}));

// ---------- conferir ----------

const RESULTADOS = { presente: 'Presente', avariado: 'Avariado', faltante: 'Faltante' };
const conferenciaAtual = () => estado.dados.conferencias.find((c) => c.id === estado.conferenciaId);

function desenharConferir() {
  const abertas = estado.dados.conferencias.filter((c) => c.estado === 'aberta' && pcGestao(c.ministerioId));
  if (!abertas.some((c) => c.id === estado.conferenciaId) && !conferenciaAtual()) estado.conferenciaId = abertas[0]?.id || '';
  const opcoes = [...abertas];
  if (conferenciaAtual() && !opcoes.includes(conferenciaAtual())) opcoes.unshift(conferenciaAtual());
  $('pc-conf-sel').replaceChildren(...(opcoes.length ? opcoes.map((c) => el('option', { value: c.id },
    `${pcNomeEscopo(c.ministerioId)} · ${c.local || 'todos os locais'}${c.estado === 'aberta' ? '' : ' (concluída)'}`))
    : [el('option', { value: '' }, 'Nenhuma conferência aberta')]));
  $('pc-conf-sel').value = estado.conferenciaId;
  const gestoras = estado.contexto.escopos.filter((e) => pcGestao(e.id));
  $('pc-conf-nova').hidden = !gestoras.length;
  if (!opcoes.length && gestoras.length) $('pc-conf-nova').open = true;
  $('pc-conf-area').replaceChildren(...gestoras.map((e) => el('option', { value: e.id }, e.nome)));

  const c = conferenciaAtual();
  $('pc-conf-rodape').hidden = !c;
  if (!c) { $('pc-conf-progresso').replaceChildren(); $('pc-conf-lista').replaceChildren(); return; }
  const itens = c.itens || [];
  const conta = (r) => itens.filter((i) => i.resultado === r).length;
  const feitos = itens.length - itens.filter((i) => !i.resultado).length;
  const n = Math.max(1, itens.length);
  $('pc-conf-progresso').replaceChildren(
    el('div', { class: 'pc-progresso-texto' }, el('b', {}, `${feitos} de ${itens.length}`), el('span', {}, `${conta('presente')} presentes · ${conta('avariado')} avariados · ${conta('faltante')} faltantes`)),
    el('div', { class: 'pc-barra', role: 'img', 'aria-label': `${feitos} de ${itens.length} conferidos` },
      ...['presente', 'avariado', 'faltante'].map((r) => el('i', { class: r, style: `width:${(conta(r) / n) * 100}%` }))));
  const aberta = c.estado === 'aberta';
  // Os que faltam ler ficam em cima.
  const ordenados = [...itens].sort((a, b) => (a.resultado ? 1 : 0) - (b.resultado ? 1 : 0));
  $('pc-conf-lista').replaceChildren(...(itens.length ? ordenados.map((i) => el('div', { class: 'pc-item' + (i.resultado ? ' feito' : '') },
    el('div', {}, el('b', {}, i.nome), el('small', {}, `${i.codigo}${i.localAtual ? ' · ' + i.localAtual : ''}`)),
    el('div', { class: 'pc-res', role: 'group', 'aria-label': 'Resultado de ' + i.nome },
      ...Object.entries(RESULTADOS).map(([r, nome]) => el('button', {
        type: 'button', class: r, 'aria-pressed': String(i.resultado === r), 'aria-label': nome, disabled: !aberta,
        onclick: () => marcar(i.bemId, r),
      }, nome[0])))))
    : [el('p', { class: 'pc-vazio' }, 'Esta conferência não tem equipamentos.')]));
  $('pc-conf-concluir').hidden = !aberta;
  $('pc-conf-concluir').textContent = 'Concluir conferência';
  delete $('pc-conf-concluir').dataset.confirmar;
}
$('pc-conf-sel').addEventListener('change', () => { estado.conferenciaId = $('pc-conf-sel').value; retorno(''); desenhar(); });

async function marcar(bemId, resultado) {
  const c = conferenciaAtual();
  if (!c || estado.enviando) return;
  estado.enviando = true;
  try {
    const nova = await api('POST', `/api/patrimonio/conferencias/${c.id}/itens`, { bemId, resultado });
    estado.dados.conferencias = estado.dados.conferencias.map((x) => (x.id === nova.id ? nova : x));
    const item = nova.itens.find((i) => i.bemId === bemId);
    retorno(`${item.codigo} · ${item.nome}: ${RESULTADOS[resultado].toLowerCase()}`, resultado === 'presente' ? 'ok' : 'atencao');
    desenhar();
  } catch (e) { retorno(e.message, 'erro'); }
  finally { estado.enviando = false; }
}

$('pc-conf-criar').addEventListener('click', async () => {
  try {
    const c = await api('POST', '/api/patrimonio/conferencias', { ministerioId: $('pc-conf-area').value, local: $('pc-conf-local').value.trim() });
    estado.conferenciaId = c.id;
    $('pc-conf-nova').open = false; $('pc-conf-local').value = '';
    await carregar();
    retorno(c.itens.length ? `Conferência aberta com ${c.itens.length} equipamentos. Comece a ler as etiquetas.` : 'Conferência aberta, mas não há equipamentos nesse local.', c.itens.length ? 'ok' : 'atencao');
  } catch (e) { retorno(e.message, 'erro'); }
});
$('pc-conf-concluir').addEventListener('click', async () => {
  const c = conferenciaAtual();
  if (!c) return;
  const botao = $('pc-conf-concluir');
  const faltam = (c.itens || []).filter((i) => !i.resultado).length;
  if (!botao.dataset.confirmar) {
    botao.dataset.confirmar = '1';
    botao.textContent = faltam ? `Confirmar: ${faltam} sem leitura viram faltantes` : 'Toque de novo para concluir';
    return;
  }
  try {
    const nova = await api('POST', `/api/patrimonio/conferencias/${c.id}/concluir`, {});
    estado.dados.conferencias = estado.dados.conferencias.map((x) => (x.id === nova.id ? nova : x));
    retorno('Conferência concluída. O PDF está no botão ao lado.');
    desenhar();
  } catch (e) { retorno(e.message, 'erro'); }
});
$('pc-conf-pdf').addEventListener('click', async () => {
  const c = conferenciaAtual();
  if (!c) return;
  try {
    const r = await fetch(`/api/patrimonio/conferencias/${c.id}/relatorio.pdf`, { headers: { Authorization: 'Bearer ' + token } });
    if (!r.ok) throw new Error((await r.json().catch(() => ({}))).erro || 'Não foi possível gerar o PDF.');
    const url = URL.createObjectURL(await r.blob());
    const a = el('a', { href: url, download: 'conferencia.pdf' }); document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
  } catch (e) { retorno(e.message, 'erro'); }
});

// ---------- retirar ----------

function pessoaPorNome(nome) {
  const n = nome.trim().toLocaleLowerCase('pt-BR');
  return estado.pessoas.find((p) => p.nome.toLocaleLowerCase('pt-BR') === n);
}
function tipoRetirada() { return document.querySelector('input[name="pc-ret-tipo"]:checked').value; }
function atualizarListaDestino() {
  const opcoes = tipoRetirada() === 'membro' ? estado.pessoas : estado.ministerios.filter((m) => m.id !== estado.retirar[0]?.ministerioId);
  $('pc-ret-destino').setAttribute('list', tipoRetirada() === 'membro' ? 'pc-pessoas' : 'pc-ministerios');
  let lista = $('pc-ministerios');
  if (!lista) { lista = el('datalist', { id: 'pc-ministerios' }); document.body.append(lista); }
  lista.replaceChildren(...estado.ministerios.map((m) => el('option', { value: m.nome })));
  $('pc-pessoas').replaceChildren(...estado.pessoas.map((p) => el('option', { value: p.nome })));
  return opcoes;
}
document.querySelectorAll('input[name="pc-ret-tipo"]').forEach((r) => r.addEventListener('change', () => { $('pc-ret-destino').value = ''; atualizarListaDestino(); }));
$('pc-ret-destino').addEventListener('change', () => {
  if (tipoRetirada() === 'membro' && !$('pc-ret-responsavel').value) $('pc-ret-responsavel').value = $('pc-ret-destino').value;
});

function desenharRetirar() {
  atualizarListaDestino();
  const tem = estado.retirar.length > 0;
  $('pc-ret-form').hidden = !tem; $('pc-ret-rodape').hidden = !tem;
  $('pc-ret-lista').replaceChildren(...(tem ? estado.retirar.map((b) => el('div', { class: 'pc-item' },
    el('div', {}, el('b', {}, b.nome), el('small', {}, `${b.codigo} · ${pcNomeEscopo(b.ministerioId)}`)),
    el('button', { type: 'button', class: 'pc-tirar', 'aria-label': 'Tirar ' + b.nome, onclick: () => {
      estado.retirar = estado.retirar.filter((x) => x.id !== b.id); desenhar();
    } }, '×')))
    : [el('p', { class: 'pc-vazio' }, 'Nenhum equipamento lido ainda.')]));
  $('pc-ret-confirmar').textContent = `Registrar retirada (${estado.retirar.length})`;
}

function adicionarRetirada(b) {
  if (estado.retirar.some((x) => x.id === b.id)) return retorno(`${b.codigo} já está na lista.`, 'atencao');
  if (!pcGestao(b.ministerioId)) return retorno(`${b.codigo}: só a gestão de ${pcNomeEscopo(b.ministerioId)} pode emprestar.`, 'erro');
  if (!['disponivel', 'emUso'].includes(b.estado)) {
    return retorno(`${b.codigo} · ${b.nome} está ${b.estado === 'emprestado' ? 'emprestado' : b.estado === 'manutencao' ? 'em manutenção' : 'baixado'}.`, 'erro');
  }
  if (estado.retirar.length && estado.retirar[0].ministerioId !== b.ministerioId) {
    return retorno(`${b.codigo} é de ${pcNomeEscopo(b.ministerioId)}. Registre uma retirada por área.`, 'erro');
  }
  estado.retirar.push(b);
  retorno(`${b.codigo} · ${b.nome} ✓`);
  desenhar();
}
$('pc-ret-limpar').addEventListener('click', () => { estado.retirar = []; retorno(''); desenhar(); });
$('pc-ret-confirmar').addEventListener('click', async () => {
  if (estado.enviando || !estado.retirar.length) return;
  const tipo = tipoRetirada();
  const destino = tipo === 'membro' ? pessoaPorNome($('pc-ret-destino').value)
    : estado.ministerios.find((m) => m.nome.toLocaleLowerCase('pt-BR') === $('pc-ret-destino').value.trim().toLocaleLowerCase('pt-BR'));
  const responsavel = pessoaPorNome($('pc-ret-responsavel').value);
  if (!destino) return retorno(tipo === 'membro' ? 'Escolha o membro na lista de nomes.' : 'Escolha o ministério na lista.', 'erro');
  if (!responsavel) return retorno('Escolha quem retira na lista de nomes de membros.', 'erro');
  if (!$('pc-ret-data').value) return retorno('Informe até quando volta.', 'erro');
  estado.enviando = true;
  try {
    const e = await api('POST', '/api/patrimonio/emprestimos', {
      bemIds: estado.retirar.map((b) => b.id), destinoTipo: tipo, destinoId: destino.id, responsavelId: responsavel.id,
      previsaoDevolucao: $('pc-ret-data').value, observacao: $('pc-ret-obs').value.trim(),
    });
    retorno(`Retirada registrada: ${e.itens.length} ${e.itens.length === 1 ? 'equipamento' : 'equipamentos'} com ${e.destinoNome}.`);
    estado.retirar = [];
    $('pc-ret-destino').value = ''; $('pc-ret-responsavel').value = ''; $('pc-ret-obs').value = '';
    await carregar();
  } catch (err) { retorno(err.message, 'erro'); }
  finally { estado.enviando = false; }
});

// ---------- devolver ----------

function desenharDevolver() {
  const tem = estado.devolver.length > 0;
  $('pc-dev-form').hidden = !tem; $('pc-dev-rodape').hidden = !tem;
  $('pc-dev-lista').replaceChildren(...(tem ? estado.devolver.map(({ bem, emprestimo }) => el('div', { class: 'pc-item' },
    el('div', {}, el('b', {}, bem.nome), el('small', {}, `${bem.codigo} · estava com ${emprestimo.destinoNome}${emprestimo.atrasado ? ' · atrasado' : ''}`)),
    el('button', { type: 'button', class: 'pc-tirar', 'aria-label': 'Tirar ' + bem.nome, onclick: () => {
      estado.devolver = estado.devolver.filter((x) => x.bem.id !== bem.id); desenhar();
    } }, '×')))
    : [el('p', { class: 'pc-vazio' }, 'Nenhum equipamento lido ainda.')]));
  $('pc-dev-confirmar').textContent = `Registrar devolução (${estado.devolver.length})`;
}

function adicionarDevolucao(b) {
  if (estado.devolver.some((x) => x.bem.id === b.id)) return retorno(`${b.codigo} já está na lista.`, 'atencao');
  const emprestimo = pcEmprestimoDo(b, estado.dados.emprestimos);
  if (!emprestimo) return retorno(`${b.codigo} · ${b.nome} não está emprestado.`, 'erro');
  if (!pcGestao(b.ministerioId)) return retorno(`${b.codigo}: a devolução é registrada pela gestão de ${pcNomeEscopo(b.ministerioId)}.`, 'erro');
  estado.devolver.push({ bem: b, emprestimo });
  retorno(`${b.codigo} · ${b.nome} ✓`);
  desenhar();
}
$('pc-dev-limpar').addEventListener('click', () => { estado.devolver = []; retorno(''); desenhar(); });
$('pc-dev-confirmar').addEventListener('click', async () => {
  if (estado.enviando || !estado.devolver.length) return;
  estado.enviando = true;
  const grupos = new Map();
  for (const { bem, emprestimo } of estado.devolver) grupos.set(emprestimo.id, [...(grupos.get(emprestimo.id) || []), bem.id]);
  let feitos = 0;
  try {
    for (const [id, bemIds] of grupos) {
      await api('POST', `/api/patrimonio/emprestimos/${id}/devolver`, { bemIds, conservacao: $('pc-dev-conservacao').value, observacao: $('pc-dev-obs').value.trim() });
      feitos += bemIds.length;
      estado.devolver = estado.devolver.filter((x) => !bemIds.includes(x.bem.id));
    }
    retorno(`Devolução registrada: ${feitos} ${feitos === 1 ? 'equipamento' : 'equipamentos'}.`);
    $('pc-dev-obs').value = ''; $('pc-dev-conservacao').value = 'bom';
  } catch (err) { retorno(feitos ? `${feitos} registrados; o resto deu erro: ${err.message}` : err.message, 'erro'); }
  finally { estado.enviando = false; await carregar(); }
});

// ---------- leitura (digitada ou câmera) ----------

function lido(valor) {
  const b = pcResolver(valor, estado.dados.bens);
  if (!b) return retorno(`${String(valor).slice(0, 40)}: não achei entre os equipamentos que você pode ver.`, 'erro');
  if (estado.modo === 'retirar') return adicionarRetirada(b);
  if (estado.modo === 'devolver') return adicionarDevolucao(b);
  const c = conferenciaAtual();
  if (!c) return retorno('Escolha ou abra uma conferência antes de ler.', 'erro');
  if (c.estado !== 'aberta') return retorno('Esta conferência já foi concluída.', 'erro');
  const item = (c.itens || []).find((i) => i.bemId === b.id);
  if (!item) return retorno(`${b.codigo} · ${b.nome} não é desta conferência (está em ${b.localAtual || 'outro local'}).`, 'atencao');
  if (item.resultado === 'presente') return retorno(`${b.codigo} já estava marcado como presente.`, 'atencao');
  return marcar(b.id, 'presente');
}
$('pc-ler-form').addEventListener('submit', (e) => {
  e.preventDefault();
  const v = $('pc-codigo').value; $('pc-codigo').value = '';
  if (v.trim()) lido(v);
});

let camera = null;
async function abrirCamera() {
  try {
    const detector = new BarcodeDetector({ formats: ['qr_code'] });
    const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
    camera = { stream, detector, ultimo: '', quando: 0, ativo: true };
    $('pc-video').srcObject = stream;
    await $('pc-video').play();
    $('pc-camera').hidden = false;
    $('pc-camera-msg').textContent = 'Aponte para a etiqueta. A câmera continua aberta.';
    ler();
  } catch (e) {
    fecharCamera();
    retorno(e.name === 'NotAllowedError' ? 'O celular não deixou usar a câmera. Permita a câmera para este site ou digite o código.'
      : 'Não foi possível abrir a câmera. Digite o código da etiqueta.', 'erro');
  }
}
async function ler() {
  if (!camera?.ativo) return;
  try {
    for (const a of await camera.detector.detect($('pc-video'))) {
      const agora = Date.now();
      if (a.rawValue === camera.ultimo && agora - camera.quando < 2500) continue; // mesma etiqueta ainda na frente
      camera.ultimo = a.rawValue; camera.quando = agora;
      await lido(a.rawValue);
    }
  } catch (e) { /* quadro ainda sem imagem */ }
  setTimeout(ler, 250);
}
function fecharCamera() {
  if (camera) { camera.ativo = false; camera.stream.getTracks().forEach((t) => t.stop()); camera = null; }
  $('pc-camera').hidden = true;
}
$('pc-camera-abrir').addEventListener('click', abrirCamera);
$('pc-camera-fechar').addEventListener('click', fecharCamera);

if (typeof module !== 'undefined' && module.exports) module.exports = { pcResolver, pcEmprestimoDo };
if (token) iniciar(); else $('entrar').hidden = false;
