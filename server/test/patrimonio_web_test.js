const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { gruposPermitidos } = require('../web/menu-lateral.js');
const ler = (nome) => fs.readFileSync(path.join(__dirname, '../web', nome), 'utf8');

test('Patrimônio é independente do Bazar e exige sua própria capacidade de entrada', () => {
  const itens = (p) => gruposPermitidos(p).flatMap((g) => g.itens);
  assert.ok(itens(['patrimonio']).some((i) => i.id === 'patrimonio'));
  assert.ok(!itens(['bazar', 'bazarGerenciar']).some((i) => i.id === 'patrimonio'));
});

test('interface usa seção e recursos próprios, sem substituir a identidade do painel', () => {
  const html = ler('painel.html');
  assert.match(html, /data-painel="patrimonio"/);
  assert.match(html, /patrimonio\.css\?v=/);
  assert.match(html, /patrimonio\.js\?v=/);
  const css = ler('patrimonio.css');
  assert.match(css, /var\(--primaria/);
  assert.match(css, /var\(--superficie/);
  assert.doesNotMatch(css, /@import|:root\s*\{|body\s*\{/);
});

test('tela prevê recebidos, acessos, conferência e foto autenticada', () => {
  const js = ler('patrimonio.js');
  for (const texto of ['recebidos', 'conferencias', '/acessos', 'urlAutenticada', 'baixarArquivo']) {
    assert.ok(js.includes(texto), `ausente: ${texto}`);
  }
  assert.doesNotMatch(js, /innerHTML\s*=/);
  assert.match(js, /disabled\s*=\s*true/);
});

function logica() {
  const ctx = vm.createContext({ carregar: {}, console, token: 'sessao-teste' });
  const js = ler('patrimonio.js');
  vm.runInContext(js.slice(0, js.indexOf("\n$('pt-novo').addEventListener")), ctx);
  return (codigo) => vm.runInContext(codigo, ctx);
}

test('valores opcionais em reais viram centavos inteiros, sem aceitar fórmulas ou precisão indevida', () => {
  const rodar = logica();
  assert.equal(rodar("ptCentavos('1.234,56')"), 123456);
  assert.equal(rodar("ptCentavos('250.00')"), 25000);
  assert.equal(rodar("ptCentavos('')"), null);
  assert.throws(() => rodar("ptCentavos('1,234')"));
  assert.throws(() => rodar("ptCentavos('=1+1')"));
});

test('ações de gestão dependem do ministério específico, não de acesso a outro escopo', () => {
  const rodar = logica();
  rodar("ptContexto = { global: false, escopos: [{id:'louvor',nivel:'gestao'},{id:'infantil',nivel:'consulta'}] }");
  assert.equal(rodar("ptGestao('louvor')"), true);
  assert.equal(rodar("ptGestao('infantil')"), false);
  assert.equal(rodar("ptGestao('igreja')"), false);
  rodar('ptContexto.global = true');
  assert.equal(rodar("ptGestao('igreja')"), true);
});

test('histórico mostra avarias, motivo de baixa e custo preservados em detalhes', () => {
  const rodar = logica();
  const texto = rodar("ptDetalhesHistorico({detalhes:{observacaoDevolucao:'Base quebrada',motivoBaixa:'Dano irreparável',custoCentavos:15000}})");
  assert.match(texto, /Base quebrada/);
  assert.match(texto, /Dano irreparável/);
  assert.match(texto, /150,00/);
  assert.match(rodar("ptDetalhesHistorico({detalhes:{destinoTipo:'membro',destinoId:'ana',destinoNome:'Ana',responsavelNome:'Bruno'}})"), /Destinatário: Ana/);
});

test('respostas antigas são inválidas mesmo que outra pessoa entre depois do logout', () => {
  const rodar = logica();
  assert.equal(rodar('ptSessaoValida(0)'), true);
  rodar('ptSessao++; token = null');
  assert.equal(rodar('ptSessaoValida(0)'), false);
  rodar("token = 'nova-sessao'");
  assert.equal(rodar('ptSessaoValida(0)'), false);
  assert.equal(rodar('ptSessaoValida(1)'), true);
});

test('upload não reabre ficha se a sessão mudar durante a recarga', async () => {
  let arquivo;
  let abriram = 0;
  let liberar;
  let iniciou;
  const aguardando = new Promise((resolve) => { liberar = resolve; });
  const recargaIniciada = new Promise((resolve) => { iniciou = resolve; });
  const elemento = () => ({ append() {}, addEventListener() {}, close() {}, isConnected: true });
  const ctx = vm.createContext({
    carregar: {}, console, token: 'sessao-A',
    api: async (metodo, caminho) => caminho.endsWith('/pessoas') ? [{ id: 'm1', nome: 'Maria' }] : {
      id: 'bem1', codigo: 'PAT-0001', nome: 'Microfone', ministerioId: 'louvor', estado: 'disponivel', historico: [],
    },
    el: (tag, props = {}) => {
      const e = elemento();
      if (tag === 'input' && props.type === 'file') {
        e.files = [{ type: 'image/png' }];
        e.addEventListener = (tipo, callback) => { if (tipo === 'change') e.enviar = callback; };
        arquivo = e;
      }
      return e;
    },
    botao: elemento,
    janelaTeste: () => { abriram++; return { dlg: elemento(), corpo: elemento() }; },
    carregarTeste: async () => { iniciou(); await aguardando; },
  });
  const js = ler('patrimonio.js');
  vm.runInContext(js.slice(0, js.indexOf("\n$('pt-novo').addEventListener")), ctx);
  vm.runInContext('ptJanela = janelaTeste; carregarPatrimonio = carregarTeste; ptContexto.global = true;', ctx);
  await vm.runInContext("fichaPatrimonio('bem1')", ctx);
  const envio = arquivo.enviar();
  await recargaIniciada;
  vm.runInContext("ptSessao++; token = 'sessao-B'", ctx);
  liberar();
  await envio;
  assert.equal(abriram, 1, 'A continuação antiga não pode abrir uma ficha na nova sessão');
});
