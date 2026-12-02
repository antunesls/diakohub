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
  a.campo('titulo').value = 'Canção'; a.campo('cantor').value = 'Cantor';
  a.campo('referencia').value = 'https://example.com';
  await enviar(); assert.equal(a.chamadas.length, 0);
  a.campo('referencia').value = 'youtu.be/AbCdEfGhIjK';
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
  const form = a.achar((n) => n.tag === 'form');
  const primeiro = form.events.submit({ preventDefault() {} });
  await form.events.submit({ preventDefault() {} });
  assert.equal(a.chamadas.length, 1);
  recusar(new Error('Esta música já está no repertório.')); await primeiro;
  assert.match(a.documento.body.textContent, /já está no repertório/);
  assert.equal(a.campo('titulo').value, 'Canção');
  assert.equal(a.botao('Enviar sugestão').disabled, false);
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
