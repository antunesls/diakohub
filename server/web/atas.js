'use strict';

// Atas de reunião: o livro de atas (lista e encaminhamentos pendentes) e a página de cada ata,
// um passo a passo de 8 passos, do rascunho ao envio. Carregado antes de painel.js, que registra
// carregarAtas no mapa carregar. A trilha usa as classes bz- do Bazar (bazar.css).

let atasLista = [];
let atasPendentes = [];
let atasPessoas = [];
const tiposAta = {
  conselho: 'Conselho', diretoria: 'Diretoria', assembleia: 'Assembleia',
  ministerio: 'Ministério / equipe', outra: 'Outra reunião',
};
const tiposAtaFormais = new Set(['conselho', 'diretoria', 'assembleia']);
const statusAta = { rascunho: 'Rascunho', finalizada: 'Finalizada', aprovada: 'Aprovada' };
const dataAta = (v) => v ? new Date(`${v}T12:00:00`).toLocaleDateString('pt-BR') : '';
/** "2026-12-02" → "02/12". */
const diaMesAta = (v) => v ? `${v.slice(8, 10)}/${v.slice(5, 7)}` : '';

function tituloAta(a) {
  const tipo = tiposAta[a.tipo] || 'Reunião';
  if (Number.isInteger(a.numero)) return `Ata nº ${a.numero}/${a.ano} — ${tipo}${a.titulo ? `: ${a.titulo}` : ''}`;
  return a.titulo || `Reunião — ${tipo}`;
}

function situacaoAta(a) {
  if (a.status === 'finalizada' && tiposAtaFormais.has(a.tipo)) return 'Aguardando aprovação';
  return statusAta[a.status] || a.status;
}

function atualizarBadgeAtas() {
  const badge = $('badge-atas');
  if (!badge) return;
  const hoje = diaIso(new Date());
  const vencidos = atasPendentes.filter((e) => e.prazo && e.prazo < hoje).length;
  badge.textContent = vencidos;
  badge.hidden = vencidos === 0;
  badge.title = 'Encaminhamentos de atas com prazo vencido';
}

/** Ministérios do cadastro: `podeAtas` diz se a pessoa pode registrar atas dele. */
let atasMinisterios = [];

/** Pelo menu: mostra o livro de atas. */
async function carregarAtas() {
  mostrarLivroAtas();
  await atualizarAtas();
}

/** Recarrega a lista, os pendentes e o cadastro de pessoas sem mudar de tela. */
async function atualizarAtas() {
  try {
    let ministerios;
    [atasLista, atasPendentes, atasPessoas, ministerios] = await Promise.all([
      api('GET', '/api/atas'), api('GET', '/api/atas/encaminhamentos'), api('GET', '/api/atas/pessoas'),
      api('GET', '/api/ministerios'),
    ]);
    atasMinisterios = ministerios.ministerios;
    atualizarBadgeAtas();
    preencherAnosAtas();
    renderAtas();
  } catch (e) { mensagem($('atas-resultado'), e.message, false); }
}

function preencherAnosAtas() {
  const sel = $('atas-ano');
  const atual = sel.value;
  const anos = [...new Set(atasLista.map((a) => a.data.slice(0, 4)))].sort().reverse();
  sel.replaceChildren(el('option', { value: '' }, 'Todos'), ...anos.map((a) => el('option', { value: a }, a)));
  if (anos.includes(atual)) sel.value = atual;
}

/** Oito tracinhos, um por passo: onde a ata parou. */
function progressoAta(a) {
  const s = situacaoPassosAta(a);
  const feitos = PASSOS_ATA.filter((p) => ['feito', 'na'].includes(s[p.id].st)).length;
  return el('span', { class: 'ata-progresso', role: 'img', 'aria-label': `${feitos} de ${PASSOS_ATA.length} passos` },
    ...PASSOS_ATA.map((p) => el('i', { class: s[p.id].st })));
}

function renderAtas() {
  const texto = $('atas-busca').value.trim().toLocaleLowerCase('pt-BR');
  const tipo = $('atas-tipo').value;
  const status = $('atas-status').value;
  const ano = $('atas-ano').value;
  const lista = atasLista.filter((a) =>
    (!tipo || a.tipo === tipo) && (!status || a.status === status) && (!ano || a.data.startsWith(ano)) &&
    (!texto || [tituloAta(a), a.ministerio, a.local, ...(a.pauta || []).map((p) => p.titulo)]
      .some((v) => (v || '').toLocaleLowerCase('pt-BR').includes(texto))));
  $('atas-lista').replaceChildren(...(lista.length ? lista.map((a) =>
    el('div', { class: 'casa-linha ata-linha' },
      el('span', { class: 'casa-prazo' }, dataAta(a.data)),
      el('div', {}, el('span', { class: 'casa-titulo' }, tituloAta(a)),
        el('small', {}, [tiposAta[a.tipo], a.ministerio, a.local].filter(Boolean).join(' · '))),
      el('span', {}, el('span', { class: `ata-status ata-${a.status}` }, situacaoAta(a)),
        a.sigilosa ? el('span', { class: 'ata-sigilosa' }, 'Sigilosa') : null, progressoAta(a)),
      el('div', { class: 'casa-acoes' }, botao('Abrir', () => abrirAta(a.id))))
  ) : [el('p', { class: 'vazio' }, atasLista.length ? 'Nenhuma ata neste filtro.' : 'Nenhuma ata registrada ainda. Clique em "+ Nova ata".')]));

  const hoje = diaIso(new Date());
  $('atas-pendentes').replaceChildren(...(atasPendentes.length ? atasPendentes.map((e) =>
    el('div', { class: 'item' },
      el('div', { class: 'conteudo' },
        el('strong', {}, e.descricao),
        el('p', { class: 'dica' }, [
          e.responsavel || 'Sem responsável',
          e.prazo ? `${e.prazo < hoje ? 'venceu' : 'prazo'} ${dataAta(e.prazo)}` : 'sem prazo',
          e.ataTitulo,
        ].join(' · '))),
      botao('Ver ata', () => abrirAta(e.ataId, 'enviar')),
      botao('Concluído', async () => {
        try { await api('PUT', `/api/atas/${e.ataId}/encaminhamentos/${e.id}`, { concluido: true }); await atualizarAtas(); }
        catch (ex) { mensagem($('atas-resultado'), ex.message, false); }
      }, 'pequeno')))
    : [el('p', { class: 'dica' }, 'Nenhum encaminhamento pendente.')]));
}

for (const id of ['atas-busca', 'atas-tipo', 'atas-status', 'atas-ano']) $(id).addEventListener('input', renderAtas);
$('atas-nova').addEventListener('click', () => abrirAta(null));

function campoAta(rotulo, valor = '', { tipo = 'text', opcoes, largo = false, obrigatorio = false, max } = {}) {
  let input;
  if (opcoes) {
    input = el('select', {});
    for (const [id, texto] of opcoes) input.append(el('option', { value: id }, texto));
  } else if (tipo === 'textarea') input = el('textarea', { rows: 4 });
  else input = el('input', { type: tipo });
  input.value = valor ?? '';
  input.required = obrigatorio;
  if (max) input.maxLength = max;
  return { label: el('label', { class: largo ? 'largo' : '' }, rotulo, input), input };
}

// ---------- Blocos de edição ----------

/** Lista de pessoas (presentes/ausentes): escolhe do cadastro ou digita um nome livre. */
function seletorPessoas(rotulo, iniciais, { comJustificativa = false } = {}) {
  const pessoas = (iniciais || []).map((p) => ({ ...p }));
  const lista = el('div', { class: 'ata-pessoas' });
  const idLista = `ata-pessoas-${Math.random().toString(36).slice(2)}`;
  const entrada = el('input', { type: 'text', list: idLista, placeholder: 'Nome (escolha da lista ou digite)' });
  const sugestoes = el('datalist', { id: idLista }, ...atasPessoas.map((p) => el('option', { value: p.nome })));
  const justificativa = comJustificativa ? el('input', { type: 'text', placeholder: 'Justificativa (opcional)', maxlength: 300 }) : null;
  function desenhar() {
    lista.replaceChildren(...pessoas.map((p, i) => el('span', { class: 'ata-chip' },
      p.justificativa ? `${p.nome} (${p.justificativa})` : p.nome,
      el('button', { type: 'button', class: 'link', 'aria-label': `Remover ${p.nome}`, onclick: () => { pessoas.splice(i, 1); desenhar(); } }, '×'))));
  }
  function adicionar() {
    const nome = entrada.value.trim();
    if (!nome) return;
    const doCadastro = atasPessoas.find((p) => p.nome.toLocaleLowerCase('pt-BR') === nome.toLocaleLowerCase('pt-BR'));
    if (pessoas.some((p) => p.nome.toLocaleLowerCase('pt-BR') === nome.toLocaleLowerCase('pt-BR'))) { entrada.value = ''; return; }
    const pessoa = { nome: doCadastro ? doCadastro.nome : nome };
    if (doCadastro) pessoa.membroId = doCadastro.id;
    if (justificativa && justificativa.value.trim()) pessoa.justificativa = justificativa.value.trim();
    pessoas.push(pessoa);
    entrada.value = ''; if (justificativa) justificativa.value = '';
    desenhar(); entrada.focus();
  }
  entrada.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); adicionar(); } });
  desenhar();
  const bloco = el('div', { class: 'largo' },
    el('strong', {}, rotulo),
    el('div', { class: 'ata-linha-entrada' }, entrada, justificativa, botao('Adicionar', adicionar)),
    sugestoes, lista);
  return { bloco, valor: () => pessoas };
}

function blocoPauta(itens) {
  const caixa = el('div', { class: 'largo ata-blocos' });
  function item(dados = {}) {
    const titulo = campoAta('Assunto', dados.titulo, { max: 200 });
    const discussao = campoAta('Discussão (o que foi dito)', dados.discussao, { tipo: 'textarea', max: 20000 });
    const deliberacao = campoAta('Deliberação (o que foi decidido)', dados.deliberacao, { tipo: 'textarea', max: 4000 });
    deliberacao.input.rows = 2;
    const div = el('fieldset', { class: 'ata-bloco' }, titulo.label, discussao.label, deliberacao.label,
      botao('Remover item', () => div.remove()));
    div._valor = () => ({ titulo: titulo.input.value.trim(), discussao: discussao.input.value.trim(), deliberacao: deliberacao.input.value.trim() });
    caixa.append(div);
    return titulo.input;
  }
  (itens || []).forEach(item);
  const novo = botao('+ Assunto', () => item().focus());
  return { bloco: el('div', { class: 'largo' }, caixa, novo),
    valor: () => [...caixa.children].map((c) => c._valor()).filter((p) => p.titulo || p.discussao || p.deliberacao) };
}

function blocoEncaminhamentos(itens) {
  const caixa = el('div', { class: 'largo ata-blocos' });
  function item(dados = {}) {
    const descricao = campoAta('O que fazer', dados.descricao, { max: 500, largo: true });
    const responsavel = campoAta('Responsável', dados.responsavel, { max: 120 });
    responsavel.input.setAttribute('list', 'ata-responsaveis');
    const prazo = campoAta('Prazo', dados.prazo, { tipo: 'date' });
    const div = el('fieldset', { class: 'ata-bloco ata-encaminhamento' }, descricao.label, responsavel.label, prazo.label,
      dados.concluido ? el('p', { class: 'dica' }, `Concluído em ${dataAta(dados.concluidoEm)}`) : null,
      botao('Remover', () => div.remove()));
    div._valor = () => ({ id: dados.id, descricao: descricao.input.value.trim(), responsavel: responsavel.input.value.trim(),
      prazo: prazo.input.value, concluido: !!dados.concluido });
    caixa.append(div);
    return descricao.input;
  }
  (itens || []).forEach(item);
  return { bloco: el('div', { class: 'largo' },
    el('datalist', { id: 'ata-responsaveis' }, ...atasPessoas.map((p) => el('option', { value: p.nome }))),
    caixa, botao('+ Encaminhamento', () => item().focus())),
    valor: () => [...caixa.children].map((c) => c._valor()).filter((e) => e.descricao || e.responsavel || e.prazo) };
}

// ---------- Passo a passo da ata ----------
// Nenhum passo trava o seguinte; a situação de cada um sai do que está gravado na ata.

const PASSOS_ATA = [
  { id: 'reuniao', nome: 'Reunião', texto: 'Tipo, data, local, horário, quem presidiu e quem secretariou.' },
  { id: 'presenca', nome: 'Presença', texto: 'Toque nos nomes de quem veio. Quem não veio entra como ausente, com a justificativa se houver.' },
  { id: 'pauta', nome: 'Pauta e decisões', texto: 'Um bloco por assunto: o que foi tratado e o que se decidiu.' },
  { id: 'encaminhamentos', nome: 'Encaminhamentos', texto: 'O que alguém precisa fazer por causa das decisões, com responsável e prazo. Ficam nos pendentes até serem cumpridos.' },
  { id: 'finalizar', nome: 'Revisar e finalizar', texto: 'A ata inteira para conferir. Ao finalizar, as de conselho, diretoria e assembleia recebem o número do livro.' },
  { id: 'aprovacao', nome: 'Aprovação', texto: 'Atas de conselho, diretoria e assembleia são aprovadas numa reunião seguinte. Depois disso, correções entram como retificação.' },
  { id: 'assinaturas', nome: 'Assinaturas', texto: 'Foto ou PDF da ata assinada e da lista de presença, guardados junto com a ata.' },
  { id: 'enviar', nome: 'Enviar e acompanhar', texto: 'Mande a ata em PDF por e-mail e marque os encaminhamentos conforme forem cumpridos.' },
];
const ROTULO_PASSO_ATA = { feito: ['ok', 'feito'], anda: ['aviso', 'em andamento'], falta: ['', 'a fazer'],
  opcional: ['', 'opcional'], na: ['', 'não se aplica'], espera: ['', 'mais tarde'] };

/** Situação de cada passo: { id: { st, resumo, falta: [[cumprido, texto]] } }. Função pura. */
function situacaoPassosAta(a) {
  const nova = !a.id;
  const formal = tiposAtaFormais.has(a.tipo);
  const rascunho = nova || a.status === 'rascunho';
  const n = (q, um, varios) => `${q} ${q === 1 ? um : varios}`;
  const r = {};
  {
    const falta = [[!!a.data && (formal || !!a.titulo), formal || a.titulo ? `${a.titulo ? `${a.titulo} · ` : ''}${dataAta(a.data)}` : 'Título e data'],
      [!!(a.presidente && a.secretario), 'Quem presidiu e quem secretariou']];
    r.reuniao = { st: nova ? 'falta' : falta.every((f) => f[0]) ? 'feito' : 'anda',
      resumo: nova ? 'comece aqui' : [diaMesAta(a.data), a.local].filter(Boolean).join(' · '), falta };
  }
  {
    const pres = (a.presentes || []).length, aus = a.ausentes || [];
    const semJustificativa = aus.filter((p) => !p.justificativa).length;
    const falta = [[pres > 0, pres ? n(pres, 'presente', 'presentes') : 'Marcar quem veio']];
    if (aus.length) falta.push([true, `${n(aus.length, 'ausência', 'ausências')}${semJustificativa ? `, ${semJustificativa} sem justificativa` : ''}`]);
    r.presenca = { st: pres ? 'feito' : 'falta', resumo: pres ? `${n(pres, 'presente', 'presentes')}${aus.length ? ` · ${aus.length} ${aus.length === 1 ? 'ausente' : 'ausentes'}` : ''}` : 'ninguém marcado', falta };
  }
  {
    const itens = a.pauta || [];
    const semDecisao = itens.filter((p) => !p.deliberacao).length;
    const falta = [[itens.length > 0, itens.length ? `${n(itens.length, 'assunto', 'assuntos')} na pauta` : 'Escrever a pauta']];
    if (itens.length) falta.push([semDecisao < itens.length, semDecisao < itens.length ? n(itens.length - semDecisao, 'decisão registrada', 'decisões registradas') : 'Nenhuma decisão registrada']);
    r.pauta = { st: !itens.length ? 'falta' : semDecisao === itens.length ? 'anda' : 'feito', resumo: itens.length ? n(itens.length, 'assunto', 'assuntos') : 'vazia', falta };
  }
  const enc = a.encaminhamentos || [];
  r.encaminhamentos = enc.length ? { st: 'feito', resumo: n(enc.length, 'encaminhamento', 'encaminhamentos'), falta: [[true, n(enc.length, 'encaminhamento registrado', 'encaminhamentos registrados')]] }
    : { st: 'opcional', resumo: 'opcional', falta: [[false, 'Nenhum encaminhamento (só se a reunião pediu alguma ação)']] };
  r.finalizar = rascunho ? { st: 'falta', resumo: 'rascunho', falta: [[false, formal ? 'Finalizar e numerar' : 'Finalizar']] }
    : { st: 'feito', resumo: Number.isInteger(a.numero) ? `nº ${a.numero}/${a.ano}` : 'finalizada', falta: [[true, Number.isInteger(a.numero) ? `Finalizada com o nº ${a.numero}/${a.ano}` : 'Finalizada']] };
  r.aprovacao = !formal ? { st: 'na', resumo: 'não se aplica', falta: [[true, 'Reuniões de ministério e outras não passam por aprovação']] }
    : a.status === 'aprovada' ? { st: 'feito', resumo: `em ${diaMesAta(a.aprovadaEm)}`, falta: [[true, `Aprovada em ${dataAta(a.aprovadaEm)}`]] }
      : rascunho ? { st: 'espera', resumo: 'depois de finalizar', falta: [[false, 'Finalizar a ata antes']] }
        : { st: 'falta', resumo: 'na próxima reunião', falta: [[false, 'Registrar a aprovação']] };
  const anexos = a.anexos || [];
  r.assinaturas = anexos.length ? { st: 'feito', resumo: n(anexos.length, 'anexo', 'anexos'), falta: [[true, n(anexos.length, 'arquivo guardado', 'arquivos guardados')]] }
    : { st: rascunho ? 'espera' : 'falta', resumo: 'falta anexar', falta: [[false, 'Foto ou PDF da ata assinada']] };
  if (rascunho) r.enviar = { st: 'espera', resumo: 'depois de finalizar', falta: [[false, 'Finalizar a ata antes de enviar']] };
  else {
    const enviada = (a.historico || []).some((h) => h.acao === 'enviada por e-mail');
    const abertos = enc.filter((e) => !e.concluido).length;
    const falta = [[enviada, enviada ? 'Enviada por e-mail' : 'Enviar por e-mail'],
      [!abertos, !enc.length ? 'Sem encaminhamentos para acompanhar' : abertos ? n(abertos, 'encaminhamento pendente', 'encaminhamentos pendentes') : 'Encaminhamentos cumpridos']];
    const feitos = falta.filter((f) => f[0]).length;
    r.enviar = { st: feitos === 2 ? 'feito' : feitos ? 'anda' : 'falta',
      resumo: enc.length ? `${enc.length - abertos} de ${enc.length} cumpridos` : enviada ? 'enviada' : 'falta enviar', falta };
  }
  return r;
}

/** Passo que a ata abre sozinha: o que falta fazer agora. Função pura. */
function passoSugeridoAta(a, situacao) {
  if (!a.id) return 'reuniao';
  if (a.status === 'rascunho') return ['reuniao', 'presenca', 'pauta'].find((id) => situacao[id].st !== 'feito') || 'finalizar';
  if (a.status === 'finalizada' && tiposAtaFormais.has(a.tipo)) return 'aprovacao';
  return situacao.assinaturas.st === 'feito' ? 'enviar' : 'assinaturas';
}

let ataAtual = null;          // a ata aberta (sem id = nova, ainda não gravada)
let passoAta = null;          // passo aberto; null = o sugerido
let coletarPassoAta = null;   // lê o formulário do passo: o pedaço da ata a gravar
const participantesAtaCache = new Map();

function mostrarLivroAtas() {
  $('ata-pagina').hidden = true;
  $('atas-livro').hidden = false;
  ataAtual = null; coletarPassoAta = null;
}

function novaAta() {
  return { tipo: 'conselho', ministerioId: '', titulo: '', data: diaIso(new Date()), local: '', horaInicio: '', horaFim: '',
    presidente: '', secretario: '', status: 'rascunho', presentes: [], ausentes: [], pauta: [], encaminhamentos: [],
    observacoes: '', sigilosa: false, anexos: [], historico: [] };
}

async function abrirAta(id, passo = null) {
  try { ataAtual = id ? await api('GET', `/api/atas/${id}`) : novaAta(); }
  catch (e) { mensagem($('atas-resultado'), e.message, false); return; }
  passoAta = passo; coletarPassoAta = null;
  $('atas-livro').hidden = true;
  $('ata-pagina').hidden = false;
  renderPaginaAta();
  $('ata-pagina').scrollIntoView({ block: 'start' });
}

/** Grava o que mudou no passo aberto. A ata nova é criada ao sair do primeiro passo. */
async function salvarPassoAta({ criar = true } = {}) {
  if (!coletarPassoAta || !ataAtual) return true;
  const dados = coletarPassoAta();
  const vazio = (v) => (Array.isArray(v) ? [] : v === false ? false : '');
  const mudou = Object.entries(dados).some(([k, v]) => JSON.stringify(v ?? vazio(v)) !== JSON.stringify(ataAtual[k] ?? vazio(v)));
  if (ataAtual.id ? !mudou : !(criar || mudou)) return true;
  try {
    const salva = await api(ataAtual.id ? 'PUT' : 'POST', ataAtual.id ? `/api/atas/${ataAtual.id}` : '/api/atas',
      ataAtual.id ? dados : { ...novaAta(), ...ataAtual, ...dados });
    ataAtual = salva;
    atualizarAtas();
    return true;
  } catch (e) { mensagem($('ata-passo-resultado'), e.message, false); return false; }
}

async function irPassoAta(id) {
  if (!(await salvarPassoAta())) return;
  passoAta = id;
  renderPaginaAta();
  $('ata-passo').scrollIntoView({ behavior: 'smooth', block: 'start' });
}

/** Relê a ata do servidor depois de uma ação (finalizar, aprovar, anexar…). */
async function recarregarAta({ sugerir = false } = {}) {
  ataAtual = await api('GET', `/api/atas/${ataAtual.id}`);
  if (sugerir) passoAta = null;
  renderPaginaAta();
  atualizarAtas();
}

/** Botão de ação do passo: erros aparecem no próprio passo. */
function acaoAta(texto, fn, classe) {
  return botao(texto, async () => {
    try { await fn(); } catch (e) { mensagem($('ata-passo-resultado'), e.message, false); }
  }, classe);
}

function renderPaginaAta() {
  const a = ataAtual;
  const situacao = situacaoPassosAta(a);
  if (!passoAta) passoAta = passoSugeridoAta(a, situacao);
  $('ata-p-estado').textContent = !a.id ? 'Nova ata' : [situacaoAta(a), a.sigilosa ? 'Sigilosa' : ''].filter(Boolean).join(' · ');
  $('ata-p-titulo').textContent = a.id ? tituloAta(a) : 'Nova ata';
  $('ata-p-sub').textContent = [tiposAta[a.tipo], a.ministerio, dataAta(a.data), a.local].filter(Boolean).join(' · ');

  const indice = PASSOS_ATA.findIndex((p) => p.id === passoAta);
  $('ata-trilha').replaceChildren(...PASSOS_ATA.map((p, i) => {
    const s = situacao[p.id];
    const b = el('button', { type: 'button', class: `bz-pa ${s.st}${i === indice ? ' atual' : ''}`, 'aria-current': i === indice ? 'step' : null },
      el('span', { class: 'bz-bola', 'aria-hidden': 'true' }, s.st === 'feito' ? '✓' : String(i + 1)),
      el('span', { class: 'bz-pa-nome' }, p.nome),
      el('span', { class: 'bz-pa-st' }, s.resumo));
    b.addEventListener('click', () => irPassoAta(p.id));
    return el('li', {}, b);
  }));

  const p = PASSOS_ATA[indice], s = situacao[p.id];
  const [classe, rotulo] = ROTULO_PASSO_ATA[s.st];
  $('ata-passo-titulo').textContent = `${indice + 1}. ${p.nome}`;
  $('ata-passo-texto').textContent = p.texto;
  $('ata-passo-pill').replaceChildren(el('span', { class: `bz-pill ${classe}` }, rotulo));
  $('ata-passo-falta').replaceChildren(...s.falta.map(([ok, texto]) => el('li', { class: ok ? 'ok' : '' },
    el('span', { class: 'bz-chk', 'aria-hidden': 'true' }, ok ? '✓' : ''), el('span', {}, texto))));
  $('ata-passo-resultado').textContent = '';
  const anterior = PASSOS_ATA[indice - 1], proximo = PASSOS_ATA[indice + 1];
  $('ata-passo-voltar').hidden = !anterior;
  $('ata-passo-voltar').textContent = anterior ? `← ${anterior.nome}` : '';
  $('ata-passo-proximo').hidden = !proximo;
  $('ata-passo-proximo').textContent = proximo ? `Próximo: ${proximo.nome} →` : '';

  coletarPassoAta = null;
  const corpo = $('ata-passo-corpo');
  corpo.replaceChildren();
  const editavel = a.status !== 'aprovada';
  if (['reuniao', 'presenca', 'pauta', 'encaminhamentos'].includes(p.id) && !editavel) {
    corpo.append(el('p', { class: 'dica' }, 'Ata aprovada: o texto não muda mais. Correções entram como retificação, no passo Aprovação.'),
      leituraAta(a, p.id));
    return;
  }
  if (p.id !== 'reuniao' && !a.id) {
    corpo.append(el('p', { class: 'dica' }, 'Comece pelo passo Reunião: a ata é criada ao sair dele.'));
    return;
  }
  ({ reuniao: passoReuniaoAta, presenca: passoPresencaAta, pauta: passoPautaAta, encaminhamentos: passoEncaminhamentosAta,
    finalizar: passoFinalizarAta, aprovacao: passoAprovacaoAta, assinaturas: passoAssinaturasAta, enviar: passoEnviarAta })[p.id](corpo, a);
}

function passoReuniaoAta(corpo, atual) {
  const form = el('div', { class: 'casa-form' });
  const numerada = Number.isInteger(atual.numero);
  const tipo = campoAta('Tipo de reunião', atual.tipo || 'conselho', { opcoes: Object.entries(tiposAta) });
  if (numerada) tipo.input.disabled = true;
  // Só os ministérios de que a pessoa participa (ou todos, para quem vê todos); a ata fica só para eles.
  const podeUsar = atasMinisterios.filter((m) => !m.fixo && (m.podeAtas || m.id === atual?.ministerioId));
  const ministerio = campoAta('Ministério', atual.ministerioId || '', {
    opcoes: [['', 'Escolha…'], ...podeUsar.map((m) => [m.id, m.nome])] });
  const avisoMinisterio = el('p', { class: 'dica largo', style: 'margin:0' });
  const titulo = campoAta('Título', atual.titulo, { max: 160, largo: true });
  const data = campoAta('Data', atual.data || diaIso(new Date()), { tipo: 'date', obrigatorio: true });
  const local = campoAta('Local', atual.local, { max: 120 });
  const inicio = campoAta('Início', atual.horaInicio, { tipo: 'time' });
  const fim = campoAta('Término', atual.horaFim, { tipo: 'time' });
  const presidente = campoAta('Quem presidiu', atual.presidente, { max: 120 });
  const secretario = campoAta('Secretário(a)', atual.secretario, { max: 120 });
  for (const c of [presidente, secretario]) c.input.setAttribute('list', 'ata-responsaveis');
  const sigilosa = el('input', { type: 'checkbox' });
  sigilosa.checked = !!atual.sigilosa;
  const rotuloSigilo = el('label', { class: 'largo ata-check' }, sigilosa,
    ' Ata sigilosa (só pastor e administrador veem; ex.: disciplina, assuntos pessoais)');
  if (!pode('atasSigilosas')) rotuloSigilo.hidden = true;

  function ajustarTipo() {
    const formal = tiposAtaFormais.has(tipo.input.value);
    const outra = tipo.input.value === 'outra';
    ministerio.label.hidden = formal;
    ministerio.input.options[0].textContent = outra ? 'Sem ministério (todos com acesso às atas veem)' : 'Escolha…';
    const fixo = formal ? atasMinisterios.find((m) => m.id === tipo.input.value) : null;
    avisoMinisterio.textContent = formal
      ? `Só quem participa do ${fixo?.nome || tiposAta[tipo.input.value]} vê esta ata${fixo && !fixo.podeAtas ? ' — e você não participa dele' : ''}.`
      : 'Só quem participa do ministério escolhido vê a ata (além de quem vê todos os ministérios).';
    titulo.label.firstChild.textContent = formal ? 'Título (opcional — a ata recebe número ao finalizar)' : 'Título';
  }
  tipo.input.addEventListener('change', ajustarTipo);
  ajustarTipo();
  form.append(tipo.label, ministerio.label, avisoMinisterio, titulo.label, data.label, local.label, inicio.label, fim.label,
    presidente.label, secretario.label, rotuloSigilo,
    el('datalist', { id: 'ata-responsaveis' }, ...atasPessoas.map((p) => el('option', { value: p.nome }))));
  corpo.append(form);
  if (atual.id && atual.status === 'rascunho' && !numerada) {
    corpo.append(el('div', { class: 'bz-passo-acoes' }, acaoAta('Excluir rascunho', async () => {
      if (!confirm('Excluir este rascunho e seus anexos? Não dá para desfazer.')) return;
      await api('DELETE', `/api/atas/${atual.id}`); mostrarLivroAtas(); await atualizarAtas();
    })));
  }
  coletarPassoAta = () => {
    const dados = {
      tipo: tipo.input.value, ministerioId: tiposAtaFormais.has(tipo.input.value) ? '' : ministerio.input.value,
      titulo: titulo.input.value.trim(),
      data: data.input.value, local: local.input.value.trim(), horaInicio: inicio.input.value, horaFim: fim.input.value,
      presidente: presidente.input.value.trim(), secretario: secretario.input.value.trim(),
    };
    if (pode('atasSigilosas')) dados.sigilosa = sigilosa.checked;
    return dados;
  };
}

/** Quem participa do conselho, da diretoria, da assembleia ou do ministério da ata. */
async function participantesAta(dono) {
  if (!dono) return [];
  if (!participantesAtaCache.has(dono)) {
    participantesAtaCache.set(dono, await api('GET', `/api/atas/participantes/${encodeURIComponent(dono)}`).catch(() => []));
  }
  return participantesAtaCache.get(dono);
}

async function passoPresencaAta(corpo, a) {
  const dono = tiposAtaFormais.has(a.tipo) ? a.tipo : a.ministerioId;
  const carregando = el('p', { class: 'dica' }, 'Carregando quem participa…');
  corpo.append(carregando);
  const participantes = await participantesAta(dono);
  if (ataAtual !== a || passoAta !== 'presenca') return; // a pessoa já saiu do passo
  carregando.remove();
  const chave = (s) => String(s || '').toLocaleLowerCase('pt-BR');
  const eParticipante = (p) => participantes.some((x) => (p.membroId && x.id === p.membroId) || chave(x.nome) === chave(p.nome));

  if (!participantes.length) {
    // Sem lista do ministério (outra reunião ou ministério sem pessoas): escolhe ou digita os nomes.
    const presentes = seletorPessoas('Presentes', a.presentes);
    const ausentes = seletorPessoas('Ausentes', a.ausentes, { comJustificativa: true });
    corpo.append(el('div', { class: 'casa-form' }, presentes.bloco, ausentes.bloco));
    coletarPassoAta = () => ({ presentes: presentes.valor(), ausentes: ausentes.valor() });
    return;
  }

  const marcados = new Set(participantes.filter((x) => (a.presentes || []).some((p) => (p.membroId && p.membroId === x.id) || chave(p.nome) === chave(x.nome))).map((x) => x.id));
  const justificativas = new Map((a.ausentes || []).map((p) => [p.membroId || chave(p.nome), p.justificativa || '']));
  const ausentesDeFora = (a.ausentes || []).filter((p) => !eParticipante(p));
  const chips = el('div', { class: 'ata-presenca', role: 'group', 'aria-label': 'Quem veio' });
  const contagem = el('p', { class: 'dica', role: 'status' });
  const listaAusentes = el('div', { class: 'ata-ausentes' });
  function desenhar() {
    chips.replaceChildren(...participantes.map((x) => {
      const sim = marcados.has(x.id);
      return el('button', { type: 'button', class: `ata-chip-toque${sim ? ' sim' : ''}`, 'aria-pressed': String(sim),
        onclick: () => { if (sim) marcados.delete(x.id); else marcados.add(x.id); desenhar(); } }, sim ? `✓ ${x.nome}` : x.nome);
    }));
    contagem.textContent = `${marcados.size} de ${participantes.length} presentes`;
    const faltaram = marcados.size ? participantes.filter((x) => !marcados.has(x.id)) : [];
    listaAusentes.replaceChildren(...(faltaram.length ? [el('strong', {}, 'Ausentes'), ...faltaram.map((x) => {
      const campo = el('input', { type: 'text', maxlength: 300, placeholder: 'Justificativa (opcional)', value: justificativas.get(x.id) || justificativas.get(chave(x.nome)) || '' });
      campo.addEventListener('input', () => justificativas.set(x.id, campo.value));
      return el('label', { class: 'ata-ausente' }, x.nome, campo);
    })] : []));
  }
  desenhar();
  const extras = seletorPessoas('Outras pessoas presentes (convidados, visitantes)', (a.presentes || []).filter((p) => !eParticipante(p)));
  corpo.append(el('div', { class: 'bz-passo-acoes' },
    botao('Marcar todos', () => { participantes.forEach((x) => marcados.add(x.id)); desenhar(); }, 'secundario pequeno'),
    botao('Desmarcar todos', () => { marcados.clear(); desenhar(); }, 'secundario pequeno'), contagem),
    chips, listaAusentes, el('div', { class: 'casa-form' }, extras.bloco));
  coletarPassoAta = () => {
    const presentes = [...participantes.filter((x) => marcados.has(x.id)).map((x) => ({ membroId: x.id, nome: x.nome })), ...extras.valor()];
    const ausentes = marcados.size ? participantes.filter((x) => !marcados.has(x.id)).map((x) => {
      const j = (justificativas.get(x.id) ?? justificativas.get(chave(x.nome)) ?? '').trim();
      return { membroId: x.id, nome: x.nome, ...(j ? { justificativa: j } : {}) };
    }) : (a.ausentes || []).filter(eParticipante);
    return { presentes, ausentes: [...ausentes, ...ausentesDeFora] };
  };
}

function passoPautaAta(corpo, a) {
  const pauta = blocoPauta(a.pauta?.length ? a.pauta : [{}]);
  corpo.append(el('div', { class: 'casa-form' }, pauta.bloco));
  coletarPassoAta = () => ({ pauta: pauta.valor() });
}

function passoEncaminhamentosAta(corpo, a) {
  const encaminhamentos = blocoEncaminhamentos(a.encaminhamentos);
  const observacoes = campoAta('Observações', a.observacoes, { tipo: 'textarea', largo: true, max: 10000 });
  corpo.append(el('div', { class: 'casa-form' }, encaminhamentos.bloco, observacoes.label));
  coletarPassoAta = () => ({ encaminhamentos: encaminhamentos.valor(), observacoes: observacoes.input.value.trim() });
}

/** A ata para ler: inteira (revisão) ou só a parte de um passo. */
function leituraAta(a, parte = 'tudo') {
  const caixa = el('div', { class: 'ata-leitura' });
  const tudo = parte === 'tudo';
  if (tudo || parte === 'reuniao') {
    const dados = [
      ['Data', [dataAta(a.data), [a.horaInicio, a.horaFim].filter(Boolean).join(' às ')].filter(Boolean).join(', ')],
      ['Local', a.local], ['Ministério', a.ministerio], ['Presidência', a.presidente], ['Secretaria', a.secretario],
    ].filter(([, v]) => v);
    caixa.append(el('dl', { class: 'ata-dados' }, ...dados.flatMap(([k, v]) => [el('dt', {}, k), el('dd', {}, v)])));
  }
  if (tudo || parte === 'presenca') {
    if (a.presentes?.length) caixa.append(el('p', {}, el('strong', {}, `Presentes (${a.presentes.length}): `), a.presentes.map((p) => p.nome).join(', ')));
    if (a.ausentes?.length) caixa.append(el('p', {}, el('strong', {}, `Ausentes (${a.ausentes.length}): `),
      a.ausentes.map((p) => p.justificativa ? `${p.nome} (${p.justificativa})` : p.nome).join(', ')));
  }
  if ((tudo || parte === 'pauta') && a.pauta?.length) {
    if (tudo) caixa.append(el('h3', {}, 'Pauta'));
    a.pauta.forEach((p, i) => caixa.append(el('div', { class: 'ata-item' },
      el('strong', {}, `${i + 1}. ${p.titulo}`),
      p.discussao ? el('p', { class: 'ata-texto' }, p.discussao) : null,
      p.deliberacao ? el('p', { class: 'ata-deliberacao' }, `Deliberação: ${p.deliberacao}`) : null)));
  }
  if (tudo || parte === 'encaminhamentos') {
    if (a.encaminhamentos?.length) {
      if (tudo) caixa.append(el('h3', {}, 'Encaminhamentos'));
      caixa.append(el('ul', {}, ...a.encaminhamentos.map((e) => el('li', {}, e.descricao,
        el('small', { class: 'dica' }, ` — ${[e.responsavel, e.prazo ? `até ${dataAta(e.prazo)}` : ''].filter(Boolean).join(', ')}`)))));
    }
    if (a.observacoes) caixa.append(el('h3', {}, 'Observações'), el('p', { class: 'ata-texto' }, a.observacoes));
  }
  if (tudo && a.retificacoes?.length) {
    caixa.append(el('h3', {}, 'Retificações'));
    for (const r of a.retificacoes) caixa.append(el('p', {}, el('strong', {}, `${new Date(r.em).toLocaleDateString('pt-BR')} (${r.por}): `), r.texto));
  }
  if (!caixa.children.length) caixa.append(el('p', { class: 'dica' }, 'Nada registrado.'));
  return caixa;
}

const pdfAta = (a) => acaoAta(a.status === 'rascunho' ? 'Baixar PDF do rascunho' : 'Baixar PDF',
  () => baixarArquivo(`/api/atas/${a.id}/pdf`, `ata-${a.data}.pdf`), 'secundario pequeno');

function passoFinalizarAta(corpo, a) {
  const formal = tiposAtaFormais.has(a.tipo);
  corpo.append(el('div', { class: 'bz-passo-acoes' },
    a.status === 'rascunho' ? acaoAta(formal ? 'Finalizar e numerar' : 'Finalizar', async () => {
      if (!confirm(formal ? 'Finalizar a ata? Ela recebe o próximo número do livro de atas.' : 'Finalizar a ata?')) return;
      await api('POST', `/api/atas/${a.id}/finalizar`); await recarregarAta({ sugerir: true });
    }, 'pequeno') : null,
    a.status === 'finalizada' ? acaoAta('Voltar para rascunho', async () => {
      await api('POST', `/api/atas/${a.id}/reabrir`); await recarregarAta();
    }, 'secundario pequeno') : null,
    pdfAta(a)),
  a.status === 'finalizada' ? el('p', { class: 'dica' }, 'Ainda dá para corrigir nos passos 1 a 4 até a aprovação. Voltar para rascunho mantém o número.') : null,
  leituraAta(a));
}

function passoAprovacaoAta(corpo, a) {
  if (!tiposAtaFormais.has(a.tipo)) {
    corpo.append(el('p', { class: 'dica' }, 'Só atas de conselho, diretoria e assembleia passam por aprovação. Siga para Assinaturas.'));
    return;
  }
  if (a.status === 'rascunho') { corpo.append(el('p', { class: 'dica' }, 'Finalize a ata no passo 5 antes de registrar a aprovação.')); return; }
  if (a.status === 'finalizada') {
    const form = el('form', { class: 'casa-form' });
    const data = campoAta('Data da reunião que aprovou', diaIso(new Date()), { tipo: 'date', obrigatorio: true });
    const outras = atasLista.filter((x) => x.id !== a.id && x.tipo === a.tipo && x.data >= a.data);
    const naAta = campoAta('Aprovada na ata (opcional)', '', { opcoes: [['', '—'], ...outras.map((x) => [x.id, tituloAta(x)])] });
    form.append(data.label, naAta.label, el('div', { class: 'dialogo-acoes largo' }, el('button', { type: 'submit', class: 'botao pequeno' }, 'Registrar aprovação')));
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      try {
        await api('POST', `/api/atas/${a.id}/aprovar`, { data: data.input.value, naAtaId: naAta.input.value });
        await recarregarAta({ sugerir: true });
      } catch (ex) { mensagem($('ata-passo-resultado'), ex.message, false); }
    });
    corpo.append(el('p', { class: 'dica' }, 'Depois de aprovada, a ata não pode mais ser editada; correções entram como retificação.'), form);
    return;
  }
  // Aprovada: só retificação.
  const form = el('form', { class: 'casa-form' });
  const texto = campoAta('Retificação', '', { tipo: 'textarea', obrigatorio: true, largo: true, max: 4000 });
  texto.input.placeholder = 'Ex.: No item 2, onde se lê "R$ 5.000", leia-se "R$ 5.500".';
  form.append(texto.label, el('div', { class: 'dialogo-acoes largo' }, el('button', { type: 'submit', class: 'botao pequeno' }, 'Registrar retificação')));
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    try {
      await api('POST', `/api/atas/${a.id}/retificar`, { texto: texto.input.value.trim() });
      await recarregarAta();
      mensagem($('ata-passo-resultado'), 'Retificação registrada. Ela aparece no fim da ata e no PDF.');
    } catch (ex) { mensagem($('ata-passo-resultado'), ex.message, false); }
  });
  corpo.append(el('p', { class: 'dica' }, `Aprovada em ${dataAta(a.aprovadaEm)}. Achou um erro? O texto original fica como está; a retificação aparece no fim da ata e no PDF.`),
    form, ...(a.retificacoes?.length ? [el('h3', {}, 'Retificações'), ...a.retificacoes.map((r) =>
      el('p', {}, el('strong', {}, `${new Date(r.em).toLocaleDateString('pt-BR')} (${r.por}): `), r.texto))] : []));
}

function passoAssinaturasAta(corpo, a) {
  const anexos = el('div', { class: 'lista' });
  const desenharAnexos = () => anexos.replaceChildren(...((a.anexos || []).length ? a.anexos.map((nome) => el('div', { class: 'item' },
    el('span', { class: 'conteudo' }, nome.endsWith('.pdf') ? 'PDF' : 'Foto'),
    acaoAta(nome.endsWith('.pdf') ? 'Abrir PDF' : 'Abrir foto', async () => {
      const url = await urlAutenticada(`/api/atas/anexos/${nome}`);
      if (url) window.open(url, '_blank', 'noopener'); else throw new Error('Anexo não encontrado.');
    }),
    a.status !== 'aprovada' ? acaoAta('Remover', async () => {
      if (!confirm('Remover este anexo?')) return;
      await api('DELETE', `/api/atas/${a.id}/anexos/${nome}`);
      await recarregarAta();
    }) : null)) : [el('p', { class: 'dica' }, 'Nenhum arquivo ainda.')]));
  desenharAnexos();
  const arquivo = el('input', { type: 'file', accept: 'image/jpeg,image/png,application/pdf' });
  arquivo.addEventListener('change', async () => {
    const f = arquivo.files[0]; if (!f) return;
    if (f.size > 15 * 1024 * 1024) { mensagem($('ata-passo-resultado'), 'Arquivo maior que 15 MB.', false); return; }
    try {
      await api('POST', `/api/atas/${a.id}/anexos`, f, { bruto: true, tipo: f.type });
      await recarregarAta();
      mensagem($('ata-passo-resultado'), 'Arquivo guardado.');
    } catch (e) { mensagem($('ata-passo-resultado'), e.message, false); }
    arquivo.value = '';
  });
  corpo.append(el('div', { class: 'bz-passo-acoes' }, pdfAta(a)),
    el('p', { class: 'dica' }, 'Imprima o PDF, colha as assinaturas e guarde aqui a foto ou o arquivo escaneado.'),
    anexos, el('label', {}, 'Anexar foto ou PDF (até 15 MB)', arquivo));
}

function passoEnviarAta(corpo, a) {
  if (a.status === 'rascunho') { corpo.append(el('p', { class: 'dica' }, 'Finalize a ata no passo 5 antes de enviar.')); return; }
  // Envio por e-mail.
  const form = el('form', { class: 'casa-form' });
  const comEmail = (a.presentes || []).filter((p) => atasPessoas.find((x) => x.id === p.membroId)?.temEmail).length;
  const presentes = el('input', { type: 'checkbox' });
  presentes.checked = comEmail > 0;
  const outros = campoAta('Outros e-mails (separados por vírgula)', '', { largo: true });
  const recado = campoAta('Recado (opcional)', '', { tipo: 'textarea', largo: true, max: 2000 });
  recado.input.rows = 3;
  const sigilo = el('input', { type: 'checkbox' });
  form.append(
    el('label', { class: 'largo ata-check' }, presentes, ` Presentes com e-mail no cadastro (${comEmail} de ${(a.presentes || []).length})`),
    outros.label, recado.label,
    a.sigilosa ? el('label', { class: 'largo ata-check' }, sigilo, ' Esta ata é sigilosa. Confirmo que os destinatários podem recebê-la.') : null,
    el('p', { class: 'largo dica' }, 'A ata vai em PDF anexo, com os destinatários em cópia oculta.'),
    el('div', { class: 'dialogo-acoes largo' }, el('button', { type: 'submit', class: 'botao pequeno' }, 'Enviar por e-mail')));
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    mensagem($('ata-passo-resultado'), 'Enviando…');
    try {
      const r = await api('POST', `/api/atas/${a.id}/email`, {
        incluirPresentes: presentes.checked,
        outros: outros.input.value.split(/[,;\s]+/).map((s) => s.trim()).filter(Boolean),
        mensagem: recado.input.value.trim(),
        confirmarSigilo: sigilo.checked,
      });
      await recarregarAta();
      mensagem($('ata-passo-resultado'), `Ata enviada para ${r.destinatarios} ${r.destinatarios === 1 ? 'pessoa' : 'pessoas'}.`);
    } catch (ex) { mensagem($('ata-passo-resultado'), ex.message, false); }
  });
  corpo.append(el('h3', {}, 'Enviar por e-mail'), form);

  // Encaminhamentos: marcar conforme forem cumpridos.
  corpo.append(el('h3', {}, 'Encaminhamentos'));
  if (!a.encaminhamentos?.length) corpo.append(el('p', { class: 'dica' }, 'Esta ata não tem encaminhamentos.'));
  for (const e of a.encaminhamentos || []) {
    const marca = el('input', { type: 'checkbox' });
    marca.checked = !!e.concluido;
    marca.addEventListener('change', async () => {
      try { await api('PUT', `/api/atas/${a.id}/encaminhamentos/${e.id}`, { concluido: marca.checked }); await recarregarAta(); }
      catch (ex) { mensagem($('ata-passo-resultado'), ex.message, false); marca.checked = !marca.checked; }
    });
    corpo.append(el('label', { class: 'ata-check' }, marca,
      ` ${e.descricao}`, el('small', {}, ` — ${[e.responsavel, e.prazo ? `até ${dataAta(e.prazo)}` : ''].filter(Boolean).join(', ')}`)));
  }
  corpo.append(el('details', { class: 'ata-historico' }, el('summary', {}, 'Histórico da ata'),
    ...(a.historico || []).map((h) => el('p', { class: 'dica' },
      `${new Date(h.em).toLocaleString('pt-BR')} — ${h.acao} por ${h.por}${h.numero ? ` (nº ${h.numero})` : ''}`))));
}

$('ata-voltar').addEventListener('click', async () => {
  if (!(await salvarPassoAta({ criar: false }))) return;
  mostrarLivroAtas();
});
$('ata-p-nova').addEventListener('click', async () => {
  if (!(await salvarPassoAta({ criar: false }))) return;
  abrirAta(null);
});
$('ata-passo-voltar').addEventListener('click', () => {
  const i = PASSOS_ATA.findIndex((p) => p.id === passoAta);
  if (i > 0) irPassoAta(PASSOS_ATA[i - 1].id);
});
$('ata-passo-proximo').addEventListener('click', () => {
  const i = PASSOS_ATA.findIndex((p) => p.id === passoAta);
  if (i < PASSOS_ATA.length - 1) irPassoAta(PASSOS_ATA[i + 1].id);
});
