const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const arquivo = path.join(__dirname, '../web/aniversarios-inicio.js');
const codigo = fs.existsSync(arquivo) ? fs.readFileSync(arquivo, 'utf8') : '';

function ambiente(permissoes, respostas = {}) {
  const nos = new Map(), chamadas = [];
  const no = (tag, props = {}, filhos = []) => ({ tag, props, children: filhos.flat(), hidden: false,
    replaceChildren(...filhos) { this.children = filhos; } });
  const contexto = vm.createContext({ Date, console,
    pode: p => permissoes.includes(p),
    $: id => { if (!nos.has(id)) nos.set(id, no('div')); return nos.get(id); },
    el: (tag, props, ...filhos) => no(tag, props, filhos),
    api: async (metodo, url) => { chamadas.push(url); if (respostas instanceof Error) throw respostas;
      return { casais: respostas[url] || [] }; }
  });
  vm.runInContext(codigo, contexto);
  assert.equal(typeof contexto.carregarAniversariosInicio, 'function', 'A lista semanal unificada deve estar disponível');
  return { nos, chamadas, carregar: (membros, data) => contexto.carregarAniversariosInicio(membros, data),
    texto: () => JSON.stringify(nos.get('ck-aniversarios').children) };
}

test('unifica aniversários e casamentos em ordem com destaque para hoje', async () => {
  const a = ambiente(['membros', 'casais'], { '/api/casais?mes=11&ano=2026': [
    { nome: '<Ana>', conjugeNome: 'Bruno', anos: 10, dataAniversario: '2026-11-18' },
    { nome: 'Fora', conjugeNome: 'Período', anos: 2, dataAniversario: '2026-11-25' }
  ] });
  await a.carregar([{ nome: 'Carlos', ativo: true, dia: 19, mes: 11 }], new Date(2026, 10, 18));
  assert.match(a.texto(), /💍 <Ana> e Bruno/);
  assert.match(a.texto(), /10 anos de casamento/);
  assert.match(a.texto(), /🎂 Carlos/);
  assert.match(a.texto(), /hoje/);
  assert.ok(a.texto().indexOf('<Ana>') < a.texto().indexOf('Carlos'));
  assert.doesNotMatch(a.texto(), /Fora/);
  assert.equal(a.chamadas.length, 1);
});

test('virada do ano consulta os dois meses e usa o ano correto do aniversário', async () => {
  const a = ambiente(['casais'], { '/api/casais?mes=1&ano=2027': [
    { nome: 'Ana', conjugeNome: 'Bruno', anos: 1, dataAniversario: '2027-01-02' }
  ] });
  await a.carregar([], new Date(2026, 11, 29));
  assert.deepEqual(a.chamadas, ['/api/casais?mes=12&ano=2026', '/api/casais?mes=1&ano=2027']);
  assert.match(a.texto(), /1 ano de casamento/);
  assert.match(a.texto(), /02\/01/);
});

test('sem permissão de casais não consulta API; sem membros não expõe aniversários pessoais', async () => {
  const membro = { nome: 'Privado', ativo: true, dia: 18, mes: 11 };
  const a = ambiente(['membros']); await a.carregar([membro], new Date(2026, 10, 18));
  assert.equal(a.chamadas.length, 0); assert.match(a.texto(), /Privado/);
  const b = ambiente(['casais']); await b.carregar([membro], new Date(2026, 10, 18));
  assert.doesNotMatch(b.texto(), /Privado/);
  assert.equal(b.nos.get('ck-aniversarios-cartao').hidden, false);
  const c = ambiente([]); await c.carregar([membro], new Date(2026, 10, 18));
  assert.equal(c.nos.get('ck-aniversarios-cartao').hidden, true);
  assert.equal(c.chamadas.length, 0);
});

test('falha em casais não apaga aniversários pessoais e informa indisponibilidade', async () => {
  const a = ambiente(['membros', 'casais'], new Error('Indisponível'));
  await a.carregar([{ nome: 'Carlos', ativo: true, dia: 18, mes: 11 }], new Date(2026, 10, 18));
  assert.match(a.texto(), /Carlos/);
  assert.match(a.texto(), /Não foi possível consultar os aniversários de casamento/);
});

test('lista vazia explica período e integração carrega o script antes do painel', async () => {
  const a = ambiente(['casais']); await a.carregar([], new Date(2026, 10, 18));
  assert.match(a.texto(), /Nenhum aniversário nos próximos 7 dias/);
  const html = fs.readFileSync(path.join(__dirname, '../web/painel.html'), 'utf8');
  const painel = fs.readFileSync(path.join(__dirname, '../web/painel.js'), 'utf8');
  assert.ok(html.indexOf('/aniversarios-inicio.js?') < html.indexOf('/painel.js?'));
  assert.match(html, /id="ck-aniversarios-cartao"/);
  assert.match(painel, /carregarAniversariosInicio\(membros, agora\)/);
  assert.doesNotMatch(codigo, /innerHTML/);
});
