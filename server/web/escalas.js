// Aba Escalas do painel: cultos do mês com as escalas que a conta pode ver (pastoral, louvor,
// infantil, recepção). O servidor só manda as escalas visíveis; as abas seguem d.escalas.
// Carregado depois do painel.js (usa api, el, botao, mensagem, abrirDialogo, pode e o mapa carregar).

const escala = {
  mes: null, // 'aaaa-mm'
  tipo: null, // id de TIPOS_ESCALA (horarios-escalas.js)
  dados: null, // resposta de GET /api/escalas
};

const NOMES_ESCALA = Object.fromEntries(TIPOS_ESCALA.map((t) => [t.id, t.nome]));

/** Quem aparece na lista para escalar em cada escala (mesma regra de podeServir, no diako_core). */
const DICA_ESCALAR = {
  pastoral: 'A lista mostra quem tem o ministério Pastoral ou Liderança, ou a função de pastor, presbítero, diácono ou evangelista na ficha.',
  louvor: 'A lista mostra quem tem o ministério Louvor (ou Música) na ficha. Pode marcar mais de uma pessoa.',
  infantil: 'A lista mostra quem tem o ministério Infantil (ou Kids, Crianças) na ficha. Pode marcar mais de uma pessoa.',
  recepcao: 'A lista mostra quem tem o ministério Recepção (ou Acolhimento) na ficha. Pode marcar mais de uma pessoa.',
};

/** Escala que abre: a atual, se ainda visível; senão a primeira que a conta monta; senão a primeira que vê. */
function escolherTipo(d) {
  const ids = d.escalas.map((t) => t.id);
  if (ids.includes(escala.tipo)) return escala.tipo;
  return ids.find((id) => d.pode[id]) || ids[0] || null;
}

const mesIso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
const comMaiuscula = (s) => s.charAt(0).toUpperCase() + s.slice(1);
const nomeMes = (mes) => new Date(mes + '-15T12:00:00').toLocaleDateString('pt-BR', { month: 'long' });

function mudarMes(delta) {
  const [a, m] = escala.mes.split('-').map(Number);
  escala.mes = mesIso(new Date(a, m - 1 + delta, 1));
  carregarEscalas();
}

$('escala-anterior').addEventListener('click', () => mudarMes(-1));
$('escala-proximo').addEventListener('click', () => mudarMes(1));
$('escala-abas').addEventListener('click', (e) => {
  const b = e.target.closest('[data-escala]');
  if (!b) return;
  escala.tipo = b.dataset.escala;
  desenharEscala();
});

async function carregarEscalas() {
  if (!escala.mes) escala.mes = mesIso(new Date());
  try {
    escala.dados = await api('GET', '/api/escalas?mes=' + escala.mes);
    escala.nomesGrade = nomesDaGrade(escala.dados.cultos);
    desenharEscala();
  } catch (err) {
    console.error('Falha ao carregar ou desenhar a escala:', err);
    mensagem($('resultado-escala'), err.message, false);
  }
}
carregar.escalas = carregarEscalas;

/** Funções que viram colunas no mês: a Santa Ceia só se algum culto for de ceia. */
function colunasDoMes(d, tipo) {
  const todas = new Set(d.cultos.flatMap((c) => c.funcoes[tipo]));
  return tipoEscala(tipo).funcoes.filter((f) => todas.has(f));
}

function desenharEscala() {
  if (!escala.dados) return;
  const tipo = escala.tipo = escolherTipo(escala.dados);
  $('escala-abas').replaceChildren(...escala.dados.escalas.map((t) => el('button', {
    type: 'button', role: 'tab', 'data-escala': t.id, 'aria-selected': String(t.id === tipo),
  }, t.nome)));
  $('escala-titulo').textContent = comMaiuscula(escala.dados.titulo);
  $('resultado-escala').textContent = '';
  // Sem nenhuma escala liberada: só o aviso (as permissões de ver ficam em Usuários e acessos › Perfis).
  $('escala-sem-acesso').hidden = !!tipo;
  if (!tipo) {
    for (const id of ['escala-vazia', 'escala-conteudo', 'escala-repetir', 'escala-extra', 'escala-indisponivel',
      'escala-ver-indisponibilidades', 'escala-imprimir', 'escala-imagem']) $(id).hidden = true;
    return;
  }
  const d = { ...escala.dados, cultos: cultosDaEscala(escala.dados.cultos, tipo) };
  const podeTipo = d.pode[tipo];
  const algum = TIPOS_ESCALA.some((t) => d.pode[t.id]);

  const [a, m] = escala.mes.split('-').map(Number);
  const anterior = mesIso(new Date(a, m - 2, 1));
  $('escala-repetir').textContent = 'Repetir ' + nomeMes(anterior);
  $('escala-repetir').hidden = !podeTipo || d.cultos.length === 0;
  $('escala-extra').hidden = !d.pode.cultos;
  $('escala-indisponivel').hidden = !algum;
  $('escala-ver-indisponibilidades').hidden = !algum;
  $('escala-imprimir').hidden = d.cultos.length === 0;
  $('escala-imagem').hidden = d.cultos.length === 0;

  const vazio = d.cultos.length === 0;
  $('escala-vazia').hidden = !vazio;
  $('escala-conteudo').hidden = vazio;
  $('escala-vazia-mes').textContent = d.titulo;
  $('escala-gerar').hidden = !d.pode.cultos || !d.horariosConfigurados;
  $('escala-sem-horarios').hidden = d.horariosConfigurados;
  if (vazio) return;

  const colunas = colunasDoMes(d, tipo);
  let preenchidas = 0, total = 0;
  for (const c of d.cultos) {
    for (const f of c.funcoes[tipo]) {
      total++;
      if ((c[tipo][f] || []).length) preenchidas++;
    }
  }
  const avisos = d.avisos[tipo];
  $('escala-resumo').replaceChildren(
    el('span', {}, el('strong', {}, String(d.cultos.length)), d.cultos.length === 1 ? ' culto no mês' : ' cultos no mês'),
    el('span', {}, el('strong', {}, String(preenchidas)), ` de ${total} funções preenchidas`),
    avisos.length ? el('button', {
      type: 'button', class: 'alerta', 'aria-haspopup': 'dialog',
      'aria-controls': 'dlg-avisos-escala', onclick: abrirAvisosEscala,
    }, `${avisos.length} ${avisos.length === 1 ? 'aviso' : 'avisos'}`) : null);

  // Um cartão por culto, agrupados por semana (cada semana com a chave Em elaboração | Firme):
  // equipe em quantas colunas couberem, músicas ao lado (louvor) e observações no rodapé.
  const semanas = new Map(); // segunda-feira → cultos, na ordem do mês
  for (const c of d.cultos) {
    const semana = segundaDaSemanaEscala(c.data);
    semanas.set(semana, [...(semanas.get(semana) || []), c]);
  }
  const blocos = [...semanas].map(([semana, cultos]) => el('section', { class: 'escala-semana' },
    faixaSemana(semana, tipo, podeTipo),
    el('div', { class: 'escala-semana-cultos' }, ...cultos.map((c) => cartaoCulto(c, semanaFirme(semana, tipo))))));
  function cartaoCulto(c, firme) {
    const funcoes = colunas.filter((f) => c.funcoes[tipo].includes(f));
    const cheias = funcoes.filter((f) => (c[tipo][f] || []).length).length;
    const obs = (c.observacoes || {})[tipo];
    const interna = (c.observacoesInternas || {})[tipo]; // só chega do servidor para quem monta esta escala
    const acao = (texto, fn) => el('button', { type: 'button', class: 'link', onclick: fn }, texto);
    return el('article', { class: 'culto-cartao' + (firme ? '' : ' em-elaboracao') + (tipo === 'louvor' ? ' com-musicas' : ''), 'aria-label': `${c.rotulo} · ${c.horaTexto}` },
      el('div', { class: 'culto-lado' },
        el('div', { class: 'culto-data' }, c.rotulo, el('span', {}, c.horaTexto)),
        el('div', { class: 'sub' }, c.nome + (c.tema && tipo === 'pastoral' ? ' · ' + c.tema : '')),
        c.ceia ? el('span', { class: 'ceia' }, 'Santa Ceia') : null,
        el('div', { class: 'sub culto-preenchido' }, `${cheias} de ${funcoes.length} ${funcoes.length === 1 ? 'função' : 'funções'}`),
        el('div', { class: 'culto-acoes' },
          podeTipo ? acao(obs || interna ? 'Editar observações' : 'Observações', () => abrirObservacao(c, tipo)) : null,
          d.pode.cultos ? acao('Editar culto', () => abrirCulto(c)) : null,
          acao('Avisar o grupo', () => abrirAvisarGrupo(c.id)))),
      el('div', { class: 'culto-equipe' }, ...funcoes.map((f) => el('div', { class: 'culto-funcao' },
        el('span', { class: 'culto-funcao-nome' }, f), celulaEscala(c, tipo, f, podeTipo)))),
      tipo === 'louvor' ? musicasDoCartao(c, d.pode.louvor) : null,
      obs || interna ? el('div', { class: 'culto-rodape' },
        obs ? el('div', { class: 'obs-culto' + ((c.observacoesDestaque || []).includes(tipo) ? ' obs-alerta' : ''), title: 'Observação desta escala' }, '📝 ' + obs) : null,
        interna ? el('div', { class: 'obs-culto obs-interna', title: 'Observação interna: não aparece para a escala' }, '🔒 ' + interna) : null) : null);
  }
  $('escala-grade').replaceChildren(...blocos);

  $('escala-avisos').replaceChildren(...elementosAvisosEscala(avisos));

  $('escala-indisponiveis').replaceChildren(...(d.indisponibilidades.length ? [
    el('h3', { style: 'font-size:15px;margin:18px 0 8px' }, 'Indisponíveis no mês'),
    ...d.indisponibilidades.map((i) => el('div', { class: 'par', style: 'display:flex;align-items:center;gap:8px;margin-bottom:6px' },
      el('span', { style: 'flex:1' }, `${i.nome}: ${periodo(i.de, i.ate)}${i.motivo ? ' · ' + i.motivo : ''}`),
      algum ? botao('Remover', async () => {
        if (!confirm(`Remover a indisponibilidade de ${i.nome}?`)) return;
        await api('DELETE', '/api/escalas/indisponibilidades/' + i.id).catch((err) => mensagem($('resultado-escala'), err.message, false));
        carregarEscalas();
      }) : null)),
  ] : []));
}

function elementosAvisosEscala(avisos) {
  return avisos.length
    ? avisos.map((av) => el('div', { class: 'escala-aviso ' + av.tipo },
      el('span', { class: 'marca', 'aria-hidden': 'true' }, '!'),
      el('div', {}, el('div', { style: 'font-weight:600' }, av.titulo), el('div', { class: 'texto' }, av.texto))))
    : [el('p', { class: 'dica', style: 'margin:0' }, 'Nenhum aviso: escala completa e sem conflitos.')];
}

function abrirAvisosEscala() {
  const d = escala.dados;
  if (!d) return;
  $('avisos-escala-titulo').textContent = `Avisos da escala · ${NOMES_ESCALA[escala.tipo]}`;
  $('avisos-escala-mes').textContent = comMaiuscula(d.titulo);
  $('avisos-escala-lista').replaceChildren(...elementosAvisosEscala(d.avisos[escala.tipo]));
  $('dlg-avisos-escala').showModal();
}
$('avisos-escala-fechar').addEventListener('click', () => $('dlg-avisos-escala').close());

function periodo(de, ate) {
  const f = (iso) => iso.slice(8, 10) + '/' + iso.slice(5, 7);
  return de === ate ? f(de) : `${f(de)} a ${f(ate)}`;
}

// ---------- Semana: em elaboração ou firme (a Minha Escala só mostra a firme) ----------

/** Segunda-feira da semana do dia aaaa-mm-dd (a semana da escala vai de segunda a domingo). */
function segundaDaSemanaEscala(data) {
  const d = new Date(data + 'T12:00:00');
  d.setDate(d.getDate() - ((d.getDay() + 6) % 7));
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

/** "07/12 a 13/12". */
function rotuloSemanaEscala(segunda) {
  const d = new Date(segunda + 'T12:00:00');
  const fim = new Date(d);
  fim.setDate(d.getDate() + 6);
  const f = (x) => `${String(x.getDate()).padStart(2, '0')}/${String(x.getMonth() + 1).padStart(2, '0')}`;
  return `${f(d)} a ${f(fim)}`;
}

/** Sem registro no servidor, a semana é firme. */
const semanaFirme = (segunda, tipo) => ((escala.dados.semanas || {})[tipo] || {})[segunda] !== 'elaboracao';

/** Título da semana: a chave para quem monta esta escala, só o selo para quem vê. */
function faixaSemana(segunda, tipo, podeTipo) {
  const firme = semanaFirme(segunda, tipo);
  const rotulo = rotuloSemanaEscala(segunda);
  const controle = podeTipo
    ? el('span', { class: 'chave-semana', role: 'group', 'aria-label': `Semana de ${rotulo}` },
      ...[['elaboracao', 'Em elaboração'], ['firme', 'Firme']].map(([estado, texto]) => el('button', {
        type: 'button', class: estado, 'aria-pressed': String((estado === 'firme') === firme),
        onclick: () => mudarSemana(segunda, tipo, estado),
      }, texto)))
    : el('span', { class: 'selo-semana ' + (firme ? 'firme' : 'elaboracao') }, firme ? 'Firme' : 'Em elaboração');
  return el('header', { class: 'faixa-semana' }, el('div', { class: 'linha-semana' },
    el('strong', {}, `Semana de ${rotulo}`),
    el('small', {}, firme ? 'liberada na Minha Escala' : 'em elaboração: só quem monta a escala vê'),
    controle));
}

async function mudarSemana(segunda, tipo, estado) {
  const firme = semanaFirme(segunda, tipo);
  if ((estado === 'firme') === firme) return;
  try {
    await api('POST', '/api/escalas/semana', { tipo, semana: segunda, estado });
    await carregarEscalas();
    const rotulo = rotuloSemanaEscala(segunda);
    mensagem($('resultado-escala'), estado === 'firme'
      ? `Semana de ${rotulo} liberada: quem está escalado já vê na Minha Escala.`
      : `Semana de ${rotulo} voltou para em elaboração. Quem já consultou pode ter anotado: avise o grupo da mudança.`);
  } catch (err) {
    mensagem($('resultado-escala'), err.message, false);
  }
}

// ---------- Nomes na grade: só o primeiro ----------

const TITULO_MINISTERIO = /^(pr|pra|pb|dc|dca|ev|miss|ap)\.?$/i;

/** "Ana Maria Souza" → "Ana"; o título fica junto ("Pr. João Silva" → "Pr. João"), como no diako_core. */
function primeiroNomeEscala(nome) {
  const p = String(nome || '').trim().split(/\s+/).filter(Boolean);
  return p.length > 1 && TITULO_MINISTERIO.test(p[0]) ? `${p[0]} ${p[1]}` : (p[0] || '');
}

/**
 * Nome curto de cada pessoa escalada no mês (em todas as escalas visíveis). Quando duas pessoas
 * diferentes têm o mesmo primeiro nome, entra a inicial do sobrenome ("Ana S." e "Ana L.").
 */
function nomesDaGrade(cultos) {
  const nomes = new Map();
  for (const c of cultos) {
    for (const tipo of Object.keys(c.funcoes || {})) {
      for (const f of c.funcoes[tipo]) for (const p of (c[tipo] && c[tipo][f]) || []) nomes.set(p.id, p.nome);
    }
  }
  const porPrimeiro = new Map();
  for (const [id, nome] of nomes) {
    const curto = primeiroNomeEscala(nome).toLowerCase();
    porPrimeiro.set(curto, [...(porPrimeiro.get(curto) || []), id]);
  }
  const resultado = {};
  for (const [id, nome] of nomes) {
    const curto = primeiroNomeEscala(nome);
    const partes = nome.trim().split(/\s+/);
    const repetido = porPrimeiro.get(curto.toLowerCase()).length > 1 && partes.length > curto.split(' ').length;
    resultado[id] = repetido ? `${curto} ${partes[partes.length - 1][0].toUpperCase()}.` : curto;
  }
  return resultado;
}

function celulaEscala(c, tipo, funcao, podeEditar) {
  if (!c.funcoes[tipo].includes(funcao)) return null; // Santa Ceia fora do culto de ceia
  const pessoas = c[tipo][funcao] || [];
  const curtos = escala.nomesGrade || {};
  const filhos = pessoas.map((p) => el('span', {
    class: 'pessoa' + (p.aviso ? (p.aviso === 'Indisponível' ? ' indisponivel' : ' conflito') : '') + (p.convidado ? ' convidado' : ''),
    title: p.nome + (p.convidado ? ' (convidado)' : ''),
  }, curtos[p.id] || p.nome, p.aviso ? el('small', {}, p.aviso) : null));
  if (!podeEditar) return el('div', { class: 'escala-celula' }, ...(filhos.length ? filhos : [el('span', { class: 'dica' }, '—')]));
  if (!filhos.length) filhos.push(el('span', { class: 'vaga' }, '+ Escalar'));
  return el('button', {
    type: 'button',
    class: 'escala-celula',
    'aria-label': `${funcao} em ${c.rotulo}: ${pessoas.map((p) => p.nome).join(', ') || 'vaga'}. Alterar`,
    onclick: () => abrirEscalar(c, tipo, funcao),
  }, ...filhos);
}

/** Coluna das músicas no cartão do louvor: a lista com o tom e o botão para escolher/alterar. */
function musicasDoCartao(c, podeEditar) {
  const musicas = c.musicas || [];
  const lista = musicas.length
    ? el('ol', {}, ...musicas.map((m) => el('li', {}, m.titulo, m.tom ? el('b', {}, m.tom) : null)))
    : null;
  let botao = null;
  if (podeEditar) {
    botao = musicas.length
      ? el('button', { type: 'button', class: 'link', onclick: () => abrirMusicas(c, true) }, 'Alterar músicas')
      : el('button', { type: 'button', class: 'escala-celula', onclick: () => abrirMusicas(c, true) }, el('span', { class: 'vaga' }, '+ Músicas'));
  } else if (musicas.length) {
    botao = el('button', { type: 'button', class: 'link', onclick: () => abrirMusicas(c, false) }, 'Ver detalhes');
  }
  return el('div', { class: 'culto-musicas' }, el('h3', {}, 'Músicas'), lista,
    musicas.length || podeEditar ? null : el('span', { class: 'dica' }, 'O ministro ainda vai escolher.'), botao);
}

// ---------- Escolher quem serve ----------

let escalarAtual = null;

/** Situação da pessoa para este culto: indisponível, já em outra função ou quantas vezes serve no mês. */
function situacaoPessoa(p, c, tipo, funcao) {
  if (p.convidado) return { classe: 'convidado', texto: 'Convidado · sem cadastro na igreja' };
  const ind = escala.dados.indisponibilidades.find((i) => i.membroId === p.id && i.de <= c.data && i.ate >= c.data);
  if (ind) return { classe: 'indisponivel', texto: `Indisponível ${periodo(ind.de, ind.ate)}${ind.motivo ? ' · ' + ind.motivo : ''}` };
  for (const t of Object.keys(c.funcoes)) {
    for (const f of c.funcoes[t]) {
      if ((t !== tipo || f !== funcao) && (c[t][f] || []).some((x) => x.id === p.id)) {
        return { classe: 'conflito', texto: `Já está em ${f.toLowerCase()} neste culto` };
      }
    }
  }
  const vezes = escala.dados.cultos.filter((x) => x.funcoes[tipo].some((f) => (x[tipo][f] || []).some((y) => y.id === p.id))).length;
  return { classe: '', texto: `Disponível · ${vezes === 0 ? 'nenhum culto' : vezes === 1 ? '1 culto' : vezes + ' cultos'} no mês` };
}

const iniciais = (nome) => nome.split(/\s+/).filter((x) => !/^(pr|pra|pb|dc|ev|miss)\.?$/i.test(x)).slice(0, 2).map((x) => x[0]).join('').toUpperCase();

function desenharEscalar() {
  const { c, tipo, funcao, marcados } = escalarAtual;
  const busca = $('escalar-busca').value.trim().toLowerCase();
  const todos = $('escalar-todos').checked;
  const lista = escala.dados.pessoas.filter((p) => (todos || p[tipo] || marcados.has(p.id)) && (!busca || p.nome.toLowerCase().includes(busca)));
  $('escalar-lista').replaceChildren(...(lista.length ? lista.map((p) => {
    const s = situacaoPessoa(p, c, tipo, funcao);
    const caixa = el('input', { type: 'checkbox', value: p.id });
    caixa.checked = marcados.has(p.id);
    caixa.addEventListener('change', () => (caixa.checked ? marcados.add(p.id) : marcados.delete(p.id)));
    return el('label', { class: s.classe === 'indisponivel' ? 'indisponivel' : '' },
      caixa,
      el('span', { class: 'iniciais', 'aria-hidden': 'true' }, iniciais(p.nome)),
      el('span', { style: 'flex:1' }, el('span', { class: 'nome' }, p.nome), el('span', { class: 'situacao ' + s.classe }, s.texto)),
      p.convidado ? botaoLinkConvidado(p) : null);
  }) : [el('p', { class: 'dica', style: 'margin:0' }, todos ? 'Ninguém encontrado.' : `Ninguém com o ministério ${NOMES_ESCALA[tipo]} na ficha. Marque "Mostrar todos" ou ajuste as fichas em Membros.`)]));
}

function abrirEscalar(c, tipo, funcao) {
  escalarAtual = { c, tipo, funcao, marcados: new Set((c[tipo][funcao] || []).map((p) => p.id)) };
  $('escalar-funcao').textContent = `${NOMES_ESCALA[tipo]} · ${funcao}`;
  $('escalar-culto').textContent = `${c.rotulo} · ${c.horaTexto}`;
  $('escalar-nome-culto').textContent = c.nome + (c.ceia ? ' · Santa Ceia' : '');
  $('escalar-pergunta').textContent = `Quem fica com ${funcao.toLowerCase()} neste culto?`;
  $('escalar-busca').value = '';
  $('escalar-todos').checked = false;
  $('escalar-convidado').value = '';
  $('escalar-link').hidden = true;
  $('escalar-link').replaceChildren();
  $('escalar-dica').textContent = DICA_ESCALAR[tipo];
  desenharEscalar();
  abrirDialogo($('dlg-escalar'), $('erro-escalar'), async () => {
    await api('PUT', '/api/escalas/' + c.id, { tipo, funcao, membros: [...escalarAtual.marcados] });
    await carregarEscalas();
  });
}
$('escalar-busca').addEventListener('input', () => escalarAtual && desenharEscalar());

// ---------- Observação da escala no culto ----------

/** Recado para quem serve nesta escala neste culto ("Ensaio sábado 17h"): Minha Escala, WhatsApp, PDF e convidado.
 *  A observação interna fica só no painel, para quem monta a escala. */
function abrirObservacao(c, tipo) {
  $('observacao-escala').textContent = `${tipoEscala(tipo).titulo} · observações`;
  $('titulo-observacao').textContent = `${c.rotulo} · ${c.horaTexto}`;
  $('observacao-texto').value = (c.observacoes || {})[tipo] || '';
  $('observacao-interna-texto').value = (c.observacoesInternas || {})[tipo] || '';
  $('observacao-destaque').checked = (c.observacoesDestaque || []).includes(tipo);
  abrirDialogo($('dlg-observacao'), $('erro-observacao'), async () => {
    await api('PUT', '/api/escalas/' + c.id, { tipo, observacao: $('observacao-texto').value, observacaoInterna: $('observacao-interna-texto').value,
      observacaoDestaque: $('observacao-destaque').checked && !!$('observacao-texto').value.trim() });
    await carregarEscalas();
  });
  $('observacao-texto').focus();
}

// ---------- Convidado: nome livre na escala e link temporário ----------

/** Escreve o nome de quem não tem ficha (pregador, músico de fora) e já marca na função. */
async function adicionarConvidado() {
  const campo = $('escalar-convidado');
  const nome = campo.value.trim();
  if (!escalarAtual || !nome) return campo.focus();
  $('erro-escalar').hidden = true;
  try {
    const r = await api('POST', '/api/convidados', { nome });
    const pessoas = escala.dados.pessoas;
    if (!pessoas.some((p) => p.id === r.id)) {
      pessoas.push({ id: r.id, nome: r.nome, convidado: true, ...Object.fromEntries(TIPOS_ESCALA.map((t) => [t.id, true])) });
    }
    escalarAtual.marcados.add(r.id);
    campo.value = '';
    $('escalar-busca').value = '';
    desenharEscalar();
  } catch (err) {
    $('erro-escalar').textContent = err.message;
    $('erro-escalar').hidden = false;
  }
}
$('escalar-convidado-adicionar').addEventListener('click', adicionarConvidado);
$('escalar-convidado').addEventListener('keydown', (e) => {
  if (e.key !== 'Enter') return;
  e.preventDefault(); // Enter aqui adiciona o convidado, não salva a escala
  adicionarConvidado();
});

/** "Link de acesso" ao lado do convidado: só depois de salvo nesta função (o link vale pelos cultos dele). */
function botaoLinkConvidado(p) {
  const salvo = (escalarAtual.c[escalarAtual.tipo][escalarAtual.funcao] || []).some((x) => x.id === p.id);
  return el('button', {
    type: 'button',
    class: 'botao secundario pequeno',
    title: salvo ? 'Gerar o link para o convidado ver a escala e as músicas' : 'Salve a escala com o convidado para gerar o link',
    disabled: !salvo,
    onclick: (e) => { e.preventDefault(); gerarLinkConvidado(p); },
  }, 'Link de acesso');
}

const ddmmEscala = (iso) => iso.slice(8, 10) + '/' + iso.slice(5, 7);

/** Gera o link (troca o anterior) e mostra o texto pronto para Copiar ou mandar no WhatsApp. */
async function gerarLinkConvidado(p) {
  const caixa = $('escalar-link');
  $('erro-escalar').hidden = true;
  try {
    const r = await api('POST', `/api/convidados/${encodeURIComponent(p.id)}/link`);
    const texto = el('textarea', { rows: 5, 'aria-label': 'Mensagem com o link de ' + r.nome, style: 'min-height:110px;font-family:inherit' });
    texto.value = `Olá, ${primeiroNomeEscala(r.nome)}! Você está na nossa escala. `
      + `Neste link você vê o dia, a equipe e as músicas: ${r.link}\n\nO link vale até ${ddmmEscala(r.validoAte)}.`;
    const abrir = el('a', { class: 'botao pequeno', target: '_blank', rel: 'noopener' }, 'Abrir no WhatsApp');
    const atualizar = () => { abrir.href = linkWhatsappTexto(texto.value); };
    texto.addEventListener('input', atualizar);
    atualizar();
    const status = el('span', { role: 'status' });
    const copiar = botao('Copiar', async () => {
      try {
        await navigator.clipboard.writeText(texto.value);
        mensagem(status, 'Texto copiado.');
      } catch {
        texto.select();
        mensagem(status, 'Selecione o texto e copie.', false);
      }
    });
    caixa.replaceChildren(
      el('p', { style: 'margin:0' }, el('strong', {}, `Link de ${r.nome}`), ` · vale até ${ddmmEscala(r.validoAte)}`),
      el('p', { class: 'dica', style: 'margin:0' },
        'Sem senha: quem tiver o link vê só os cultos deste convidado, a equipe (primeiro nome) e as músicas. Gerar de novo troca o link e o anterior para de abrir.'),
      texto,
      el('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;align-items:center' }, copiar, abrir, status));
    caixa.hidden = false;
    caixa.scrollIntoView({ block: 'nearest' });
  } catch (err) {
    $('erro-escalar').textContent = err.message;
    $('erro-escalar').hidden = false;
  }
}
$('escalar-todos').addEventListener('change', () => escalarAtual && desenharEscalar());

// ---------- Músicas ----------

// A janela é a mesma da Minha Escala (musicas-culto.js): repertório ao lado da ordem do culto.
let usoRepertorio = {}; // GET /api/repertorio/uso → {id: {ultima, vezes}}

async function abrirMusicas(c, editavel) {
  // Com mais de um ministro no culto, a coluna e o filtro do histórico ficam com o primeiro escalado.
  const pessoa = ((c.louvor || {}).Ministro || [])[0];
  const ministro = pessoa
    ? { id: pessoa.id, nome: pessoa.nome, coluna: `Tom de ${(escala.nomesGrade || {})[pessoa.id] || primeiroNomeEscala(pessoa.nome)}` }
    : null;
  let tonsMinistro = {};
  try {
    [repertorioMusicas, usoRepertorio, tonsMinistro] = await Promise.all([
      api('GET', '/api/repertorio'), api('GET', '/api/repertorio/uso'),
      ministro ? api('GET', '/api/repertorio/tons?ministro=' + encodeURIComponent(ministro.id)) : {},
    ]);
  } catch (err) {
    mensagem($('resultado-escala'), err.message, false);
    return;
  }
  // Abre o controle do DiakoPlayer já na aba Culto deste culto (lá alguém carrega a fila e dá o play).
  const player = escala.dados?.diakoPlayerUrl;
  MusicasCulto.abrir({
    titulo: `${c.rotulo} · ${c.horaTexto} · ${c.nome}`,
    musicas: c.musicas || [],
    repertorio: repertorioMusicas.map((r) => ({
      id: r.id, titulo: r.titulo, cantor: r.cantor, compositor: r.compositor || '', tom: tomDaMusica(r),
      primeiraNota: r.primeiraNota || '', bpm: r.bpm, ativo: !!r.ativo,
      ultima: usoRepertorio[r.id]?.ultima || '', vezes: usoRepertorio[r.id]?.vezes || 0, youtube: linkYoutube(r.referencia) || '',
      tomMinistro: tonsMinistro[r.id]?.tom || '', dataTomMinistro: tonsMinistro[r.id]?.data || '',
    })),
    ministro,
    historico: (id) => api('GET', '/api/repertorio/' + encodeURIComponent(id) + '/historico'),
    editavel,
    playerUrl: player && (c.musicas || []).length ? `${player}/#culto=${encodeURIComponent(c.id)}` : '',
    salvar: async (musicas) => {
      await api('PUT', '/api/escalas/' + c.id, { musicas });
      await carregarEscalas();
    },
  });
}

// ---------- Cultos: gerar, repetir, extra, editar ----------

$('escala-gerar').addEventListener('click', async () => {
  try {
    const r = await api('POST', '/api/escalas/gerar', { mes: escala.mes });
    await carregarEscalas();
    mensagem($('resultado-escala'), r.criados ? `${r.criados} cultos criados.` : 'Os cultos do mês já existiam.');
  } catch (err) {
    mensagem($('resultado-escala'), err.message, false);
  }
});

$('escala-repetir').addEventListener('click', async () => {
  try {
    const r = await api('POST', '/api/escalas/repetir', { mes: escala.mes, tipo: escala.tipo });
    await carregarEscalas();
    mensagem($('resultado-escala'), r.preenchidas
      ? `${r.preenchidas} ${r.preenchidas === 1 ? 'função preenchida' : 'funções preenchidas'} com a escala do mês anterior. As que já tinham alguém não mudaram.`
      : 'Nada para repetir: o mês anterior não tem escala nessas funções vazias.');
  } catch (err) {
    mensagem($('resultado-escala'), err.message, false);
  }
});

function abrirCulto(c) {
  const novo = !c;
  $('culto-titulo').textContent = novo ? 'Culto extra' : `${c.rotulo} · ${c.horaTexto}`;
  $('culto-data').value = novo ? escala.mes + '-01' : c.data;
  $('culto-data').disabled = !novo;
  $('culto-hora').value = novo ? '19:00' : c.hora;
  $('culto-nome').value = novo ? '' : c.nome;
  $('culto-tema').value = novo ? '' : c.tema || '';
  $('culto-ceia').checked = !novo && !!c.ceia;
  $('culto-excluir').hidden = novo || !escala.dados.pode.pastoral;
  $('culto-excluir').onclick = async () => {
    if (!confirm(`Excluir o culto de ${c.rotulo} e a escala dele?`)) return;
    try {
      await api('DELETE', '/api/escalas/' + c.id);
      $('dlg-culto').close();
      await carregarEscalas();
    } catch (err) {
      mensagem($('erro-culto'), err.message, false);
      $('erro-culto').hidden = false;
    }
  };
  abrirDialogo($('dlg-culto'), $('erro-culto'), async () => {
    const dados = { hora: $('culto-hora').value, nome: $('culto-nome').value.trim(), ceia: $('culto-ceia').checked, tema: $('culto-tema').value.trim() };
    if (novo) await api('POST', '/api/escalas', { ...dados, data: $('culto-data').value });
    else await api('PUT', '/api/escalas/' + c.id, dados);
    await carregarEscalas();
  });
}
$('escala-extra').addEventListener('click', () => abrirCulto(null));

// ---------- Indisponibilidade ----------

function opcoesPessoas(select) {
  const pessoas = escala.dados.pessoas;
  // Quem tem o ministério desta escala primeiro.
  const daEscala = pessoas.filter((p) => p[escala.tipo]);
  const outros = pessoas.filter((p) => !p[escala.tipo]);
  // replaceChildren não ignora null (vira o texto "null"): filtrar os grupos vazios.
  select.replaceChildren(...[
    el('option', { value: '' }, 'Escolha…'),
    daEscala.length ? el('optgroup', { label: NOMES_ESCALA[escala.tipo] }, ...daEscala.map((p) => el('option', { value: p.id }, p.nome))) : null,
    outros.length ? el('optgroup', { label: 'Outros membros' }, ...outros.map((p) => el('option', { value: p.id }, p.nome))) : null,
  ].filter(Boolean));
}

$('escala-indisponivel').addEventListener('click', () => {
  opcoesPessoas($('ind-pessoa'));
  $('ind-de').value = '';
  $('ind-ate').value = '';
  $('ind-motivo').value = '';
  abrirDialogo($('dlg-indisponivel'), $('erro-indisponivel'), async () => {
    if (!$('ind-pessoa').value || !$('ind-de').value) throw new Error('Escolha a pessoa e a data.');
    await api('POST', '/api/escalas/indisponibilidades', {
      membroId: $('ind-pessoa').value, de: $('ind-de').value, ate: $('ind-ate').value || $('ind-de').value, motivo: $('ind-motivo').value.trim(),
    });
    await carregarEscalas();
  });
});

function periodoCompleto(de, ate) {
  const br = (iso) => `${iso.slice(8, 10)}/${iso.slice(5, 7)}/${iso.slice(0, 4)}`;
  return de === ate ? br(de) : `${br(de)} a ${br(ate)}`;
}

async function carregarTodasIndisponibilidades() {
  const resultado = $('resultado-lista-indisponibilidades');
  resultado.textContent = 'Carregando avisos…';
  try {
    const avisos = await api('GET', '/api/escalas/indisponibilidades');
    resultado.textContent = `${avisos.length} ${avisos.length === 1 ? 'aviso ativo' : 'avisos ativos'}.`;
    $('lista-indisponibilidades').replaceChildren(...(avisos.length ? avisos.map((i) => {
      const cancelar = botao('Cancelar aviso', async () => {
        if (!confirm(`Cancelar a indisponibilidade de ${i.nome} (${periodoCompleto(i.de, i.ate)})?`)) return;
        cancelar.disabled = true;
        try {
          await api('DELETE', '/api/escalas/indisponibilidades/' + encodeURIComponent(i.id));
          await carregarTodasIndisponibilidades();
          await carregarEscalas();
        } catch (err) {
          mensagem(resultado, err.message, false);
          cancelar.disabled = false;
        }
      });
      return el('div', { class: 'aviso-indisponibilidade' },
        el('div', { class: 'detalhes' },
          el('strong', {}, i.nome),
          el('div', {}, `Indisponível: ${periodoCompleto(i.de, i.ate)}${i.motivo ? ' · ' + i.motivo : ''}`),
          el('div', { class: 'dica' }, `Enviado por: ${i.enviadoPor || 'não registrado'} · Em: ${i.enviadoEm ? new Date(i.enviadoEm).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' }) : 'não registrado'}`)),
        cancelar);
    }) : [el('p', { class: 'dica' }, 'Nenhuma indisponibilidade ativa cadastrada.') ]));
  } catch (err) {
    mensagem(resultado, err.message, false);
  }
}
$('escala-ver-indisponibilidades').addEventListener('click', () => {
  $('dlg-lista-indisponibilidades').showModal();
  carregarTodasIndisponibilidades();
});
$('fechar-lista-indisponibilidades').addEventListener('click', () => $('dlg-lista-indisponibilidades').close());

// ---------- WhatsApp e impressão ----------

// "Avisar o grupo": o mês inteiro (texto do servidor) ou um culto da aba aberta. Sem links do
// YouTube: a mensagem leva só o link da Minha Escala, onde cada um ouve as músicas.
const linkMinhaEscala = () => location.origin + '/minha-escala';

/** Texto de um culto da aba aberta: equipe com nomes curtos e, no louvor, as músicas. */
function textoAvisarCulto(c, tipo) {
  return textoAvisoCulto({
    culto: { titulo: `${c.rotulo} · ${c.horaTexto}`, nome: c.nome, ceia: c.ceia, tema: tipo === 'pastoral' ? c.tema : '' },
    observacao: (c.observacoes || {})[tipo] || '',
    // Os mesmos nomes curtos da grade (primeiro nome; inicial do sobrenome quando repete no mês).
    equipe: c.funcoes[tipo].map((f) => [f, (c[tipo][f] || []).map((p) => (escala.nomesGrade || {})[p.id] || primeiroNomeEscala(p.nome))]),
    musicas: tipo === 'louvor' ? (c.musicas || []).map((m) => ({ titulo: m.titulo, tom: m.tom, primeiraNota: m.primeiraNota })) : null,
    link: linkMinhaEscala(),
  });
}

function atualizarAvisarGrupo() {
  const d = escala.dados;
  const qual = $('avisar-qual').value;
  const c = d.cultos.find((x) => x.id === qual);
  $('avisar-texto').value = c ? textoAvisarCulto(c, escala.tipo) : textoAvisoMes(d.whatsapp[escala.tipo] || '', linkMinhaEscala(), escala.tipo === 'louvor');
  // Não bloqueia: só lembra que quem abrir a Minha Escala ainda não vê essas semanas.
  const pendentes = [...new Set((c ? [c] : d.cultos).map((x) => segundaDaSemanaEscala(x.data)))]
    .filter((s) => !semanaFirme(s, escala.tipo));
  $('avisar-elaboracao').hidden = !pendentes.length;
  $('avisar-elaboracao').textContent = pendentes.length
    ? `${pendentes.length === 1 ? 'A semana de ' + rotuloSemanaEscala(pendentes[0]) + ' ainda está' : 'As semanas de ' + pendentes.map(rotuloSemanaEscala).join(', ') + ' ainda estão'} em elaboração: quem abrir a Minha Escala ainda não vê. Libere na grade antes de avisar.`
    : '';
  $('avisar-abrir').href = linkWhatsappTexto($('avisar-texto').value);
  $('avisar-resultado').textContent = '';
}

/** Abre a janela com o mês inteiro ou já no culto [cultoId]. */
function abrirAvisarGrupo(cultoId = '') {
  const d = escala.dados;
  if (!d) return;
  const nome = NOMES_ESCALA[escala.tipo] || '';
  $('titulo-avisar-grupo').textContent = `Avisar o grupo · ${nome}`;
  $('avisar-qual').replaceChildren(
    el('option', { value: '' }, `Escala do mês inteiro (${d.titulo})`),
    ...d.cultos.map((c) => el('option', { value: c.id }, `Só o culto de ${c.rotulo} · ${c.horaTexto}${c.nome && c.nome !== 'Culto' ? ' · ' + c.nome : ''}`)));
  $('avisar-qual').value = cultoId;
  atualizarAvisarGrupo();
  $('dlg-avisar-grupo').showModal();
}

$('escala-avisar').addEventListener('click', () => abrirAvisarGrupo());
$('avisar-qual').addEventListener('change', atualizarAvisarGrupo);
$('avisar-texto').addEventListener('input', () => { $('avisar-abrir').href = linkWhatsappTexto($('avisar-texto').value); });
$('avisar-fechar').addEventListener('click', () => $('dlg-avisar-grupo').close());
$('avisar-copiar').addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText($('avisar-texto').value);
    mensagem($('avisar-resultado'), 'Texto copiado.');
  } catch {
    $('avisar-texto').select();
    mensagem($('avisar-resultado'), 'Texto selecionado: use Ctrl+C para copiar.');
  }
});

$('escala-imprimir').addEventListener('click', () => {
  const d = escala.dados;
  if (!d) return;
  if (!cultosParaImpressao(d.cultos, escala.tipo).length) {
    mensagem($('resultado-escala'), 'Nenhuma pessoa escalada nesta aba para gerar o PDF.', false);
    return;
  }
  $('dlg-formato-escala').showModal();
});

// O PDF é montado no servidor (mesmo visual dos dois formatos) e baixado com o login da sessão.
function baixarEscalaPdf(formato) {
  $('dlg-formato-escala').close();
  mensagem($('resultado-escala'), 'Gerando o PDF…');
  baixarArquivo(
    `/api/escalas/pdf?mes=${escala.mes}&tipo=${escala.tipo}&formato=${formato}`,
    `escala-${escala.tipo}-${escala.mes}-${formato}.pdf`,
  )
    .then(() => mensagem($('resultado-escala'), 'PDF gerado. Confira os downloads do navegador.'))
    .catch((err) => mensagem($('resultado-escala'), err.message, false));
}
$('escala-formato-paisagem').addEventListener('click', () => baixarEscalaPdf('paisagem'));
$('escala-formato-retrato').addEventListener('click', () => baixarEscalaPdf('retrato'));
$('escala-formato-fechar').addEventListener('click', () => $('dlg-formato-escala').close());

// Imagem para o grupo do WhatsApp: paisagem (quadro do mês) ou retrato (cartões), de todas as
// semanas ou de uma só. Desenhada no navegador (escala-imagem.js).
$('escala-imagem')?.addEventListener('click', async () => {
  const d = escala.dados;
  if (!d) return;
  const tipo = escala.tipo;
  const comPessoas = cultosDaImagemEscala(d.cultos, tipo);
  if (!comPessoas.length) {
    mensagem($('resultado-escala'), 'Nenhuma pessoa escalada nesta aba para gerar a imagem.', false);
    return;
  }
  const [ano, mes] = escala.mes.split('-').map(Number);
  const nomeDoMes = new Date(ano, mes - 1, 15).toLocaleDateString('pt-BR', { month: 'long' });
  const mesTexto = `${comMaiuscula(nomeDoMes)} de ${ano}`;
  const semanas = [...new Set(comPessoas.map((c) => segundaDaSemanaEscala(c.data)))].sort()
    .map((chave) => ({ chave, rotulo: rotuloSemanaEscala(chave) }));
  try {
    await abrirImagemEscala({
      semanas,
      formato: 'paisagem',
      semana: '',
      qualidade: 'alta',
      blocosPara: (formato, semana, qualidade) => montarImagemEscala({
        titulo: tipoEscala(tipo).titulo,
        subtitulo: semana ? `Semana de ${rotuloSemanaEscala(semana)} · ${mesTexto}` : mesTexto,
        tipo,
        mes: escala.mes,
        formato,
        semana,
        qualidade,
        ordemFuncoes: tipoEscala(tipo).funcoes,
        nomes: escala.nomesGrade || {},
        rodape: location.origin + '/minha-escala',
        cultos: semana ? d.cultos.filter((c) => segundaDaSemanaEscala(c.data) === semana) : d.cultos,
      }),
    });
  } catch (err) {
    mensagem($('resultado-escala'), err.message, false);
  }
});
