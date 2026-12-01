const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ler = (nome) => fs.readFileSync(path.join(__dirname, '../web', nome), 'utf8');

function ambiente() {
  const nos = [];
  const criar = (tag, props = {}, ...filhos) => {
    const n = { tag, ...props, filhos, value: props.value || '', eventos: {}, isConnected: true,
      append(...itens) { this.filhos.push(...itens); },
      replaceChildren(...itens) { this.filhos = itens; },
      addEventListener(tipo, acao) { this.eventos[tipo] = acao; },
      setAttribute(k, v) { this[k] = v; },
      querySelector() { return null; }, showModal() {}, close() { this.fechado = true; }, remove() {},
    };
    nos.push(n); return n;
  };
  const ids = {};
  const chamadas = [];
  const eventosDocumento = {};
  const ctx = vm.createContext({ console, token: 'sessao', carregar: {}, Date,
    $: (id) => ids[id] ||= criar('div'), el: criar,
    botao: (texto, acao) => criar('button', { onclick: acao }, texto),
    document: { createElement: (tag) => criar(tag), body: criar('body'),
      addEventListener: (tipo, acao) => { eventosDocumento[tipo] = acao; },
      querySelectorAll: () => nos.filter((n) => n.tag === 'dialog'),
    },
    api: async (metodo, url, corpo) => {
      chamadas.push({ metodo, url, corpo });
      if (url === '/api/casa/bens') return [{ id: 'ar', codigo: 'PAT-0001', nome: 'Ar-condicionado', localAtual: 'Salão' }];
      if (url === '/api/casa') return { tarefas: [], rotinas: [] };
      if (url.endsWith('/responsaveis')) return [];
      return {};
    },
    diaIso: () => '2026-12-01', pode: () => true,
  });
  vm.runInContext(ler('gestao-casa.js'), ctx);
  vm.runInContext(ler('patrimonio.js').split("\n$('pt-novo').addEventListener")[0], ctx);
  vm.runInContext('carregarCasa = async () => {}; carregarPatrimonio = async () => {};', ctx);
  return { ctx, nos, chamadas, eventosDocumento, rodar: (s) => vm.runInContext(s, ctx) };
}

test('formulário da Casa seleciona bem por código/nome e envia o vínculo', async () => {
  const a = ambiente();
  await a.rodar('abrirFormularioCasa(null, false)');
  const bem = a.nos.find((n) => n.name === 'bemId');
  assert.ok(bem, 'campo de bem opcional');
  assert.ok(bem.filhos.some((n) => n.value === 'ar' && n.filhos.join('').includes('PAT-0001')));
  bem.value = 'ar';
  a.nos.find((n) => n.name === 'titulo').value = 'Limpar filtro';
  a.nos.find((n) => n.name === 'prazo').value = '2026-12-10';
  const form = a.nos.find((n) => n.tag === 'form');
  await form.eventos.submit({ preventDefault() {} });
  const post = a.chamadas.find((c) => c.metodo === 'POST');
  assert.equal(post.corpo.bemId, 'ar');
});

test('edição mantém bem atual fora do escopo de seleção e permite removê-lo', async () => {
  const a = ambiente();
  await a.rodar(`abrirFormularioCasa({id:'t1', tipo:'pendencia', estado:'aberta', titulo:'Reparar',
    prioridade:'normal', prazo:'2026-12-10', bemId:'mesa', bemCodigo:'PAT-0002', bemNome:'Mesa'}, false)`);
  const bem = a.nos.find((n) => n.name === 'bemId');
  assert.ok(bem);
  assert.equal(bem.value, 'mesa');
  assert.ok(bem.filhos.some((n) => n.value === 'mesa'));
  bem.value = '';
  await a.nos.find((n) => n.tag === 'form').eventos.submit({ preventDefault() {} });
  assert.equal(a.chamadas.find((c) => c.metodo === 'PUT').corpo.bemId, '');
});

test('solicitar pelo Patrimônio envia a tarefa ao endpoint do bem, sem administrar a Casa', async () => {
  const a = ambiente();
  let formulario;
  a.ctx.capturar = (titulo, campos, salvar) => { formulario = { titulo, campos, salvar }; };
  a.rodar('ptFormulario = capturar');
  a.rodar("solicitarManutencaoCasaPatrimonio({id:'ar',codigo:'PAT-0001',nome:'Ar-condicionado'})");
  assert.ok(formulario.campos.some((c) => c[1] === 'prazo'));
  assert.ok(!formulario.campos.some((c) => ['executor', 'estado', 'responsavel'].includes(c[1])));
  await formulario.salvar({ titulo: 'Reparar', prazo: '2026-12-10', prioridade: 'alta', detalhes: 'Não liga' });
  const post = a.chamadas.find((c) => c.metodo === 'POST');
  assert.equal(post.url, '/api/patrimonio/bens/ar/tarefas-casa');
});

test('histórico da Casa no Patrimônio mostra custo em reais, conclusão e responsável', () => {
  const a = ambiente();
  a.rodar("ptTarefaCasa({titulo:'Filtro',estado:'concluida',prazo:'2026-12-10',concluidaEm:'2026-12-01',executor:'João',valor:150.5,observacao:'Limpo'})");
  const texto = a.nos.flatMap((n) => n.filhos.filter((f) => typeof f === 'string')).join(' ');
  assert.match(texto, /João/);
  assert.match(texto, /150,50/);
  assert.match(texto, /Concluída/);
  assert.match(texto, /Limpo/);
});

test('resposta tardia de bens não abre diálogo após sair ou trocar de conta', async () => {
  for (const novaSessao of [null, 'sessao-nova']) {
    const a = ambiente();
    let liberar;
    a.ctx.api = () => new Promise((resolve) => { liberar = resolve; });
    const abrindo = a.rodar('abrirFormularioCasa(null, false)');
    a.ctx.token = novaSessao;
    a.eventosDocumento['sessao-encerrada']?.();
    liberar([{ id: 'restrito', codigo: 'PAT-0003', nome: 'Equipamento privado' }]);
    await abrindo;
    assert.equal(a.nos.filter((n) => n.tag === 'dialog').length, 0);
  }
});

test('encerrar sessão fecha os diálogos da Casa já abertos', async () => {
  const a = ambiente();
  await a.rodar('abrirFormularioCasa(null, false)');
  a.ctx.token = null;
  a.eventosDocumento['sessao-encerrada']?.();
  assert.ok(a.nos.find((n) => n.tag === 'dialog').fechado);
});
