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

test('Patrimônio tem páginas próprias no menu, com acessos só para a gestão geral', () => {
  const html = ler('painel.html');
  for (const id of ['patrimonio', 'patrimonioEmprestimos', 'patrimonioConferencias', 'patrimonioAcessos']) assert.match(html, new RegExp(`data-painel="${id}"`));
  const grupo = gruposPermitidos(['patrimonio']).find((g) => g.nome === 'Patrimônio');
  assert.deepEqual(grupo.itens.map((i) => i.id), ['patrimonioCelular', 'patrimonio', 'patrimonioEmprestimos', 'patrimonioConferencias']);
  assert.equal(grupo.itens[0].href, '/patrimonio/celular');
  assert.ok(gruposPermitidos(['patrimonio', 'patrimonioGeral']).find((g) => g.nome === 'Patrimônio').itens.some((i) => i.id === 'patrimonioAcessos'));
  assert.doesNotMatch(ler('patrimonio.js'), /\bconfirm\(/, 'confirmações ficam dentro do painel');
});

test('planilha: cabeçalho em português, ponto e vírgula, aspas, valor e data brasileiros', () => {
  const rodar = logica();
  const texto = '﻿Equipamento;Categoria;Local habitual;Valor de aquisição;Data de aquisição;Origem;Código antigo\n' +
    '"Mesa ""X32""";Som;Sala de som;18.900,00;10/03/2022;Doação;7891234567895|ETQ-1\nCabo P10;;Armário;;;;ETQ-2\n;;;;;;\nRuim;Som;Sala;abc;;;';
  const r = rodar(`ptLerPlanilha(${JSON.stringify(texto)})`);
  assert.equal(r.itens.length, 2);
  assert.equal(r.itens[0].nome, 'Mesa "X32"');
  assert.equal(r.itens[0].valorCentavos, 1890000);
  assert.equal(r.itens[0].dataAquisicao, '2022-03-10');
  assert.equal(r.itens[0].origem, 'doacao');
  assert.deepEqual([...r.itens[0].codigosAntigos], ['7891234567895', 'ETQ-1']);
  assert.deepEqual([...r.itens[1].codigosAntigos], ['ETQ-2']);
  assert.equal(r.itens[1].categoria, 'Sem categoria');
  assert.equal(r.erros.length, 1);
  assert.match(r.erros[0], /^Linha 5:/);
  assert.equal(rodar(`ptLerPlanilha(${JSON.stringify('nome,categoria\nPedestal,Som')}).itens[0].categoria`), 'Som');
  assert.throws(() => rodar(`ptLerPlanilha(${JSON.stringify('Categoria;Local\nSom;Sala')})`), /Equipamento/);
});

test('quantidade: planilha, formulário do painel e cadastro no celular', () => {
  const rodar = logica();
  const r = rodar(`ptLerPlanilha(${JSON.stringify('Equipamento;Qtd;Local\nCabo XLR;12;Armário\nMesa;;Sala\nCadeira;0;Templo')})`);
  assert.deepEqual([...r.itens.map((i) => i.quantidade)], [12, 1]);
  assert.match(r.erros[0], /^Linha 4: Quantidade/);
  assert.equal(rodar('ptQuantidade(" 7 ")'), 7);
  assert.throws(() => rodar('ptQuantidade("2,5")'), /Quantidade/);
  assert.match(ler('patrimonio.js'), /'Quantidade', 'quantidade'/);

  const js = ler('patrimonio-celular.js');
  // O pacote do deploy sai com CRLF: aceitar os dois finais de linha.
  const funcao = (nome) => { const i = js.indexOf(`function ${nome}(`); const fim = /\r?\n\}\r?\n/.exec(js.slice(i)); return js.slice(i, i + fim.index + fim[0].length); };
  const ctx = vm.createContext({});
  vm.runInContext(funcao('pcQuantidade') + funcao('pcCentavos'), ctx);
  const q = (v) => vm.runInContext(`pcQuantidade(${JSON.stringify(v)})`, ctx);
  assert.equal(q(''), 1); assert.equal(q('12'), 12); assert.equal(q('0'), null); assert.equal(q('1.5'), null); assert.equal(q('100001'), null);
  assert.equal(vm.runInContext('pcCentavos("1.234,56")', ctx), 123456);
  assert.equal(vm.runInContext('pcCentavos("")', ctx), null);
});

test('cadastro vincula etiquetas antigas no painel e no celular', () => {
  const painel = ler('patrimonio.js');
  assert.match(painel, /tipo: 'codigos'/);
  assert.match(painel, /codigosAntigos/);
  assert.match(painel, /ptChaveCodigo/);
  const html = ler('patrimonio-celular.html');
  assert.match(html, /id="pc-cad-etiqueta"/);
  assert.match(html, /id="pc-cad-etiqueta-ler"/);
  const js = ler('patrimonio-celular.js');
  assert.match(js, /codigosAntigos: \[\.\.\.cad\.codigosAntigos\]/);
  assert.match(js, /code_128/);
});

test('ficha do patrimônio sem foto não escreve "null" na tela', () => {
  const js = ler('patrimonio.js');
  const ficha = js.slice(js.indexOf('async function fichaPatrimonio'), js.indexOf('// ---------- Formulários ----------'));
  assert.match(ficha, /\.\.\.\(foto \? \[foto\] : \[\]\)/);
  assert.match(ficha, /area\.replaceChildren\(\.\.\.partes\.filter\(Boolean\)\)/);
  assert.doesNotMatch(ficha, /\n    foto,\n/, 'replaceChildren transforma null no texto "null"');
});

test('celular: aba Cadastrar abre a câmera traseira direto e também aceita a galeria', () => {
  const html = ler('patrimonio-celular.html');
  assert.match(html, /id="pc-cad-camera" accept="image\/\*" capture="environment"/);
  assert.match(html, /id="pc-cad-galeria" accept="image\/\*"(?! capture)/);
  assert.match(html, /data-modo="cadastrar"/);
  const js = ler('patrimonio-celular.js');
  // Foto reduzida no celular e enviada pelo endpoint próprio, depois do cadastro.
  assert.match(js, /pcReduzirFoto/);
  assert.match(js, /apiFoto\(`\/api\/patrimonio\/bens\/\$\{salvo\.id\}\/foto`/);
});

test('atenção: atraso, prazo perto, manutenção longa e conferência aberta, do mais grave ao mais leve', () => {
  const rodar = logica();
  const dados = {
    emprestimos: [
      { estado: 'aberto', destinoNome: 'Jovens', previsaoDevolucao: '2026-11-27', itens: [{ nome: 'Caixa JBL' }] },
      { estado: 'aberto', destinoNome: 'Ana', previsaoDevolucao: '2026-12-01', itens: [{ nome: 'Microfone' }, { nome: 'Pedestal', devolvidoEm: 'x' }] },
      { estado: 'aberto', destinoNome: 'Rute', previsaoDevolucao: '2026-12-20', itens: [{ nome: 'Mesa' }] },
      { estado: 'devolvido', destinoNome: 'X', previsaoDevolucao: '2026-01-01', itens: [] }],
    bens: [{ id: 'p', nome: 'Projetor', estado: 'manutencao', manutencao: { iniciadaEm: '2026-11-10T10:00:00' } }],
    conferencias: [{ estado: 'aberta', local: 'Sala de som', ministerioId: 'louvor', itens: [{ resultado: 'presente' }, {}] }],
  };
  const avisos = rodar(`ptAtencao(${JSON.stringify(dados)}, '2026-11-30')`);
  assert.deepEqual([...avisos.map((a) => a.tipo)], ['Atrasado', 'Vence logo', 'Manutenção', 'Conferência']);
  assert.match(avisos[0].texto, /Caixa JBL com Jovens: 3 dias de atraso/);
  assert.match(avisos[1].texto, /^Microfone com Ana: volta amanhã/);
  assert.match(avisos[2].texto, /20 dias/);
  assert.match(avisos[3].texto, /1 de 2/);
});

test('celular: etiqueta lida pelo QR, código completo ou só o número; empréstimo do bem', () => {
  const js = ler('patrimonio-celular.js');
  const ctx = vm.createContext({ console, URL, localStorage: { getItem: () => null } });
  vm.runInContext(js.slice(0, js.indexOf('\nconst pcGestao')).replace("const $ = (id) => document.getElementById(id);", ''), ctx);
  ctx.bens = [{ id: 'a1', codigo: 'PAT-0042', codigosAntigos: ['12345', '7891234567895'] }, { id: 'b2', codigo: 'PAT-0007' }];
  const achar = (v) => vm.runInContext(`pcResolver(${JSON.stringify(v)}, bens)?.id ?? null`, ctx);
  assert.equal(achar('https://igreja.org/painel?aba=patrimonio&bem=b2'), 'b2');
  assert.equal(achar('pat-0042'), 'a1');
  assert.equal(achar(' PAT 42 '), 'a1');
  assert.equal(achar('42'), 'a1');
  assert.equal(achar('7'), 'b2');
  assert.equal(achar('12345'), 'a1', 'etiqueta antiga vincula');
  assert.equal(achar(' 7891 2345 67895 '), 'a1');
  assert.equal(achar(']C17891234567895'), 'a1', 'prefixo de simbologia do leitor GS1');
  assert.equal(achar('BZ-0042'), null, 'etiqueta do Bazar não vira equipamento');
  assert.equal(achar('https://igreja.org/painel?bem=outro'), null);
  ctx.emprestimos = [{ id: 'e1', estado: 'aberto', itens: [{ bemId: 'a1', devolvidoEm: '2026-11-01' }] },
    { id: 'e2', estado: 'aberto', itens: [{ bemId: 'a1' }, { bemId: 'b2' }] }];
  assert.equal(vm.runInContext("pcEmprestimoDo({ id: 'a1' }, emprestimos).id", ctx), 'e2');
  const html = ler('patrimonio-celular.html');
  assert.match(html, /patrimonio-celular\.js\?v=\d+/);
  assert.match(html, /primeiro-acesso\.js/);
});

test('cadastro aceita foto, mas ela vai pelo envio próprio depois de salvar (o servidor recusa foto no JSON)', () => {
  const js = ler('patrimonio.js');
  const cadastro = js.slice(js.indexOf('async function cadastroPatrimonio'), js.indexOf('async function movimentarPatrimonio'));
  assert.match(cadastro, /tipo: 'file'/);
  assert.match(cadastro, /delete v\.foto/);
  assert.ok(cadastro.indexOf("'/api/patrimonio/bens' + (bem") < cadastro.indexOf('/foto`, foto'), 'salva o equipamento antes de enviar a foto');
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
  const elemento = () => ({ append() {}, replaceChildren() {}, addEventListener() {}, close() {}, isConnected: true });
  const ctx = vm.createContext({
    carregar: {}, console, token: 'sessao-A',
    api: async (metodo, caminho) => caminho.endsWith('/tarefas-casa') ? [] : caminho.endsWith('/pessoas') ? [{ id: 'm1', nome: 'Maria' }] : {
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
    areaTeste: () => { abriram++; return elemento(); },
    carregarTeste: async () => { iniciou(); await aguardando; },
  });
  const js = ler('patrimonio.js');
  vm.runInContext(js.slice(0, js.indexOf("\n$('pt-novo').addEventListener")), ctx);
  vm.runInContext('ptAreaFicha = areaTeste; carregarPatrimonio = carregarTeste; ptContexto.global = true;', ctx);
  await vm.runInContext("fichaPatrimonio('bem1')", ctx);
  const envio = arquivo.enviar();
  await recargaIniciada;
  vm.runInContext("ptSessao++; token = 'sessao-B'", ctx);
  liberar();
  await envio;
  assert.equal(abriram, 1, 'A continuação antiga não pode abrir uma ficha na nova sessão');
});
