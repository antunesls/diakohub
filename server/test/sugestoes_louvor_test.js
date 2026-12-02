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
  const document = { body: new No('body'), createElement: (tag) => new No(tag), activeElement: null };
  const chamadas = [];
  const contexto = vm.createContext({ document, URL, console });
  vm.runInContext(fs.readFileSync(path.join(__dirname, '../web/musica-youtube.js'), 'utf8'), contexto);
  vm.runInContext(fs.readFileSync(path.join(__dirname, '../web/sugestoes-louvor.js'), 'utf8'), contexto);
  const todos = (n = document.body) => [n, ...n.children.filter((c) => typeof c === 'object').flatMap(todos)];
  const achar = (p) => todos().find(p);
  const chamar = async (url, corpo) => { chamadas.push({ url, corpo }); return responder(url, corpo); };
  return { abrir: (opcoes = {}) => contexto.SugestoesLouvor.abrir({ chamar, ...opcoes }), fechar: contexto.SugestoesLouvor.fechar,
    documento: document, chamadas, achar, campo: (id) => achar((n) => n.id === 'sug-louvor-' + id),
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
  assert.match(a.documento.body.textContent, /ETAPA 2 DE 3/);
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

test('acompanhamento mostra situação e resposta como texto, sem null nem links arbitrários', async () => {
  const a = ambiente(async () => [{ titulo: '<script>malicioso</script>', cantor: 'Cantor', enviadaEm: '2026-10-28T10:00:00',
    situacao: 'Não aprovada', justificativa: 'Outro momento', referencia: 'javascript:alert(1)' }]);
  a.abrir(); await tick();
  a.botao('<script>malicioso</script> — Cantor').events.click();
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
  a.botao('Aprovadas').events.click();
  assert.equal(a.botao('Santo — Outro'), undefined);
  a.botao('Bondade — Cantor').events.click();
  assert.match(a.documento.body.textContent, /Disponível no repertório/);
  a.botao('Voltar à lista').events.click();
  const busca = a.campo('busca'); busca.value = 'inexistente'; busca.events.input();
  assert.match(a.documento.body.textContent, /Nenhuma sugestão encontrada/);
  assert.equal(a.chamadas.length, 1);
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
