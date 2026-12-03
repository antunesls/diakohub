const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

function ambiente(responder = async () => []) {
  class No {
    constructor(tag) { this.tag = tag; this.children = []; this.events = {}; this.value = ''; }
    append(...filhos) { for (const f of filhos) { this.children.push(f && typeof f === 'object' ? f : String(f)); if (f && typeof f === 'object') f.parent = this; } }
    replaceChildren(...filhos) { this.children = []; this._texto = ''; this.append(...filhos); }
    addEventListener(k, fn) { this.events[k] = fn; }
    setAttribute(k, v) { this[k] = v; }
    remove() { if (this.parent) this.parent.children = this.parent.children.filter((c) => c !== this); }
    showModal() { this.open = true; }
    close() { this.open = false; this.events.close?.(); }
    focus() { document.activeElement = this; }
    get textContent() { return (this._texto || '') + this.children.map((n) => typeof n === 'object' ? n.textContent : n).join(''); }
    set textContent(t) { this._texto = String(t); this.children = []; }
  }
  const document = { body: new No('body'), createElement: (tag) => new No(tag), createElementNS: (_, tag) => new No(tag), activeElement: null };
  const chamadas = [];
  const contexto = vm.createContext({ document, URL, console });
  vm.runInContext(fs.readFileSync(path.join(__dirname, '../web/musica-youtube.js'), 'utf8'), contexto);
  vm.runInContext(fs.readFileSync(path.join(__dirname, '../web/sugestoes-louvor.js'), 'utf8'), contexto);
  const todos = (n = document.body) => [n, ...n.children.filter((c) => typeof c === 'object').flatMap(todos)];
  const achar = (p) => todos().find(p);
  const chamar = async (url, corpo) => { chamadas.push({ url, corpo }); return responder(url, corpo); };
  return { abrir: (opcoes = {}) => contexto.SugestoesLouvor.abrir({ chamar, ...opcoes }), fechar: contexto.SugestoesLouvor.fechar,
    documento: document, chamadas, achar, campo: (id) => achar((n) => n.id === 'sug-louvor-' + id),
    porRotulo: (r) => achar((n) => n['aria-label'] === r),
    botaoComeca: (t) => achar((n) => n.tag === 'button' && n.textContent.startsWith(t)),
    botao: (texto) => achar((n) => n.tag === 'button' && n.textContent === texto) };
}
const tick = () => new Promise(setImmediate);

test('formulário valida obrigatórios e vídeo, envia somente os campos da música e acompanha', async () => {
  const a = ambiente(async (url, corpo) => corpo ? { id: 'nova' } : []);
  a.abrir({ modo: 'nova', podeSugerir: true });
  const enviar = () => a.achar((n) => n.tag === 'form').events.submit({ preventDefault() {} });
  await enviar(); assert.equal(a.chamadas.length, 0);
  assert.match(a.documento.body.textContent, /Informe um link válido/);
  assert.ok(a.documento.body.textContent.indexOf('Link do vídeo no YouTube') < a.documento.body.textContent.indexOf('Nome da música'));
  a.campo('titulo').value = 'Canção'; a.campo('cantor').value = 'Cantor';
  a.campo('referencia').value = 'https://example.com';
  await enviar(); assert.equal(a.chamadas.length, 0);
  a.campo('referencia').value = 'youtu.be/AbCdEfGhIjK';
  await enviar();
  assert.match(a.documento.body.textContent, /Etapa 2 de 3/);
  assert.equal(a.chamadas.length, 0);
  await enviar();
  assert.match(a.documento.body.textContent, /Tudo certo para enviar/);
  assert.equal(a.chamadas.length, 0);
  await enviar();
  assert.equal(a.chamadas[0].corpo.referencia, 'https://www.youtube.com/watch?v=AbCdEfGhIjK');
  assert.equal(a.chamadas[0].corpo.status, undefined);
  assert.equal(a.chamadas[0].corpo.usuarioId, undefined);
  assert.match(a.documento.body.textContent, /Sugestão recebida/);
  assert.match(a.documento.body.textContent, /Você ainda não enviou/);
});

test('cabeçalho tem título antes das ações e fechar acessível com ícone decorativo', () => {
  const a = ambiente();
  a.abrir({ modo: 'nova', podeSugerir: true });
  const topo = a.achar(n => n.className === 'topo-tela');
  assert.equal(topo.children[0].tag, 'h2');
  assert.equal(topo.children[0].textContent, 'Sugerir louvor');
  const fechar = a.porRotulo('Fechar');
  assert.equal(fechar.className, 'sug-fechar');
  assert.equal(fechar.children[0].tag, 'svg');
  assert.equal(fechar.children[0]['aria-hidden'], 'true');
  assert.equal(a.botao('Minhas sugestões').parent.className, 'sug-topo-acao');
  fechar.events.click();
  assert.equal(a.documento.body.children.length, 0);
});

test('formulário esconde erro vazio, agrupa música e cantor e mantém foco programático', async () => {
  const a = ambiente();
  a.abrir({ modo: 'nova', podeSugerir: true });
  assert.equal(a.campo('erro').hidden, true);
  assert.equal(a.campo('titulo').parent.parent.className, 'sug-par');
  assert.equal(a.campo('cantor').parent.parent.className, 'sug-par');
  assert.equal(a.documento.activeElement.tag, 'h3');
  assert.equal(a.documento.activeElement.tabIndex, -1);
  assert.ok(a.achar(n => n.className === 'sug-progresso'));
  await a.achar(n => n.tag === 'form').events.submit({ preventDefault() {} });
  assert.equal(a.campo('erro').hidden, false);
  assert.equal(a.campo('referencia')['aria-describedby'], 'sug-louvor-erro');
  a.campo('referencia').value = 'youtu.be/AbCdEfGhIjK';
  a.campo('titulo').value = 'Canção'; a.campo('cantor').value = 'Cantor';
  await a.achar(n => n.tag === 'form').events.submit({ preventDefault() {} });
  assert.equal(a.campo('erro').hidden, true);
  a.botao('Voltar').events.click();
  assert.equal(a.campo('erro').hidden, true);
});

test('CSS limita altura pelo conteúdo, mantém foco de controles e ações responsivas', () => {
  const css = fs.readFileSync(path.join(__dirname, '../web/sugestoes-louvor.css'), 'utf8');
  assert.match(css, /height:\s*fit-content/);
  assert.match(css, /\[tabindex="-1"\]:focus\s*\{\s*outline:\s*none/);
  assert.match(css, /\.sug-fechar:focus-visible/);
  assert.match(css, /\.sug-wizard-acoes\s*\{[^}]*position:\s*sticky/);
  assert.doesNotMatch(css, /\.sug-wizard-corpo \.erro\s*\{[^}]*min-height/);
  assert.match(css, /\.sug-filtros \.botao\[aria-pressed=true\], \.sug-filtros \.botao\[aria-pressed=true\]:hover \{[^}]*background: var\(--primaria\)/,
    'o filtro ativo mantém fundo e texto legíveis mesmo com o cursor em cima');
});

test('Minha escala invalida o cache dos dois recursos visuais do modal', () => {
  const html = fs.readFileSync(path.join(__dirname, '../web/minha-escala.html'), 'utf8');
  assert.ok(html.includes('/sugestoes-louvor.css?v=3'));
  assert.ok(html.includes('/sugestoes-louvor.js?v=4'));
});

test('acompanhamento mostra situação e resposta como texto, sem null nem links arbitrários', async () => {
  const a = ambiente(async () => [{ titulo: '<script>malicioso</script>', cantor: 'Cantor', enviadaEm: '2026-10-28T10:00:00',
    situacao: 'Não aprovada', justificativa: 'Outro momento', referencia: 'javascript:alert(1)' }]);
  a.abrir(); await tick();
  a.porRotulo('<script>malicioso</script> — Cantor').events.click();
  assert.match(a.documento.body.textContent, /Não aprovada/);
  assert.match(a.documento.body.textContent, /Outro momento/);
  assert.doesNotMatch(a.documento.body.textContent, /null/);
  assert.equal(a.achar((n) => n.tag === 'script'), undefined);
  assert.equal(a.achar((n) => n.tag === 'a'), undefined);
  assert.equal(a.botao('Sugerir louvor'), undefined);
});

test('enviar bloqueia clique duplo e mantém os campos quando o servidor recusa duplicidade', async () => {
  let recusar;
  const a = ambiente(() => new Promise((resolve, reject) => { recusar = reject; }));
  a.abrir({ modo: 'nova', podeSugerir: true });
  a.campo('titulo').value = 'Canção'; a.campo('cantor').value = 'Cantor'; a.campo('referencia').value = 'https://youtu.be/AbCdEfGhIjK';
  await a.achar((n) => n.tag === 'form').events.submit({ preventDefault() {} });
  await a.achar((n) => n.tag === 'form').events.submit({ preventDefault() {} });
  const form = a.achar((n) => n.tag === 'form');
  const primeiro = form.events.submit({ preventDefault() {} });
  await form.events.submit({ preventDefault() {} });
  assert.equal(a.chamadas.length, 1);
  recusar(new Error('Esta música já está no repertório.')); await primeiro;
  assert.match(a.documento.body.textContent, /já está no repertório/);
  assert.equal(a.botao('Enviar sugestão').disabled, false);
  a.botao('Voltar').events.click(); a.botao('Voltar').events.click();
  assert.equal(a.campo('titulo').value, 'Canção');
});

test('voltar e alternar histórico preservam o rascunho e a etapa, sem enviar', async () => {
  const a = ambiente();
  a.abrir({ modo: 'nova', podeSugerir: true });
  a.campo('titulo').value = 'Minha canção'; a.campo('cantor').value = 'Meu cantor'; a.campo('referencia').value = 'youtu.be/AbCdEfGhIjK';
  await a.achar((n) => n.tag === 'form').events.submit({ preventDefault() {} });
  a.campo('observacoes').value = 'Contexto pessoal';
  a.botao('Minhas sugestões').events.click(); await tick();
  a.botao('Sugerir louvor').events.click();
  assert.equal(a.campo('observacoes').value, 'Contexto pessoal');
  a.botao('Voltar').events.click();
  assert.equal(a.campo('titulo').value, 'Minha canção');
  assert.equal(a.chamadas.filter(c => c.corpo).length, 0);
});

test('histórico permite buscar, filtrar e abrir a resposta da comissão', async () => {
  const a = ambiente(async () => [
    { titulo: 'Bondade', cantor: 'Cantor', situacao: 'Aprovada', justificativa: 'Disponível no repertório', enviadaEm: '2026-12-01' },
    { titulo: 'Santo', cantor: 'Outro', situacao: 'Em análise', enviadaEm: '2026-12-02' }
  ]);
  a.abrir(); await tick();
  a.botaoComeca('Aprovadas').events.click();
  assert.equal(a.porRotulo('Santo — Outro'), undefined);
  a.porRotulo('Bondade — Cantor').events.click();
  assert.match(a.documento.body.textContent, /Disponível no repertório/);
  a.porRotulo('Voltar à lista').events.click();
  const busca = a.campo('busca'); busca.value = 'inexistente'; busca.events.input();
  assert.match(a.documento.body.textContent, /Nenhuma sugestão encontrada/);
  assert.equal(a.chamadas.length, 1);
});

test('histórico mostra contagens, busca rotulada, título separado e ação principal destacada', async () => {
  const lista = [
    { titulo: 'Bondade', cantor: 'Cantor', situacao: 'Aprovada', enviadaEm: '2026-12-01' },
    { titulo: 'Santo', cantor: 'Outro', situacao: 'Em análise', enviadaEm: '2026-12-02' },
    { titulo: 'Mais uma', cantor: 'Outro', situacao: 'Em análise', enviadaEm: '2026-12-03' },
  ];
  const a = ambiente(async () => lista);
  a.abrir({ podeSugerir: true }); await tick();
  assert.equal(a.botaoComeca('Todas').textContent, 'Todas 3');
  assert.equal(a.botaoComeca('Em análise').textContent, 'Em análise 2');
  assert.equal(a.botaoComeca('Aprovadas').textContent, 'Aprovadas 1');
  assert.equal(a.botao('Sugerir louvor').className, 'botao sug-nova-topo');
  assert.equal(a.botao('Atualizar').className, 'sug-link');
  assert.match(a.documento.body.textContent, /Atualizado às \d{2}:\d{2}/);
  assert.equal(a.campo('busca').placeholder, 'Buscar por música ou intérprete');
  assert.equal(a.achar(n => n.tag === 'label' && n.htmlFor === 'sug-louvor-busca').className, 'so-leitor');
  const abrir = a.porRotulo('Bondade — Cantor');
  assert.equal(abrir.children[0].tag, 'strong');
  assert.match(abrir.textContent, /Cantor · enviada em/);
  assert.ok(a.achar(n => n.tag === 'article' && n.className === 'sug-item'));
  a.botaoComeca('Em análise').events.click();
  assert.equal(a.porRotulo('Bondade — Cantor'), undefined);
  assert.equal(a.botaoComeca('Em análise')['aria-pressed'], 'true');
  assert.equal(a.botaoComeca('Todas').textContent, 'Todas 3');
});

test('estado vazio mantém convite só para quem pode sugerir e atualiza sem perder o filtro', async () => {
  for (const podeSugerir of [true, false]) {
    const a = ambiente(); a.abrir({ podeSugerir }); await tick();
    assert.match(a.documento.body.textContent, /Você ainda não enviou sugestões de louvor/);
    assert.equal(!!a.botao('Sugerir louvor'), podeSugerir);
    assert.ok(a.botao('Atualizar'));
    await a.botao('Atualizar').events.click();
    assert.equal(a.chamadas.length, 2);
  }
});

test('detalhe traz linha do tempo, resposta por status, ficha opcional e datas sem segundos', async () => {
  for (const situacao of ['Em análise', 'Aprovada', 'Não aprovada']) {
    const a = ambiente(async () => [{ titulo: 'Canção', cantor: 'Cantor', compositor: 'Compositor', tomOriginal: 'G',
      situacao, justificativa: 'Resposta da comissão', observacoes: 'Minha observação',
      enviadaEm: '2026-12-01T10:15:32', avaliadaEm: '2026-12-03T11:42:59', referencia: 'https://youtu.be/AbCdEfGhIjK' }]);
    a.abrir({ podeSugerir: true }); await tick(); a.porRotulo('Canção — Cantor').events.click();
    assert.equal(a.porRotulo('Voltar à lista').textContent, '‹ Minhas sugestões');
    assert.equal(a.porRotulo('Voltar à lista').parent.className, 'topo-tela');
    assert.equal(a.botao('Sugerir louvor'), undefined);
    assert.equal(a.achar(n => n.className?.startsWith('sug-passos')).children.length, 3);
    const classe = situacao === 'Aprovada' ? 'aprovada' : situacao === 'Não aprovada' ? 'recusada' : 'analise';
    assert.ok(a.achar(n => n.className === 'sug-resposta ' + classe));
    assert.ok(a.achar(n => n.tag === 'dl' && n.className === 'sug-ficha'));
    assert.equal(a.achar(n => n.tag === 'a').textContent, 'Abrir no YouTube ↗');
    assert.doesNotMatch(a.documento.body.textContent, /\d{2}:\d{2}:\d{2}/);
    assert.match(a.documento.body.textContent, /Minha observação/);
    a.porRotulo('Voltar à lista').events.click();
    assert.equal(a.achar(n => n.tag === 'h2').className, '');
    assert.ok(a.botao('Sugerir louvor'));
  }
});

test('detalhe sem dados opcionais não monta ficha e preserva orientação sem resposta', async () => {
  const a = ambiente(async () => [{ titulo: 'Canção', cantor: 'Cantor', situacao: 'Em análise', enviadaEm: '2026-12-01T10:15:32' }]);
  a.abrir(); await tick(); a.porRotulo('Canção — Cantor').events.click();
  assert.equal(a.achar(n => n.tag === 'dl'), undefined);
  assert.match(a.documento.body.textContent, /Ainda não há uma resposta/);
  assert.match(a.documento.body.textContent, /Aguardando/);
});

test('fechar descarta respostas tardias e pode ser chamado repetidamente', async () => {
  let responder;
  const a = ambiente(() => new Promise((resolve) => { responder = resolve; }));
  a.abrir(); a.fechar(); a.fechar();
  responder([{ titulo: 'Não deve voltar', cantor: 'Cantor', enviadaEm: '2026-10-28', situacao: 'Em análise' }]);
  await tick();
  assert.equal(a.documento.body.children.length, 0);
});

test('resposta antiga do acompanhamento não substitui o formulário novo', async () => {
  let responder;
  const a = ambiente(() => new Promise((resolve) => { responder = resolve; }));
  a.abrir({ podeSugerir: true });
  a.botao('Sugerir louvor').events.click(); a.campo('titulo').value = 'Edição em andamento';
  responder([]); await tick();
  assert.equal(a.campo('titulo')?.value, 'Edição em andamento');
  assert.doesNotMatch(a.documento.body.textContent, /Você ainda não enviou/);
});

test('resultado de envio de uma janela fechada não altera uma nova janela', async () => {
  let concluir;
  const a = ambiente((url, corpo) => corpo ? new Promise(resolve => { concluir = resolve; }) : []);
  a.abrir({ modo: 'nova', podeSugerir: true });
  a.campo('titulo').value = 'Anterior'; a.campo('cantor').value = 'Cantor'; a.campo('referencia').value = 'youtu.be/AbCdEfGhIjK';
  const submeter = () => a.achar(n => n.tag === 'form').events.submit({ preventDefault() {} });
  await submeter(); await submeter(); const pendente = submeter();
  a.fechar(); a.abrir({ modo: 'nova', podeSugerir: true });
  a.campo('titulo').value = 'Novo rascunho'; concluir({ id: 'anterior' }); await pendente;
  assert.equal(a.campo('titulo').value, 'Novo rascunho');
  assert.equal(a.chamadas.length, 1);
  assert.doesNotMatch(a.documento.body.textContent, /Sugestão recebida/);
});

test('link do YouTube preenche título e intérprete vazios, como no repertório', async () => {
  const a = ambiente(async (url) => url.startsWith('/api/minha-escala/sugestoes/youtube')
    ? { titulo: 'Bondade de Deus', cantor: 'Isaias Saad', tituloVideo: 'Isaias Saad - Bondade de Deus', canal: 'Isaias Saad' }
    : []);
  a.abrir({ modo: 'nova', podeSugerir: true });
  a.campo('titulo').value = 'Minha versão';
  a.campo('referencia').value = 'https://youtu.be/AbCdEfGhIjK';
  await a.campo('referencia').events.change();
  await tick();
  assert.equal(a.campo('titulo').value, 'Minha versão');
  assert.equal(a.campo('cantor').value, 'Isaias Saad');
  assert.match(a.documento.body.textContent, /Preenchido pelo vídeo/);
  assert.equal(a.chamadas[0].url, '/api/minha-escala/sugestoes/youtube?link=' + encodeURIComponent('https://youtu.be/AbCdEfGhIjK'));
});

test('busca do vídeo não bloqueia o envio quando falha e ignora link fora do YouTube', async () => {
  const a = ambiente(async (url) => {
    if (url.startsWith('/api/minha-escala/sugestoes/youtube')) throw new Error('YouTube fora do ar');
    return [];
  });
  a.abrir({ modo: 'nova', podeSugerir: true });
  a.campo('referencia').value = 'https://example.com/video';
  await a.campo('referencia').events.change();
  await tick();
  assert.equal(a.chamadas.length, 0);
  a.campo('referencia').value = 'https://youtu.be/AbCdEfGhIjK';
  await a.campo('referencia').events.change();
  await tick();
  assert.equal(a.chamadas.length, 1);
  assert.equal(a.campo('titulo').value, '');
  assert.match(a.documento.body.textContent, /Preencha o nome e o intérprete à mão/);
});

test('link não sobrescreve nome e intérprete já digitados', async () => {
  const a = ambiente(async () => ({ titulo: 'Do vídeo', cantor: 'Do canal' }));
  a.abrir({ modo: 'nova', podeSugerir: true });
  a.campo('titulo').value = 'Nome digitado'; a.campo('cantor').value = 'Cantor digitado';
  a.campo('referencia').value = 'youtu.be/AbCdEfGhIjK';
  await a.campo('referencia').events.change();
  await tick();
  assert.equal(a.chamadas.length, 0);
  assert.equal(a.campo('titulo').value, 'Nome digitado');
  assert.equal(a.campo('cantor').value, 'Cantor digitado');
});

test('sessão inativa impede abertura e ignora retorno do acompanhamento', async () => {
  let ativa = false, concluir;
  const a = ambiente(() => new Promise(resolve => { concluir = resolve; }));
  a.abrir({ ativo: () => ativa }); assert.equal(a.documento.body.children.length, 0);
  ativa = true; a.abrir({ ativo: () => ativa }); ativa = false;
  concluir([{ titulo: 'Privada', cantor: 'Cantor', situacao: 'Em análise', enviadaEm: '2026-12-02' }]); await tick();
  assert.doesNotMatch(a.documento.body.textContent, /Privada/);
});
