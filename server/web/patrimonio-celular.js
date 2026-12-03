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

/** Comparação de etiqueta antiga: sem caixa e sem espaços, igual ao servidor. */
const pcChaveCodigo = (valor) => String(valor || '').toUpperCase().replace(/\s+/g, '');

/** Alguns leitores GS1 mandam o prefixo de simbologia (]C1) e controles junto. */
function pcLimparLido(valor) {
  return String(valor || '').replace(/^\][A-Za-z]\d/, '').replace(/[\x00-\x1f\x7f]/g, '').trim();
}

/** Etiqueta lida → equipamento: endereço do QR (…?bem=ID), PAT-0042, pat 42,
 * só 42 ou uma etiqueta antiga/GS1 vinculada ao cadastro. */
function pcResolver(valor, bens) {
  let texto = String(valor || '').trim();
  if (!texto) return null;
  try {
    const id = new URL(texto).searchParams.get('bem');
    if (id) return bens.find((b) => b.id === id) || null;
  } catch { /* não é endereço */ }
  texto = pcLimparLido(texto);
  const chave = pcChaveCodigo(texto);
  // Código exato (PAT ou etiqueta antiga) vence a heurística numérica.
  const exato = bens.find((b) => String(b.codigo || '').toUpperCase() === texto.toUpperCase() ||
    (b.codigosAntigos || []).some((c) => pcChaveCodigo(c) === chave));
  if (exato) return exato;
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

async function apiFoto(caminho, blob) {
  const r = await fetch(caminho, { method: 'POST', headers: { Authorization: 'Bearer ' + token, 'Content-Type': blob.type || 'image/jpeg' }, body: blob });
  if (r.status === 401) { sair(); throw new Error('Sessão expirada. Entre novamente.'); }
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.erro || 'Erro ' + r.status);
  return j;
}

async function baixar(caminho, nome) {
  try {
    const r = await fetch(caminho, { headers: { Authorization: 'Bearer ' + token } });
    if (!r.ok) throw new Error((await r.json().catch(() => ({}))).erro || 'Não foi possível gerar o PDF.');
    const url = URL.createObjectURL(await r.blob());
    const a = el('a', { href: url, download: nome }); document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
  } catch (e) { retorno(e.message, 'erro'); }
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
  $('pc-aba-cadastrar').hidden = !gestor;
  if (estado.modo === 'cadastrar' && !gestor) estado.modo = 'conferir';
  for (const m of ['conferir', 'retirar', 'devolver', 'cadastrar']) $('pc-' + m).hidden = estado.modo !== m;
  $('pc-ler-form').hidden = estado.modo === 'cadastrar';
  const aviso = !gestor ? 'Seu acesso é de consulta: dá para localizar equipamentos, mas conferir, retirar, devolver e cadastrar é da gestão da área.' : '';
  $('pc-aviso').textContent = aviso; $('pc-aviso').hidden = !aviso;
  if (estado.modo === 'conferir') desenharConferir();
  else if (estado.modo === 'retirar') desenharRetirar();
  else if (estado.modo === 'devolver') desenharDevolver();
  else desenharCadastrar();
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
  if (c) await baixar(`/api/patrimonio/conferencias/${c.id}/relatorio.pdf`, 'conferencia.pdf');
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

// ---------- cadastrar ----------
// Foto primeiro (câmera nativa pelo campo de arquivo com capture), depois "o que é" e "onde fica".
// Área, local e categoria ficam guardados para o próximo: no inventário, a sala é a mesma.

const cad = {
  etapa: 'inicio', salvamento: null, foto: null, fotoUrl: '', recentes: [], codigosAntigos: [],
  ministerioId: '', categoria: '', local: '', conservacao: 'bom',
};

/** "12" → 12; vazio → 1; fora de 1..100000 → null. */
function pcQuantidade(texto) {
  const t = String(texto ?? '').trim();
  if (!t) return 1;
  if (!/^\d{1,6}$/.test(t)) return null;
  const n = Number(t);
  return n >= 1 && n <= 100000 ? n : null;
}

/** "1.234,56" / "89,9" / "" → centavos inteiros (ou null). Igual ao painel. */
function pcCentavos(valor) {
  let s = String(valor || '').replace(/R\$|\s/g, '').trim();
  if (!s) return null;
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.');
  if (!/^\d+(\.\d{1,2})?$/.test(s)) throw new Error('Informe o valor em reais, como 250,00.');
  const n = Math.round(Number(s) * 100);
  if (!Number.isSafeInteger(n)) throw new Error('Valor acima do limite permitido.');
  return n;
}

/** Reduz a foto no próprio celular (lado maior até 1600 px, JPEG) para subir rápido no 4G. */
async function pcReduzirFoto(arquivo, lado = 1600) {
  const url = URL.createObjectURL(arquivo);
  try {
    const img = await new Promise((ok, erro) => {
      const i = new Image();
      i.onload = () => ok(i);
      i.onerror = () => erro(new Error('Não consegui abrir esta foto. Tente tirar de novo.'));
      i.src = url;
    });
    const escala = Math.min(1, lado / Math.max(img.naturalWidth, img.naturalHeight));
    if (escala === 1 && arquivo.type === 'image/jpeg' && arquivo.size < 2.5 * 1024 * 1024) return arquivo;
    const c = document.createElement('canvas');
    c.width = Math.round(img.naturalWidth * escala); c.height = Math.round(img.naturalHeight * escala);
    c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
    const blob = await new Promise((ok) => c.toBlob(ok, 'image/jpeg', 0.85));
    if (!blob) throw new Error('Não consegui preparar a foto.');
    return blob;
  } finally { URL.revokeObjectURL(url); }
}

const pcAreasGestao = () => estado.contexto.escopos.filter((e) => pcGestao(e.id));

function chips(alvo, valores, atual, aoEscolher) {
  $(alvo).replaceChildren(...valores.map(([valor, rotulo]) => el('button', {
    type: 'button', 'aria-pressed': String(valor === atual), onclick: () => aoEscolher(valor),
  }, rotulo)));
}

/** Mais usados primeiro (na área escolhida), até [max]. */
function pcMaisUsados(campo, max) {
  const conta = new Map();
  for (const b of estado.dados.bens) {
    if (b.estado === 'baixado' || (cad.ministerioId && b.ministerioId !== cad.ministerioId)) continue;
    const v = (b[campo] || '').trim();
    if (v) conta.set(v, (conta.get(v) || 0) + 1);
  }
  return [...conta].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0], 'pt-BR')).slice(0, max).map(([v]) => v);
}

function desenharCadastrar() {
  const areas = pcAreasGestao();
  if (!areas.some((a) => a.id === cad.ministerioId)) cad.ministerioId = areas[0]?.id || '';
  for (const etapa of ['inicio', 'passo1', 'passo2']) $('pc-cad-' + etapa).hidden = cad.etapa !== etapa;
  $('pc-cad-rodape1').hidden = cad.etapa !== 'passo1';
  $('pc-cad-rodape2').hidden = cad.etapa !== 'passo2';
  if (cad.etapa === 'inicio') desenharCadInicio();
  else {
    desenharCadFoto();
    if (cad.etapa === 'passo1') desenharCadPasso1(); else desenharCadPasso2();
  }
}

function desenharCadInicio() {
  $('pc-cad-fotografar-texto').textContent = cad.recentes.length ? 'Fotografar o próximo' : 'Fotografar e cadastrar';
  $('pc-cad-recentes-bloco').hidden = !cad.recentes.length;
  $('pc-cad-etiquetas').textContent = `Etiquetas (${cad.recentes.length})`;
  $('pc-cad-recentes').replaceChildren(...cad.recentes.map((r) => el('div', { class: 'pc-item pc-cad-item' },
    r.fotoUrl ? el('img', { src: r.fotoUrl, alt: '' }) : el('span', { class: 'pc-sem-foto' }, 'sem foto'),
    el('div', {}, el('b', {}, r.nome, r.quantidade > 1 ? el('span', { class: 'pc-qtd-tag' }, ` ×${r.quantidade}`) : null),
      el('small', {}, `${r.codigo} · ${r.local}${r.aviso ? ' · ' + r.aviso : ''}`)))));
}

function desenharCadFoto() {
  for (const alvo of document.querySelectorAll('#pc-cadastrar [data-foto]')) {
    alvo.replaceChildren(
      cad.fotoUrl ? el('img', { src: cad.fotoUrl, alt: 'Foto do equipamento' }) : el('span', { class: 'pc-sem-foto' }, 'sem foto'),
      el('div', {}, el('small', {}, 'Novo equipamento'),
        el('button', { type: 'button', class: 'pc-link-suave', onclick: () => $('pc-cad-camera').click() }, cad.foto ? 'Tirar outra' : 'Tirar foto'),
        el('button', { type: 'button', class: 'pc-link-suave', onclick: () => $('pc-cad-galeria').click() }, 'Galeria'),
        cad.foto ? el('button', { type: 'button', class: 'pc-link-suave', onclick: () => definirFoto(null) }, 'Remover') : null));
  }
}

function desenharCadPasso1() {
  const usadas = pcMaisUsados('categoria', 8);
  const marcar = (v) => { cad.categoria = v; $('pc-cad-categoria').value = v; desenharCadPasso1(); };
  chips('pc-cad-categorias', usadas.map((c) => [c, c]), cad.categoria, marcar);
  $('pc-categorias').replaceChildren(...(estado.dados.categorias || []).map((c) => el('option', { value: c })));
}

function desenharCadPasso2() {
  const areas = pcAreasGestao();
  $('pc-cad-area-bloco').hidden = areas.length < 2;
  chips('pc-cad-areas', areas.map((a) => [a.id, a.nome]), cad.ministerioId, (v) => { cad.ministerioId = v; desenharCadPasso2(); });
  chips('pc-cad-locais', pcMaisUsados('localHabitual', 8).map((l) => [l, l]), cad.local,
    (v) => { cad.local = v; $('pc-cad-local').value = v; desenharCadPasso2(); });
  for (const b of $('pc-cad-conservacao').querySelectorAll('button')) b.setAttribute('aria-pressed', String(b.dataset.valor === cad.conservacao));
  desenharCadEtiquetas();
}

/** Etiquetas antigas já vinculadas neste cadastro, com botão de remover. */
function desenharCadEtiquetas() {
  $('pc-cad-etiquetas-antigas').replaceChildren(...cad.codigosAntigos.map((codigo, i) =>
    el('span', { class: 'pc-etiqueta' }, codigo,
      el('button', { type: 'button', 'aria-label': `Remover ${codigo}`, onclick: () => { cad.codigosAntigos.splice(i, 1); desenharCadEtiquetas(); } }, '×'))));
}

/** Inclui uma etiqueta digitada/lida na lista, sem repetir. */
function adicionarEtiquetaCadastro(valor) {
  const codigo = pcLimparLido(valor);
  if (!codigo) return false;
  if (cad.codigosAntigos.length >= 10) { retorno('Até 10 etiquetas por equipamento.', 'atencao'); return false; }
  if (cad.codigosAntigos.some((c) => pcChaveCodigo(c) === pcChaveCodigo(codigo))) {
    retorno('Esta etiqueta já está na lista.', 'atencao');
    return false;
  }
  cad.codigosAntigos.push(codigo);
  desenharCadEtiquetas();
  return true;
}

function definirFoto(blob) {
  if (cad.fotoUrl) URL.revokeObjectURL(cad.fotoUrl);
  cad.foto = blob; cad.fotoUrl = blob ? URL.createObjectURL(blob) : '';
}

function limparCadastro() {
  definirFoto(null);
  for (const id of ['pc-cad-nome', 'pc-cad-serie', 'pc-cad-etiqueta', 'pc-cad-valor', 'pc-cad-data', 'pc-cad-obs']) $(id).value = '';
  cad.codigosAntigos = [];
  $('pc-cad-qtd').value = '1'; $('pc-cad-origem').value = 'compra'; cad.conservacao = 'bom';
  $('pc-cad-mais').open = false;
  $('pc-cad-nome').classList.remove('pc-erro-campo'); $('pc-cad-local').classList.remove('pc-erro-campo');
  desenharCadEtiquetas();
}

function irPara(etapa) {
  cad.etapa = etapa;
  desenharCadastrar();
  window.scrollTo({ top: 0 });
}

function comecar(foto, manterAviso = false) {
  limparCadastro();
  if (foto) definirFoto(foto);
  $('pc-cad-categoria').value = cad.categoria;
  $('pc-cad-local').value = cad.local;
  if (!manterAviso) retorno('');
  irPara('passo1');
  if (!foto) $('pc-cad-nome').focus();
}

async function fotoEscolhida(input) {
  const arquivo = input.files[0];
  input.value = '';
  if (!arquivo) return;
  try {
    const foto = await pcReduzirFoto(arquivo);
    if (cad.salvamento) {
      // Foto do próximo, tirada enquanto o anterior ainda estava sendo salvo.
      const salvou = await cad.salvamento;
      if (salvou) comecar(foto, true); // mantém o "PAT-… salvo" do anterior à vista
      return;
    }
    if (cad.etapa === 'inicio') comecar(foto);
    else { definirFoto(foto); desenharCadFoto(); }
  } catch (e) { retorno(e.message, 'erro'); }
}
$('pc-cad-camera').addEventListener('change', () => fotoEscolhida($('pc-cad-camera')));
$('pc-cad-galeria').addEventListener('change', () => fotoEscolhida($('pc-cad-galeria')));
$('pc-cad-fotografar').addEventListener('click', () => $('pc-cad-camera').click());
$('pc-cad-galeria-abrir').addEventListener('click', () => $('pc-cad-galeria').click());
$('pc-cad-sem-foto').addEventListener('click', () => comecar(null));

document.querySelectorAll('#pc-cadastrar [data-qtd]').forEach((b) => b.addEventListener('click', () => {
  const atual = pcQuantidade($('pc-cad-qtd').value) || 1;
  $('pc-cad-qtd').value = String(Math.min(100000, Math.max(1, atual + Number(b.dataset.qtd))));
}));
$('pc-cad-categoria').addEventListener('input', () => { cad.categoria = $('pc-cad-categoria').value.trim(); desenharCadPasso1(); });
$('pc-cad-local').addEventListener('input', () => {
  cad.local = $('pc-cad-local').value.trim(); $('pc-cad-local').classList.remove('pc-erro-campo'); desenharCadPasso2();
});
$('pc-cad-nome').addEventListener('input', () => $('pc-cad-nome').classList.remove('pc-erro-campo'));
$('pc-cad-conservacao').addEventListener('click', (e) => {
  const b = e.target.closest('button[data-valor]');
  if (b) { cad.conservacao = b.dataset.valor; desenharCadPasso2(); }
});

function incluirEtiquetaCadastro() {
  if (adicionarEtiquetaCadastro($('pc-cad-etiqueta').value)) { $('pc-cad-etiqueta').value = ''; retorno(''); }
}
$('pc-cad-etiqueta-add').addEventListener('click', incluirEtiquetaCadastro);
$('pc-cad-etiqueta').addEventListener('keydown', (e) => {
  if (e.key === 'Enter') { e.preventDefault(); incluirEtiquetaCadastro(); }
});
$('pc-cad-etiqueta-ler').addEventListener('click', () => {
  // A câmera pode já estar aberta (conferir/retirar): só troca o que fazer com a leitura.
  if (camera) {
    camera.capturar = capturarEtiquetaCadastro;
    $('pc-camera-msg').textContent = 'Aponte para o código de barras da etiqueta antiga.';
    return;
  }
  abrirCamera(capturarEtiquetaCadastro);
});
function capturarEtiquetaCadastro(valor) {
  fecharCamera();
  if (!adicionarEtiquetaCadastro(valor)) return;
  $('pc-cad-etiqueta').value = '';
  retorno('Etiqueta vinculada. Use "Ler" para vincular outra.', 'ok');
}

$('pc-cad-cancelar').addEventListener('click', () => { limparCadastro(); retorno(''); irPara('inicio'); });
$('pc-cad-voltar').addEventListener('click', () => { retorno(''); irPara('passo1'); });
$('pc-cad-continuar').addEventListener('click', () => {
  if (!$('pc-cad-nome').value.trim()) {
    $('pc-cad-nome').classList.add('pc-erro-campo'); $('pc-cad-nome').focus();
    return retorno('Diga o que é o equipamento.', 'erro');
  }
  if (pcQuantidade($('pc-cad-qtd').value) === null) { $('pc-cad-qtd').focus(); return retorno('A quantidade vai de 1 a 100000.', 'erro'); }
  cad.categoria = $('pc-cad-categoria').value.trim();
  retorno('');
  irPara('passo2');
});

async function salvarCadastro(proximo) {
  if (estado.enviando) return;
  const local = $('pc-cad-local').value.trim();
  if (!cad.ministerioId) return retorno('Você não faz a gestão de nenhuma área.', 'erro');
  if (!local) { $('pc-cad-local').classList.add('pc-erro-campo'); $('pc-cad-local').focus(); return retorno('Diga onde o equipamento fica guardado.', 'erro'); }
  // Quem digitou/leu a etiqueta e foi direto ao Salvar não perde o código.
  const etiquetaPendente = $('pc-cad-etiqueta').value.trim();
  if (etiquetaPendente && !adicionarEtiquetaCadastro(etiquetaPendente)) return;
  $('pc-cad-etiqueta').value = '';
  let valorCentavos;
  try { valorCentavos = pcCentavos($('pc-cad-valor').value); } catch (e) { $('pc-cad-mais').open = true; return retorno(e.message, 'erro'); }
  const corpo = {
    ministerioId: cad.ministerioId, nome: $('pc-cad-nome').value.trim(), quantidade: pcQuantidade($('pc-cad-qtd').value) || 1,
    categoria: cad.categoria || 'Sem categoria', localHabitual: local, conservacao: cad.conservacao,
    serie: $('pc-cad-serie').value.trim(), origem: $('pc-cad-origem').value, valorCentavos,
    dataAquisicao: $('pc-cad-data').value || null, observacao: $('pc-cad-obs').value.trim(), responsavelId: null,
    codigosAntigos: [...cad.codigosAntigos],
  };
  // Ainda dentro do toque: no celular, a câmera só abre por gesto do usuário.
  if (proximo) $('pc-cad-camera').click();
  let terminou;
  cad.salvamento = new Promise((ok) => { terminou = ok; });
  let salvou = false;
  estado.enviando = true;
  const botoes = ['pc-cad-salvar', 'pc-cad-salvar-proximo'].map($);
  botoes.forEach((b) => { b.disabled = true; });
  try {
    const salvo = await api('POST', '/api/patrimonio/bens', corpo);
    let aviso = '';
    if (cad.foto) {
      try { await apiFoto(`/api/patrimonio/bens/${salvo.id}/foto`, cad.foto); } catch (e) { aviso = 'foto não enviada'; }
    }
    cad.local = local;
    // A miniatura da lista reaproveita a foto já reduzida; o URL passa a ser da lista.
    cad.recentes.unshift({ id: salvo.id, codigo: salvo.codigo, nome: salvo.nome, quantidade: salvo.quantidade || 1, local, fotoUrl: cad.fotoUrl, aviso });
    cad.foto = null; cad.fotoUrl = '';
    limparCadastro();
    cad.etapa = 'inicio';
    retorno(aviso ? `${salvo.codigo} salvo, mas a foto não foi enviada. Adicione pela ficha no painel.`
      : `${salvo.codigo} salvo: ${salvo.nome}${corpo.quantidade > 1 ? ' ×' + corpo.quantidade : ''}.`, aviso ? 'atencao' : 'ok');
    estado.dados.bens = [...estado.dados.bens, salvo];
    desenhar();
    carregar();
    salvou = true;
  } catch (e) { retorno(e.message, 'erro'); }
  finally {
    estado.enviando = false; botoes.forEach((b) => { b.disabled = false; });
    cad.salvamento = null; terminou(salvou);
  }
}
$('pc-cad-salvar').addEventListener('click', () => salvarCadastro(false));
$('pc-cad-salvar-proximo').addEventListener('click', () => salvarCadastro(true));

$('pc-cad-etiquetas').addEventListener('click', () => baixar(`/api/patrimonio/etiquetas.pdf?ids=${cad.recentes.map((r) => r.id).join(',')}`, 'etiquetas.pdf'));

// ---------- leitura (digitada ou câmera) ----------

function lido(valor) {
  const b = pcResolver(valor, estado.dados.bens);
  if (!b) return retorno(`${String(valor).slice(0, 40)}: não achei entre os equipamentos que você pode ver.`, 'erro');
  if (estado.modo === 'retirar') return adicionarRetirada(b);
  if (estado.modo === 'devolver') return adicionarDevolucao(b);
  if (estado.modo === 'cadastrar') return retorno(`${b.codigo} · ${b.nome} já está cadastrado.`, 'atencao');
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
// QR (etiqueta nova) e os códigos de barras comuns de etiquetas antigas/GS1.
const FORMATOS_CAMERA = ['qr_code', 'code_128', 'ean_13', 'ean_8', 'upc_a', 'upc_e', 'itf', 'data_matrix', 'pdf417', 'code_39'];

/** Formatos que este navegador realmente lê; cai para QR se a API não listar. */
async function formatosCamera() {
  try {
    const suportados = await BarcodeDetector.getSupportedFormats();
    const escolhidos = FORMATOS_CAMERA.filter((f) => suportados.includes(f));
    return escolhidos.length ? escolhidos : ['qr_code'];
  } catch (e) { return ['qr_code']; }
}

async function abrirCamera(capturar) {
  try {
    const detector = new BarcodeDetector({ formats: await formatosCamera() });
    const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
    camera = { stream, detector, ultimo: '', quando: 0, ativo: true, capturar: capturar || null };
    $('pc-video').srcObject = stream;
    await $('pc-video').play();
    $('pc-camera').hidden = false;
    $('pc-camera-msg').textContent = capturar
      ? 'Aponte para o código de barras da etiqueta antiga.'
      : 'Aponte para a etiqueta. A câmera continua aberta.';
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
      if (camera.capturar) { camera.capturar(a.rawValue); continue; }
      await lido(a.rawValue);
    }
  } catch (e) { /* quadro ainda sem imagem */ }
  if (camera?.ativo) setTimeout(ler, 250);
}
function fecharCamera() {
  if (camera) { camera.ativo = false; camera.stream.getTracks().forEach((t) => t.stop()); camera = null; }
  $('pc-camera').hidden = true;
}
$('pc-camera-abrir').addEventListener('click', () => abrirCamera());
$('pc-camera-fechar').addEventListener('click', fecharCamera);

if (typeof module !== 'undefined' && module.exports) module.exports = { pcResolver, pcEmprestimoDo, pcQuantidade, pcCentavos, pcChaveCodigo, pcLimparLido };
if (token) iniciar(); else $('entrar').hidden = false;
