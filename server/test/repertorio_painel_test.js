const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const web = (nome) => fs.readFileSync(path.join(__dirname, '../web', nome), 'utf8');

/** DOM mínimo: o bastante para montar a tela e clicar, sem navegador. */
function ambiente({ gestao = true, admin = false, confirmar = true, musicas = [], uso = {}, responder } = {}) {
  class No {
    constructor(tag, props = {}, filhos = []) {
      this.tag = tag; this.props = { ...props }; this.children = []; this.events = {}; this.value = ''; this.checked = false;
      this.className = props.class || ''; this.dataset = {}; this.style = {};
      for (const [k, v] of Object.entries(props)) if (k.startsWith('data-')) this.dataset[k.slice(5)] = v;
      this.classList = { add: (c) => { this.className = (this.className + ' ' + c).trim(); }, remove: (c) => { this.className = this.className.split(' ').filter((x) => x !== c).join(' '); } };
      this.append(...filhos);
    }
    append(...filhos) { for (const f of filhos.flat()) if (f != null && f !== false) this.children.push(typeof f === 'object' ? f : String(f)); }
    replaceChildren(...filhos) { this.children = []; this.append(...filhos); }
    addEventListener(nome, fn) { this.events[nome] = fn; }
    setAttribute(k, v) { this.props[k] = v; }
    contains(n) { return todos(this).includes(n); }
    focus() { contexto.document.activeElement = this; }
    closest() { return null; }
    querySelector() { return formImportar; }
    showModal() { this.open = true; }
    close() { this.open = false; this.onclose?.(); }
    get textContent() { return todos(this).flatMap((n) => n._texto != null ? [n._texto] : n.children.filter((c) => typeof c === 'string')).join(''); }
    set textContent(t) { this._texto = t; this.children = []; }
  }
  const nos = {}, chamadas = [];
  const banco = new Map(musicas.map((m) => [m.id, JSON.parse(JSON.stringify(m))])); // o que o servidor guardou
  const formImportar = new No('form');
  const $ = (id) => nos[id] || (nos[id] = new No('div', { id }));
  const el = (tag, props = {}, ...filhos) => {
    const n = new No(tag, props, filhos);
    if (props.id) nos[props.id] = n;
    for (const [k, v] of Object.entries(props)) {
      if (k.startsWith('on') && typeof v === 'function') n.events[k.slice(2)] = v;
      else if (k.startsWith('aria-') || k === 'role') n.setAttribute(k, v);
    }
    if ('value' in props) n.value = props.value;
    return n;
  };
  class Option extends No { constructor(texto, valor) { super('option', { value: valor }, [texto]); this.value = valor; } }
  const contexto = vm.createContext({
    console, URL, URLSearchParams, setTimeout: () => 0, CSS: { escape: (s) => s }, Option, confirm: () => confirmar,
    document: { activeElement: null, querySelectorAll: () => [] },
    $, el, botao: (texto, fn, classe) => el('button', { class: 'botao ' + (classe || 'secundario pequeno'), onclick: fn }, texto),
    mensagem: (alvo, texto, ok = true) => { alvo.textContent = texto; alvo.ok = ok; },
    pode: (p) => (gestao && p === 'escalaLouvor') || (admin && p === 'admin'), carregar: {}, lerArquivoCsv: async () => '',
    api: async (metodo, url, corpo) => {
      chamadas.push({ metodo, url, corpo: corpo && JSON.parse(JSON.stringify(corpo)) });
      if (responder) { const r = await responder(metodo, url, corpo); if (r !== undefined) return r; }
      if (url === '/api/repertorio') return metodo === 'GET' ? JSON.parse(JSON.stringify(musicas)) : { id: 'nova', ...corpo };
      if (url === '/api/repertorio/uso') return uso;
      if (metodo === 'PUT') { const id = url.split('/').pop(); banco.set(id, { ...banco.get(id), ...corpo }); return JSON.parse(JSON.stringify(banco.get(id))); }
      return {};
    },
  });
  contexto.globalThis = contexto;
  vm.runInContext(web('repertorio-busca.js'), contexto);
  vm.runInContext(web('musica-youtube.js'), contexto);
  vm.runInContext(web('repertorio.js'), contexto);
  vm.runInContext('let usoRepertorio = {};', contexto); // vem de escalas.js no painel
  const tela = () => nos['repertorio-tela'];
  const achar = (pred) => todos(tela()).find(pred);
  const botaoCom = (texto) => achar((n) => n.tag === 'button' && n.textContent.trim().startsWith(texto));
  return { contexto, chamadas, tela, achar, botaoCom, nos, run: (c) => vm.runInContext(c, contexto) };
}
const todos = (no) => [no, ...(no.children || []).filter((c) => typeof c === 'object').flatMap(todos)];

const MUSICAS = [
  { id: 'a', titulo: 'Bondade de Deus', cantor: 'Isaias Saad', status: 'OK', ativo: true, tomSelecionado: 'G', primeiraNota: 'D', bpm: '68', referencia: 'https://www.youtube.com/watch?v=AbCdEfGhIjK' },
  { id: 'b', titulo: 'Lugar Secreto', cantor: 'Gabriela Rocha', status: 'OK', ativo: true, tomSelecionado: '', bpm: '', referencia: 'https://open.spotify.com/track/x' },
  { id: 'c', titulo: 'Me Atraiu', cantor: 'Gabriela Rocha', status: 'Em análise', ativo: false },
];

test('sugestões enviadas filtra todas, pendentes e avaliadas e prioriza envios antigos', async () => {
  const sugerida = (id, status, situacao, enviadaEm) => ({ id, titulo: id, cantor: 'Cantor', status, ativo: status === 'OK',
    sugestao: { nome: 'Integrante', situacao, enviadaEm } });
  const a = ambiente({ musicas: [...MUSICAS,
    sugerida('aprovada', 'OK', 'Aprovada', '2026-10-01'),
    sugerida('nova', 'Sugestão', 'Em análise', '2026-12-03'),
    sugerida('antiga', 'Em análise', 'Em análise', '2026-12-01'),
    sugerida('recusada', 'Inativo', 'Não aprovada', '2026-11-01')] });
  await a.run('carregarRepertorio()');
  assert.equal(a.botaoCom('Sugestões enviadas').textContent, 'Sugestões enviadas 4');
  a.botaoCom('Sugestões enviadas').events.click();
  const ids = () => todos(a.tela()).filter(n => n.tag === 'tr' && n.dataset.rep).map(n => n.dataset.rep);
  assert.deepEqual(ids(), ['antiga', 'nova', 'aprovada', 'recusada']);
  assert.match(a.tela().textContent, /Sugestão/);
  const filtro = a.nos['repertorio-filtro-sugestoes'];
  filtro.value = 'pendentes'; filtro.events.change();
  assert.deepEqual(ids(), ['antiga', 'nova']);
  filtro.value = 'avaliadas'; filtro.events.change();
  assert.deepEqual(ids(), ['aprovada', 'recusada']);
  a.botaoCom('Todas').events.click();
  assert.equal(ids().length, 7);
});

test('botão no topo abre o cadastro central de artistas sem vincular a uma música', async () => {
  let artistas = [{ id: 'ana', nome: 'Ana', biografia: 'Biografia de Ana' }, { id: 'bia', nome: 'Bia' }];
  const a = ambiente({ musicas: MUSICAS, responder: async (metodo, url, corpo) => {
    if (url === '/api/repertorio/artistas' && metodo === 'GET') return artistas;
    if (url === '/api/repertorio/artistas' && metodo === 'POST') return { id: 'nova', ...corpo };
    if (url === '/api/repertorio/artistas/ana' && metodo === 'PUT') return { ...artistas[0], ...corpo };
  } });
  await a.run('carregarRepertorio()');
  assert.ok(a.botaoCom('Cantores e compositores'));
  a.botaoCom('Cantores e compositores').props.onclick(); await new Promise(setImmediate);
  assert.match(a.tela().textContent, /Biografia de Ana/);
  assert.equal(a.botaoCom('Desvincular'), undefined);
  a.nos['rep-artistas-busca'].value = 'Ana'; a.nos['rep-artistas-busca'].events.input();
  assert.doesNotMatch(a.tela().textContent, /Bia/);
  a.botaoCom('Editar perfil').props.onclick();
  a.nos['rep-artista-biografia'].value = 'Biografia revisada';
  await a.botaoCom('Salvar artista').events.click();
  assert.match(a.tela().textContent, /Biografia revisada/);
  a.botaoCom('Novo artista').props.onclick(); a.nos['rep-artista-nome'].value = 'Nova pessoa';
  await a.botaoCom('Salvar artista').events.click();
  assert.ok(a.chamadas.some((c) => c.metodo === 'POST' && c.url === '/api/repertorio/artistas'));
  assert.ok(!a.chamadas.some((c) => c.metodo === 'PUT' && /^\/api\/repertorio\/[abc]$/.test(c.url)));
  a.botaoCom('‹ Repertório').props.onclick(); assert.ok(a.botaoCom('+ Música'));
});

test('cadastro central de artistas não aparece para quem só consulta', async () => {
  const a = ambiente({ gestao: false, musicas: MUSICAS }); await a.run('carregarRepertorio()');
  assert.equal(a.botaoCom('Cantores e compositores'), undefined);
  a.run("rep.tela = 'artistas'; desenharRepertorio()");
  assert.ok(!a.chamadas.some((c) => c.url === '/api/repertorio/artistas'));
});

test('ficha vincula vários artistas por função e preserva os textos antigos', async () => {
  const artistas = [{ id: 'ana', nome: 'Ana', biografia: 'Biografia compartilhada' }, { id: 'bia', nome: 'Bia' }];
  const a = ambiente({ musicas: [{ ...MUSICAS[0], biografiaCantor: 'Texto antigo', cantorIds: ['ana'] }],
    responder: async (metodo, url) => url === '/api/repertorio/artistas' && metodo === 'GET' ? artistas : undefined });
  await a.run('carregarRepertorio()');
  a.botaoCom('Editar').props.onclick();
  await new Promise(setImmediate);
  assert.match(a.tela().textContent, /Biografias antigas · aguardando revisão/);
  assert.match(a.tela().textContent, /Texto antigo/);
  assert.equal(a.nos['rep-artista-biografia'], undefined);
  a.botaoCom('Ana').props.onclick();
  assert.equal(a.nos['rep-artista-biografia'].value, 'Biografia compartilhada');
  a.botaoCom('Cancelar edição do artista').props.onclick();
  const busca = a.nos['rep-artistas-busca'];
  busca.value = 'Ana'; busca.events.input();
  a.achar((n) => n.props['aria-label'] === 'Ana como compositor').props.onclick();
  busca.value = 'Bia'; busca.events.input();
  a.achar((n) => n.props['aria-label'] === 'Bia como intérprete').props.onclick();
  assert.equal(a.achar((n) => n.props['aria-label'] === 'Bia como intérprete').props['aria-pressed'], 'true');
  await a.botaoCom('Salvar').events.click();
  const corpo = a.chamadas.find((c) => c.metodo === 'PUT').corpo;
  assert.deepEqual(corpo.cantorIds, ['ana', 'bia']);
  assert.deepEqual(corpo.compositorIds, ['ana']);
  assert.equal(corpo.biografiaCantor, undefined);
  assert.equal(a.nos['rep-biografiaCantor'], undefined);
});

test('ficha cadastra artista, vincula à música e permite editar o perfil compartilhado', async () => {
  let artista;
  const a = ambiente({ musicas: MUSICAS, responder: async (metodo, url, corpo) => {
    if (url === '/api/repertorio/artistas' && metodo === 'GET') return [];
    if (url === '/api/repertorio/artistas' && metodo === 'POST') return artista = { id: 'novo-artista', ...corpo };
    if (url === '/api/repertorio/artistas/novo-artista' && metodo === 'PUT') return artista = { ...artista, ...corpo };
  } });
  await a.run('carregarRepertorio()'); a.botaoCom('Editar').props.onclick();
  await new Promise(setImmediate);
  a.botaoCom('Novo intérprete').props.onclick();
  a.nos['rep-artista-nome'].value = 'Nova artista';
  a.nos['rep-artista-biografia'].value = 'História';
  await a.botaoCom('Salvar artista').events.click();
  assert.equal(artista.nome, 'Nova artista');
  assert.match(a.tela().textContent, /Nova artista/);
  a.botaoCom('Nova artista').props.onclick();
  assert.equal(a.nos['rep-artista-biografia'].value, 'História');
  a.nos['rep-artista-biografia'].value = 'História atualizada';
  await a.botaoCom('Salvar artista').events.click();
  assert.equal(artista.biografia, 'História atualizada');
  await a.botaoCom('Salvar').events.click();
  assert.deepEqual(a.chamadas.find((c) => c.metodo === 'PUT' && c.url === '/api/repertorio/a').corpo.cantorIds, ['novo-artista']);
});

test('desvincular não altera o registro aberto antes de salvar nem apaga o perfil', async () => {
  const m = { ...MUSICAS[0], cantorIds: ['ana'], compositorIds: ['ana'] };
  const a = ambiente({ musicas: [m], responder: async (metodo, url) =>
    url === '/api/repertorio/artistas' ? [{ id: 'ana', nome: 'Ana' }] : undefined });
  await a.run('carregarRepertorio()'); a.botaoCom('Editar').props.onclick();
  await new Promise(setImmediate);
  a.achar((n) => n.props['aria-label'] === 'Remover Ana de intérpretes').props.onclick();
  assert.deepEqual(JSON.parse(a.run('JSON.stringify(repertorioMusicas[0].cantorIds)')), ['ana']);
  await a.botaoCom('Salvar').events.click();
  const corpo = a.chamadas.find((c) => c.metodo === 'PUT').corpo;
  assert.deepEqual(corpo.cantorIds, []);
  assert.deepEqual(corpo.compositorIds, ['ana']);
  assert.ok(!a.chamadas.some((c) => c.metodo === 'DELETE'));
});

test('excluir música ou sugestão aparece só para a Administração e pede confirmação', async () => {
  const semAdmin = ambiente({ musicas: MUSICAS });
  await semAdmin.run('carregarRepertorio()'); semAdmin.botaoCom('Editar').props.onclick();
  assert.equal(semAdmin.botaoCom('Excluir música'), undefined);

  const a = ambiente({ musicas: MUSICAS, admin: true });
  await a.run('carregarRepertorio()'); a.botaoCom('Editar').props.onclick();
  assert.ok(a.botaoCom('Excluir música'));
  await a.botaoCom('Excluir música').events.click();
  assert.ok(a.chamadas.some((c) => c.metodo === 'DELETE' && c.url === '/api/repertorio/a'));

  const cancelar = ambiente({ musicas: MUSICAS, admin: true, confirmar: false });
  await cancelar.run('carregarRepertorio()'); cancelar.botaoCom('Editar').props.onclick();
  await cancelar.botaoCom('Excluir música').events.click();
  assert.equal(cancelar.chamadas.filter((c) => c.metodo === 'DELETE').length, 0);

  const sugestao = ambiente({ admin: true, musicas: [{ ...MUSICAS[2], sugestao: {
    nome: 'Ana', enviadaEm: '2026-12-02T10:00:00', situacao: 'Em análise', notificacao: 'pendente' } }] });
  await sugestao.run('carregarRepertorio()');
  sugestao.botaoCom('Sugestões enviadas').props.onclick();
  sugestao.botaoCom('Editar').props.onclick();
  assert.ok(sugestao.botaoCom('Excluir sugestão'));
  await sugestao.botaoCom('Excluir sugestão').events.click();
  assert.ok(sugestao.chamadas.some((c) => c.metodo === 'DELETE' && c.url === '/api/repertorio/c'));
});

test('excluir perfil de artista existe só para a Administração e atualiza a lista', async () => {
  let artistas = [{ id: 'ana', nome: 'Ana', biografia: 'Biografia de Ana' }];
  const responder = async (metodo, url) => {
    if (url === '/api/repertorio/artistas' && metodo === 'GET') return artistas;
    if (metodo === 'DELETE' && url.startsWith('/api/repertorio/artistas/')) { artistas = []; return { ok: true, musicas: 1 }; }
  };
  const semAdmin = ambiente({ musicas: MUSICAS, responder });
  await semAdmin.run('carregarRepertorio()'); semAdmin.botaoCom('Cantores e compositores').props.onclick();
  await new Promise(setImmediate);
  assert.equal(semAdmin.botaoCom('Excluir perfil'), undefined);

  artistas = [{ id: 'ana', nome: 'Ana', biografia: 'Biografia de Ana' }];
  const a = ambiente({ musicas: [{ ...MUSICAS[0], cantorIds: ['ana'] }], admin: true, responder });
  await a.run('carregarRepertorio()'); a.botaoCom('Cantores e compositores').props.onclick();
  await new Promise(setImmediate);
  assert.ok(a.botaoCom('Excluir perfil'));
  await a.botaoCom('Excluir perfil').events.click();
  assert.equal(a.chamadas.find((c) => c.metodo === 'DELETE').url, '/api/repertorio/artistas/ana');
  assert.doesNotMatch(a.tela().textContent, /Biografia de Ana/);
});

test('falha ao carregar artistas permite tentar novamente sem perder a ficha', async () => {
  let tentativas = 0;
  const a = ambiente({ musicas: MUSICAS, responder: async (metodo, url) => {
    if (url === '/api/repertorio/artistas') {
      if (++tentativas === 1) throw new Error('Falha de rede');
      return [{ id: 'ana', nome: 'Ana' }];
    }
  } });
  await a.run('carregarRepertorio()'); a.botaoCom('Editar').props.onclick();
  await new Promise(setImmediate);
  assert.match(a.tela().textContent, /Falha de rede/);
  await a.botaoCom('Tentar carregar artistas novamente').props.onclick();
  assert.equal(tentativas, 2);
  assert.equal(a.nos['rep-titulo'].value, MUSICAS[0].titulo);
  assert.ok(a.nos['rep-artistas-busca']);
  assert.match(a.tela().textContent, /Intérpretes/);
});

test('ficha separa resposta ao integrante e observação interna sem mostrar diagnóstico SMTP', async () => {
  const a = ambiente({ musicas: [{ ...MUSICAS[2], sugestao: { nome: 'Integrante Ana', enviadaEm: '2026-10-28T10:00:00',
    situacao: 'Em análise', justificativa: '', notificacao: 'falha' } }] });
  await a.run('carregarRepertorio()');
  a.botaoCom('Sugestões enviadas').props.onclick();
  a.botaoCom('Editar').props.onclick();
  assert.match(a.tela().textContent, /Integrante Ana/);
  assert.doesNotMatch(a.tela().textContent, /SMTP|Notificação por e-mail|Falha ou resultado incerto/);
  assert.match(a.tela().textContent, /Resposta ao integrante/);
  assert.match(a.tela().textContent, /acompanhamento e no e-mail/);
  assert.match(a.tela().textContent, /Observação interna/);
  assert.match(a.tela().textContent, /não é enviada por e-mail/i);
  a.nos['rep-justificativaSugestao'].value = 'Fora da proposta atual';
  a.nos['rep-justificativaSugestao'].events.input();
  a.nos['rep-observacoesInternas'].value = 'Debate reservado da comissão';
  a.nos['rep-observacoesInternas'].events.input();
  await a.botaoCom('Salvar').events.click();
  assert.equal(a.chamadas.find((c) => c.metodo === 'PUT').corpo.justificativaSugestao, 'Fora da proposta atual');
  assert.equal(a.chamadas.find((c) => c.metodo === 'PUT').corpo.observacoesInternas, 'Debate reservado da comissão');
});

test('Minha escala oferece sugerir e acompanhar; Administração configura vários destinatários', () => {
  const html = web('minha-escala.html');
  assert.match(html, /id="abrir-sugerir-louvor"/);
  assert.match(html, /id="abrir-minhas-sugestoes"/);
  assert.match(html, /sugestoes-louvor\.js/);
  assert.match(html, /Falta uma música no repertório\?/);
  assert.match(html, /id="sugestoes-louvor-titulo"/);
  assert.match(html, /id="sugestoes-louvor-texto"/);
  assert.ok(html.indexOf('id="sugestoes-louvor-acoes"') > html.indexOf('id="avisos"'), 'convite depois dos avisos');
  assert.match(web('sugestoes-louvor.css'), /\.sugestoes-louvor-bloco/);
  assert.match(web('admin.html'), /id="emailSugestoesLouvor"/);
});

test('link do email abre diretamente a ficha mesmo fora do filtro OK e apenas uma vez', async () => {
  const a = ambiente({ musicas: MUSICAS });
  a.contexto.location = { search: '?aba=repertorio&musica=c' };
  await a.run('carregarRepertorio()');
  assert.equal(a.nos['rep-titulo'].value, 'Me Atraiu');
  a.botaoCom('Cancelar').props.onclick();
  await a.run('carregarRepertorio()');
  assert.ok(a.botaoCom('+ Música'));
});

test('lista: filtros com contagem (situação e o que falta), vídeo ao lado do título, uso e botões à vista', async () => {
  const a = ambiente({ musicas: MUSICAS, uso: { a: { ultima: '2026-11-09', vezes: 6 } } });
  await a.run('carregarRepertorio()');
  const texto = a.tela().textContent;
  assert.ok(a.botaoCom('OK 2'), 'OK com a contagem');
  assert.ok(a.botaoCom('Sem vídeo 1'));
  assert.ok(a.botaoCom('Sem tom 1'));
  assert.match(texto, /09\/11\/26/);
  assert.match(texto, /6× em 12 meses/);
  assert.match(texto, /sem 1ª nota/, 'falta marcada na própria linha');
  assert.ok(a.botaoCom('Histórico de tons') && a.botaoCom('Editar'), 'botões à vista, sem menu');
  a.botaoCom('Sem tom').props.onclick();
  assert.match(a.tela().textContent, /Lugar Secreto/);
  assert.doesNotMatch(a.tela().textContent, /Bondade de Deus/, 'filtro do que falta mostra só as que faltam');
  a.botaoCom('OK').props.onclick();
  assert.ok(a.botaoCom('Ouvir'), 'botão vermelho para quem tem YouTube');
  assert.ok(a.achar((n) => n.tag === 'a' && n.textContent === 'outro link'), 'link do Spotify não se passa por vídeo');
  assert.doesNotMatch(texto, /Me Atraiu/, 'abre filtrando as OK');
  a.botaoCom('Todas').props.onclick();
  assert.match(a.tela().textContent, /Me Atraiu/);
});

test('tom, 1ª nota e BPM gravam na linha só com o campo mudado', async () => {
  const a = ambiente({ musicas: MUSICAS });
  await a.run('carregarRepertorio()');
  assert.equal(todos(a.nos['repertorio-tabela']).find((n) => n.tag === 'select'), undefined, 'sem caixas de seleção na planilha até tocar no tom');
  a.achar((n) => n.props['aria-label'] === 'Mudar tom, 1ª nota e BPM de Lugar Secreto').props.onclick();
  const tom = a.achar((n) => n.props['aria-label'] === 'Tom Diakonia de Lugar Secreto');
  tom.value = 'A';
  await tom.events.change();
  assert.deepEqual(a.chamadas.at(-1), { metodo: 'PUT', url: '/api/repertorio/b', corpo: { tomSelecionado: 'A' } });
  const bpm = a.achar((n) => n.props['aria-label'] === 'BPM de Lugar Secreto');
  bpm.value = ' 72 ';
  await bpm.events.change();
  assert.deepEqual(a.chamadas.at(-1).corpo, { bpm: '72' });
  assert.ok(a.botaoCom('Sem tom 0'), 'contagem atualiza na hora');
  a.botaoCom('Pronto').props.onclick();
  assert.equal(todos(a.nos['repertorio-tabela']).find((n) => n.tag === 'select'), undefined, 'Pronto volta ao texto');
});

test('"+ YouTube" grava quando reconhece o vídeo, inclusive sem https', async () => {
  const a = ambiente({ musicas: MUSICAS });
  await a.run('carregarRepertorio()');
  a.botaoCom('+ YouTube').props.onclick();
  const campo = a.achar((n) => n.props['aria-label'] === 'Link do YouTube de Lugar Secreto');
  campo.value = 'youtube.com/watch?v=';
  await campo.events.input();
  assert.equal(a.chamadas.filter((c) => c.metodo === 'PUT').length, 0, 'link incompleto não grava');
  campo.value = 'youtu.be/ZzYyXxWwVvU';
  await campo.events.input();
  assert.deepEqual(a.chamadas.at(-1), { metodo: 'PUT', url: '/api/repertorio/b', corpo: { referencia: 'https://youtu.be/ZzYyXxWwVvU' } });
});

test('Ouvir abre o player em modo de privacidade só depois do clique', async () => {
  const a = ambiente({ musicas: MUSICAS });
  await a.run('carregarRepertorio()');
  assert.equal(a.achar((n) => n.tag === 'iframe'), undefined, 'nada do YouTube carrega antes do clique');
  a.botaoCom('Ouvir').props.onclick();
  const iframe = a.achar((n) => n.tag === 'iframe');
  assert.match(iframe.props.src, /^https:\/\/www\.youtube-nocookie\.com\/embed\/AbCdEfGhIjK\?/);
  assert.equal(iframe.props.referrerpolicy, 'strict-origin-when-cross-origin');
});

test('Editar abre a ficha em página e salva tudo com PUT; título e cantor são obrigatórios', async () => {
  const a = ambiente({ musicas: MUSICAS });
  await a.run('carregarRepertorio()');
  a.botaoCom('Editar').props.onclick();
  assert.match(a.tela().textContent, /Versão de referência/);
  assert.match(a.tela().textContent, /Como a Diakonia toca/);
  assert.equal(a.achar((n) => n.tag === 'iframe'), undefined, 'capa neutra: sem imagem do YouTube');
  a.achar((n) => n.tag === 'button' && n.textContent === 'E').props.onclick();
  await a.botaoCom('Salvar').events.click();
  const put = a.chamadas.find((c) => c.metodo === 'PUT');
  assert.equal(put.url, '/api/repertorio/a');
  assert.equal(put.corpo.primeiraNota, 'E');
  assert.equal(put.corpo.titulo, 'Bondade de Deus');
  assert.equal(put.corpo.status, 'OK');

  const b = ambiente({ musicas: MUSICAS });
  await b.run('carregarRepertorio()');
  b.botaoCom('+ Música').props.onclick();
  await b.botaoCom('Salvar').events.click();
  assert.equal(b.chamadas.filter((c) => c.metodo === 'POST').length, 0);
  assert.match(b.tela().textContent, /Informe o título e o cantor/);
});

test('ficha avisa música repetida enquanto digita o título', async () => {
  const a = ambiente({ musicas: MUSICAS });
  await a.run('carregarRepertorio()');
  a.botaoCom('+ Música').props.onclick();
  const titulo = a.achar((n) => n.props.id === 'rep-titulo');
  titulo.value = 'bondade';
  titulo.events.input();
  assert.match(a.tela().textContent, /Já existe: Bondade de Deus · Isaias Saad/);
});

test('link do YouTube na música nova preenche título e cantor vazios, sem apagar o que já foi digitado', async () => {
  const a = ambiente({
    musicas: MUSICAS,
    responder: (metodo, url) => url.startsWith('/api/repertorio/youtube?')
      ? { titulo: 'Ressuscita-me', cantor: 'Aline Barros', tituloVideo: 'Aline Barros - Ressuscita-me (Ao Vivo)', canal: 'Aline Barros' } : undefined,
  });
  await a.run('carregarRepertorio()');
  a.botaoCom('+ Música').props.onclick();
  const cantor = a.achar((n) => n.props.id === 'rep-cantor');
  cantor.value = 'Aline Barros e Banda';
  cantor.events.input();
  const link = a.achar((n) => n.props['aria-label'] === 'Link do YouTube da versão de referência');
  link.value = 'youtu.be/ZzYyXxWwVvU';
  link.events.input();
  await new Promise((r) => setImmediate(r));
  assert.equal(a.chamadas.at(-1).url, '/api/repertorio/youtube?link=' + encodeURIComponent('https://youtu.be/ZzYyXxWwVvU'));
  assert.equal(a.achar((n) => n.props.id === 'rep-titulo').value, 'Ressuscita-me');
  assert.equal(a.achar((n) => n.props.id === 'rep-cantor').value, 'Aline Barros e Banda', 'o que a pessoa digitou fica');
  assert.match(a.tela().textContent, /Preenchido pelo vídeo "Aline Barros - Ressuscita-me \(Ao Vivo\)"/);
  await a.botaoCom('Salvar').events.click();
  const post = a.chamadas.find((c) => c.metodo === 'POST');
  assert.equal(post.corpo.titulo, 'Ressuscita-me');
  assert.equal(post.corpo.referencia, 'https://youtu.be/ZzYyXxWwVvU');

  const b = ambiente({ musicas: MUSICAS, responder: (m, url) => { if (url.startsWith('/api/repertorio/youtube')) throw new Error('fora do ar'); } });
  await b.run('carregarRepertorio()');
  b.botaoCom('Editar').props.onclick();
  assert.equal(b.chamadas.filter((c) => c.url.startsWith('/api/repertorio/youtube')).length, 0, 'música que já tem vídeo não consulta o YouTube');
});

test('Completar cadastro percorre as OK com falta e grava só o que mudou', async () => {
  const a = ambiente({ musicas: MUSICAS });
  await a.run('carregarRepertorio()');
  a.botaoCom('Completar cadastro (1)').props.onclick();
  assert.match(a.tela().textContent, /Lugar Secreto/);
  const tons = a.achar((n) => n.props['aria-label'] === 'Tom Diakonia');
  todos(tons).find((n) => n.tag === 'button' && n.textContent === 'A').props.onclick();
  await a.botaoCom('Salvar e terminar').events.click();
  assert.deepEqual(a.chamadas.at(-1), { metodo: 'PUT', url: '/api/repertorio/b', corpo: { tomSelecionado: 'A' } });
  assert.match(a.tela().textContent, /Pronto: todas as músicas da fila foram revisadas/);
});

test('sem permissão de louvor a planilha é só leitura', async () => {
  const a = ambiente({ gestao: false, musicas: MUSICAS });
  await a.run('carregarRepertorio()');
  assert.equal(todos(a.nos['repertorio-tabela']).find((n) => n.tag === 'select'), undefined);
  assert.equal(a.botaoCom('Sugestões enviadas'), undefined);
  assert.equal(a.botaoCom('Editar'), undefined);
  assert.equal(a.botaoCom('+ YouTube'), undefined);
  assert.ok(a.botaoCom('Ouvir'), 'ouvir continua liberado');
});

test('script não usa innerHTML e não carrega miniatura do YouTube', () => {
  const js = web('repertorio.js');
  assert.doesNotMatch(js, /innerHTML/);
  assert.doesNotMatch(js, /i\.ytimg\.com|miniaturaYoutube/);
  const html = web('painel.html');
  assert.ok(html.indexOf('/musica-youtube.js') < html.indexOf('/repertorio.js'), 'ajudante do YouTube antes do repertório');
});

test('histórico consulta sob demanda, filtra ministro e restaura foco ao fechar', async () => {
  const registros = [
    { data: '2026-11-01', hora: '19:00', nome: 'Culto', tom: 'A', ministros: [{ id: 'ana', nome: 'Ana' }, { id: 'bia', nome: 'Bia' }] },
    { data: '2026-10-25', hora: '09:00', nome: 'Manhã', tom: '', ministros: [] },
  ];
  const a = ambiente({ gestao: false, musicas: MUSICAS, responder: (m, url) => url.endsWith('/historico') ? registros : undefined });
  await a.run('carregarRepertorio()');
  assert.equal(a.chamadas.some((c) => c.url.endsWith('/historico')), false);
  const origem = a.botaoCom('Histórico de tons');
  origem.focus();
  await origem.props.onclick();
  assert.equal(a.chamadas.at(-1).url, '/api/repertorio/a/historico');
  const conteudo = a.nos['historico-tons-conteudo'];
  assert.match(conteudo.textContent, /Ana, Bia/);
  assert.match(conteudo.textContent, /Não informado/);
  assert.match(conteudo.textContent, /Não definido/);
  const filtro = a.nos['historico-tons-ministro'];
  filtro.value = 'bia'; filtro.events.change();
  assert.match(conteudo.textContent, /01\/11\/2026/);
  assert.doesNotMatch(conteudo.textContent, /25\/10\/2026/);
  a.nos['historico-tons-fechar'].onclick();
  assert.equal(a.nos['dlg-historico-tons'].open, false);
  assert.equal(a.contexto.document.activeElement, origem);
});

test('histórico permite tentar novamente após erro e apresenta vazio', async () => {
  let tentativas = 0;
  const a = ambiente({ musicas: MUSICAS, responder: (m, url) => {
    if (!url.endsWith('/historico')) return;
    if (++tentativas === 1) throw new Error('Falha na consulta');
    return [];
  } });
  await a.run('carregarRepertorio()');
  await a.botaoCom('Histórico de tons').props.onclick();
  const conteudo = a.nos['historico-tons-conteudo'];
  assert.match(conteudo.textContent, /Falha na consulta/);
  await todos(conteudo).find((n) => n.tag === 'button').props.onclick();
  assert.match(conteudo.textContent, /Nenhum uso registrado/);
});

test('exportar CSV: mesmas colunas que a importação lê, vírgula, aspas e proteção contra fórmula', async () => {
  const { run, botaoCom } = ambiente({ gestao: false, musicas: [
    ...MUSICAS,
    { id: 'd', titulo: 'Ele vem, "aleluia"', cantor: '=Fórmula', status: 'OK', ativo: true, tomDiakonia: 'Em\n(Intro: C)', bpm: '72' },
  ], uso: { a: { ultima: '2026-11-29', vezes: 4 } } });
  await run('carregarRepertorio()');
  assert.ok(botaoCom('Exportar CSV'), 'exportar aparece também para quem só consulta');
  const csv = run('gerarCsvRepertorio(repertorioMusicas)');
  assert.ok(csv.startsWith('\uFEFF'));
  const linhas = csv.slice(1).split('\r\n');
  const cabecalho = linhas[0].split(',');
  // Toda coluna que o servidor lê na importação precisa sair com o mesmo nome.
  const dart = fs.readFileSync(path.join(__dirname, '../lib/repertorio.dart'), 'utf8');
  for (const [, nome] of dart.matchAll(/ler\(linha, '([^']+)'\)/g)) {
    if (nome.startsWith('Resumo Biografia')) continue; // Compatibilidade de entrada, não exportação.
    assert.ok(cabecalho.includes(nome), `coluna ${nome}`);
  }
  assert.equal(cabecalho.some(c => c.includes('Biografia')), false);
  assert.match(linhas[1], /^Bondade de Deus,Isaias Saad,/);
  assert.match(linhas[1], /,OK,,,G maior,D,68,29\/11\/2026,4$/);
  assert.ok(csv.includes('"Ele vem, ""aleluia""",\'=Fórmula,'));
  assert.ok(csv.includes('"Em\n(Intro: C)"'));
});

test('CSV do repertório neutraliza prefixos perigosos em todas as colunas textuais', () => {
  const { contexto, run } = ambiente();
  const campos = ['titulo', 'cantor', 'compositor', 'referencia', 'solicitadoPor', 'observacoes',
    'observacoesInternas', 'status', 'tomOriginal', 'tomDiakonia'];
  for (const prefixo of ['=', '+', '-', '@', '\t', '\r', '  =', ' \u0000\u001f+', '\n -', '\u00a0@', ' \ttexto', ' \rtexto']) {
    const texto = prefixo + '1+1';
    contexto.musicaCsv = Object.fromEntries(campos.map((campo) => [campo, texto]));
    const csv = run('gerarCsvRepertorio([musicaCsv])');
    const protegido = "'" + texto;
    const celula = /[",\r\n]/.test(protegido) ? `"${protegido.replace(/"/g, '""')}"` : protegido;
    assert.equal(csv.split(celula).length - 1, campos.length, JSON.stringify(texto));
  }
});

test('CSV do repertório preserva negativos numéricos, protege textos negativos e não altera o contrato', () => {
  const { contexto, run } = ambiente();
  contexto.musicaCsv = { titulo: '-123', cantor: 'Voz, "ação"\r\nNova', ano: -2026, bpm: '-72' };
  const csv = run('gerarCsvRepertorio([musicaCsv])');
  assert.ok(csv.startsWith('\uFEFFLouvor,Cantor,Compositor,Ano,'));
  assert.ok(csv.endsWith('\r\n'));
  assert.ok(csv.includes('\r\n\'-123,"Voz, ""ação""\r\nNova",,-2026,'));
  assert.ok(csv.includes(',-72,,0\r\n'));
  for (const texto of ['-1+1', ' =1+1', '\t-72']) {
    contexto.musicaCsv = { ano: texto, bpm: texto };
    const saida = run('gerarCsvRepertorio([musicaCsv])');
    assert.equal(saida.split("'" + texto).length - 1, 2, JSON.stringify(texto));
  }
});

test('Mestre-Detalhe: filtros com contagem, seleção de artista e participação no repertório', async () => {
  const artistas = [
    { id: 'ana', nome: 'Ana', biografia: 'Bio da Ana', origem: 'SP', links: ['https://ana.example.com/oficial'] },
    { id: 'bia', nome: 'Bia', biografia: '' },
    { id: 'caio', nome: 'Caio', biografia: 'Bio do Caio' },
  ];
  const musicas = [
    { ...MUSICAS[0], cantorIds: ['ana'], compositorIds: ['caio'] },
    { ...MUSICAS[1], cantorIds: ['ana'], compositorIds: ['ana'] },
  ];
  const a = ambiente({ musicas, responder: async (metodo, url) =>
    url === '/api/repertorio/artistas' && metodo === 'GET' ? artistas : undefined });
  await a.run('carregarRepertorio()');
  a.botaoCom('Cantores e compositores').props.onclick();
  await new Promise(setImmediate);

  assert.ok(a.botaoCom('Todos 3'));
  assert.ok(a.botaoCom('Intérpretes 1'));
  assert.ok(a.botaoCom('Compositores 2'));
  assert.ok(a.botaoCom('Sem bio 1'));
  assert.ok(a.botaoCom('Sem músicas 1'));
  assert.match(a.tela().textContent, /Bio da Ana/);
  assert.match(a.tela().textContent, /Participação no repertório \(2\)/);
  assert.match(a.tela().textContent, /ana\.example\.com\/oficial/);

  a.botaoCom('Compositores 2').props.onclick();
  const itens = todos(a.tela()).filter((n) => n.props.role === 'option');
  assert.equal(itens.length, 2);
  a.achar((n) => n.props.role === 'option' && n.textContent.includes('Caio')).props.onclick();
  assert.match(a.tela().textContent, /Bio do Caio/);
  assert.match(a.tela().textContent, /Participação no repertório \(1\)/);
  assert.match(a.tela().textContent, /Bondade de Deus/);

  a.botaoCom('Abrir música').props.onclick();
  assert.equal(a.nos['rep-titulo'].value, 'Bondade de Deus');
});

test('Mestre-Detalhe: "Preencher agora" foca a biografia e exclusão limpa vínculos em memória', async () => {
  let artistas = [
    { id: 'ana', nome: 'Ana', biografia: '' },
  ];
  const a = ambiente({
    admin: true,
    musicas: [{ ...MUSICAS[0], cantorIds: ['ana'], compositorIds: ['ana'] }],
    responder: async (metodo, url) => {
      if (url === '/api/repertorio/artistas' && metodo === 'GET') return artistas;
      if (metodo === 'DELETE' && url === '/api/repertorio/artistas/ana') { artistas = []; return { ok: true }; }
    },
  });
  await a.run('carregarRepertorio()');
  a.botaoCom('Cantores e compositores').props.onclick();
  await new Promise(setImmediate);

  a.botaoCom('Preencher agora').props.onclick();
  assert.equal(a.contexto.document.activeElement, a.nos['rep-artista-biografia']);
  a.botaoCom('Cancelar edição do artista').props.onclick();
  assert.match(a.tela().textContent, /Este perfil ainda não tem biografia cadastrada/);

  await a.botaoCom('Excluir perfil').events.click();
  assert.deepEqual(JSON.parse(a.run('JSON.stringify(repertorioMusicas[0].cantorIds)')), []);
  assert.deepEqual(JSON.parse(a.run('JSON.stringify(repertorioMusicas[0].compositorIds)')), []);
});

test('Mestre-Detalhe: falha ao carregar artistas permite tentar novamente', async () => {
  let tentativas = 0;
  const a = ambiente({
    musicas: MUSICAS,
    responder: async (metodo, url) => {
      if (url === '/api/repertorio/artistas' && metodo === 'GET') {
        if (++tentativas === 1) throw new Error('Servidor indisponível');
        return [{ id: 'ana', nome: 'Ana', biografia: 'Recuperada' }];
      }
    },
  });
  await a.run('carregarRepertorio()');
  a.botaoCom('Cantores e compositores').props.onclick();
  await new Promise(setImmediate);
  assert.match(a.tela().textContent, /Servidor indisponível/);

  await a.botaoCom('Tentar carregar artistas novamente').props.onclick();
  assert.equal(tentativas, 2);
  assert.match(a.tela().textContent, /Recuperada/);
});
