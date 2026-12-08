const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const ler = (f) => fs.readFileSync(path.join(__dirname, '../web', f), 'utf8');
const menu = require('../web/menu-lateral.js');

function exportarEstoque(itens, doador = '') {
  const js = ler('bazar.js');
  const trecho = js.slice(js.indexOf("$('bz-exportar').addEventListener"), js.indexOf('// ---------- Doações'));
  let exportar, conteudo;
  vm.runInNewContext(trecho, {
    $: () => ({ addEventListener: (_, fn) => { exportar = fn; } }),
    itensFiltradosBazar: () => itens, doacaoBazar: () => ({ doador }),
    URL: { createObjectURL: () => 'blob:estoque', revokeObjectURL() {} },
    Blob: class { constructor(partes) { conteudo = partes.join(''); } },
    el: () => ({ click() {}, remove() {} }), document: { body: { append() {} } },
    diaIso: () => '2026-12-01', setTimeout() {},
  });
  exportar();
  return conteudo;
}

const itemCsv = { codigo: 'BZ-0001', nome: 'Peça', categoria: 'Outros', tipo: 'quantidade',
  precoCentavos: -1250, quantidade: -2, situacao: 'disponivel', etiquetaImpressa: false };

test('CSV do estoque neutraliza fórmulas textuais, inclusive após espaços e controles', () => {
  const prefixos = ['=', '+', '-', '@', '\t', '\r', '  =', ' \u0000\u001f+', '\n -', '\u00a0@', ' \ttexto', ' \rtexto'];
  for (const prefixo of prefixos) {
    const texto = prefixo + '1+1';
    const csv = exportarEstoque([{ ...itemCsv, codigo: texto, nome: texto, categoria: texto, situacao: texto }], texto);
    const protegido = `"'${texto}"`;
    assert.ok(csv.includes([protegido, protegido, protegido, '"Quantidade"', '"-12,50"', '"-2"', protegido, protegido, '"não"'].join(';')), JSON.stringify(texto));
  }
});

test('CSV do estoque mantém BOM, colunas, CRLF, aspas e números negativos sem apóstrofo', () => {
  const csv = exportarEstoque([{ ...itemCsv, nome: 'Peça; "ótima"\r\nNova' }]);
  assert.equal(csv, '\uFEFF"Código";"Descrição";"Categoria";"Tipo";"Preço";"Quantidade";"Situação";"Doação";"Etiqueta impressa"\r\n' +
    '"BZ-0001";"Peça; ""ótima""\r\nNova";"Outros";"Quantidade";"-12,50";"-2";"disponivel";"";"não"');
  assert.ok(exportarEstoque([{ ...itemCsv, quantidade: '-1+1' }]).includes('"\'-1+1"'));
});

test('Bazar tem suas páginas no painel, no grupo próprio do menu, só para quem tem a permissão', () => {
  const html = ler('painel.html');
  for (const id of ['bazarPassos', 'bazar', 'bazarCaixa', 'bazarEdicoes']) assert.match(html, new RegExp(`data-painel="${id}"`));
  const grupos = menu.gruposPermitidos(['bazar']);
  assert.deepEqual(grupos.map((g) => g.nome), ['Bazar']);
  assert.deepEqual(grupos[0].itens.map((i) => i.id), ['bazarPassos', 'bazarPdv', 'bazar', 'bazarEdicoes']);
  assert.equal(grupos[0].itens[1].href, '/bazar/pdv');
  // Doações, etiquetas, equipe e o resumo do dia viraram passos, não páginas soltas.
  for (const id of ['bazarResumo', 'bazarDoacoes', 'bazarEtiquetas', 'bazarEquipe']) assert.doesNotMatch(html, new RegExp(`data-painel="${id}"`));
  // O caixa só aparece para quem abre e fecha caixa.
  assert.ok(menu.gruposPermitidos(['bazar', 'bazarCaixa'])[0].itens.some((i) => i.id === 'bazarCaixa'));
  // Relatórios: permissão própria (tesouraria pode ver sem mexer no estoque).
  assert.match(html, /data-painel="bazarRelatorios"/);
  assert.ok(menu.gruposPermitidos(['bazar', 'bazarRelatorios'])[0].itens.some((i) => i.id === 'bazarRelatorios'));
  assert.ok(!menu.gruposPermitidos(['painel', 'gestaoCasa']).some((g) => g.nome === 'Bazar'));
  // Cadastro e botões de alteração ficam escondidos para o voluntário (o servidor também recusa).
  assert.match(html, /class="bz-cartao" data-permissao="bazarGerenciar"/);
  assert.match(html, /id="bz-nova-doacao" data-permissao="bazarGerenciar"/);
});

test('bazar.js carrega depois de painel.js (usa carregar) e registra as abas', () => {
  const html = ler('painel.html');
  const scripts = [...html.matchAll(/<script src="\/([^"?]+)\?v=\d+"><\/script>/g)].map((m) => m[1]);
  assert.ok(scripts.indexOf('bazar.js') > scripts.indexOf('painel.js'));
  assert.match(html, /<link rel="stylesheet" href="\/bazar\.css\?v=\d+">/);
  const js = ler('bazar.js');
  for (const aba of ['bazar', 'bazarCaixa', 'bazarEdicoes', 'bazarPassos', 'bazarRelatorios']) assert.ok(js.includes(`carregar.${aba} = `), aba);
  for (const rota of ['/api/bazar/itens', '/baixa', '/ajuste', '/entrada', '/api/bazar/doacoes', '/api/bazar/edicoes',
    '/api/bazar/etiquetas.pdf', '/api/bazar/etiquetas/impressas', '/api/bazar/caixas', '/movimentos', '/fechar', '/cancelar',
    '/api/bazar/relatorio?edicao=', '/api/bazar/resumo', '/api/bazar/relatorio.pdf', '/api/bazar/relatorio.csv', '/promocoes']) {
    assert.ok(js.includes(rota), rota);
  }
});

test('valores em reais viram centavos inteiros', () => {
  const js = ler('bazar.js');
  const trecho = js.slice(js.indexOf('/** 2500'), js.indexOf('const dataBazar'));
  const ctx = {};
  vm.runInNewContext(`${trecho}; this.centavos = centavosBazar; this.reais = reaisBazar;`, ctx);
  assert.equal(ctx.centavos('15'), 1500);
  assert.equal(ctx.centavos('15,5'), 1550);
  assert.equal(ctx.centavos('R$ 1.234,50'), 123450);
  assert.equal(ctx.centavos('0,10'), 10);
  assert.equal(ctx.centavos('19.90'), 1990);
  assert.equal(ctx.centavos('1,999'), null);
  assert.equal(ctx.centavos('abc'), null);
  assert.equal(ctx.centavos(''), null);
  assert.equal(ctx.reais(318450).replace(/\s/g, ' '), 'R$ 3.184,50');
});

test('PDV do celular: página própria, mesma sessão do painel, total conferido pelo servidor', () => {
  const html = ler('bazar-pdv.html');
  const js = ler('bazar-pdv.js');
  assert.match(html, /name="viewport"[^>]*width=device-width/);
  assert.match(html, /<script src="\/bazar-pdv\.js\?v=\d+"><\/script>/);
  assert.match(html, /<link rel="stylesheet" href="\/bazar-pdv\.css\?v=\d+">/);
  assert.ok(html.indexOf('primeiro-acesso.js') < html.indexOf('bazar-pdv.js'));
  assert.match(js, /const CHAVE = 'diako_token'/);
  for (const rota of ['/api/bazar/pdv', '/api/bazar/vendas', '/api/bazar/pix.png', '/api/bazar/pix?valor=']) assert.ok(js.includes(rota), rota);
  assert.match(js, /totalEsperado: t/);
  // Leitura do QR só aparece quando o navegador sabe ler (Chrome no Android); senão, digita o código.
  assert.match(js, /'BarcodeDetector' in window/);
});

test('PDV acha o item pelo número, com ou sem BZ e zeros', () => {
  const js = ler('bazar-pdv.js');
  const trecho = js.slice(js.indexOf('/** "42"'), js.indexOf('function mostrarErro'));
  const ctx = { estado: { dados: { itens: [{ numero: 42, codigo: 'BZ-0042' }, { numero: 7, codigo: 'BZ-0007' }] } } };
  vm.runInNewContext(`${trecho}; this.achar = itemPorCodigo;`, ctx);
  for (const t of ['42', 'bz-0042', 'BZ0042', ' BZ-42 ', '0042']) assert.equal(ctx.achar(t)?.numero, 42, t);
  assert.equal(ctx.achar('7')?.codigo, 'BZ-0007');
  assert.equal(ctx.achar('bolo'), null);
  assert.equal(ctx.achar('99'), null);
});

test('etapa 4: vitrine pública, equipe, foto da peça e ajuda', () => {
  const html = ler('painel.html');
  const js = ler('bazar.js');
  const vitrine = ler('bazar.html');
  const ajuda = ler('ajuda-bazar.html');
  assert.match(html, /data-corpo="equipe"/);
  assert.ok(js.includes('carregarEquipeBazar(e.id)'));
  for (const rota of ['/api/bazar/pessoas', '/turnos', '/foto', '/api/bazar/fotos/']) assert.ok(js.includes(rota), rota);
  // O texto da escala não leva link (avisos a membros só levam o da Minha Escala).
  const texto = js.slice(js.indexOf('function textoEquipeBazar'), js.indexOf("$('bz-eq-copiar')"));
  assert.doesNotMatch(texto, /https?:|\/bazar/);
  assert.ok(vitrine.includes("fetch('/api/public/bazar')"));
  assert.match(vitrine, /name="viewport"/);
  for (const ancora of ['id="estoque"', 'id="caixa"', 'id="pdv"', 'id="equipe"', 'id="edicoes"', 'id="relatorios"']) assert.ok(ajuda.includes(ancora), ancora);
  assert.match(html, /href="\/ajuda\/bazar/);
});

function passosBazar() {
  const js = ler('bazar.js');
  const trecho = js.slice(js.indexOf('const PASSOS_BAZAR'), js.indexOf('function edicaoPassosBazar'));
  const ctx = {
    dataBazar: (iso) => iso.split('-').reverse().join('/'),
    periodoBazar: (e) => `${e.inicio} a ${e.fim}`,
  };
  vm.runInNewContext(`${trecho}; this.situacao = situacaoPassosBazar; this.sugerido = passoSugeridoBazar; this.passos = PASSOS_BAZAR;`, ctx);
  return ctx;
}
const edicaoTeste = (mais = {}) => ({ id: 'e1', nome: 'Natal', estado: 'planejada', inicio: '2026-12-13', fim: '2026-12-14',
  horario: '9h às 17h', local: 'Salão', assinaturas: { pastor1: 'A', pastor2: 'B', lider1: 'C', lider2: 'D' }, turnos: [], ...mais });
const vazioBazar = { itens: [], doacoes: [], caixas: [] };

test('passo a passo: 8 passos na ordem do trabalho, sem edição abre em Preparar', () => {
  const { situacao, sugerido, passos } = passosBazar();
  assert.equal(passos.map((p) => p.id).join(' '), 'preparar doacoes etiquetas equipe abrir vender fechar contas');
  const s = situacao(undefined, vazioBazar, '2026-12-02');
  assert.equal(s.preparar.st, 'falta');
  assert.equal(sugerido(undefined, s, '2026-12-02'), 'preparar');
});

test('passo a passo: antes do bazar abre no primeiro passo que falta', () => {
  const { situacao, sugerido } = passosBazar();
  const dados = {
    itens: [{ quantidade: 1, etiquetaImpressa: true }, { quantidade: 2, etiquetaImpressa: false }, { quantidade: 0, etiquetaImpressa: false }],
    doacoes: [{ agradecido: true }], caixas: [],
  };
  const e = edicaoTeste({ turnos: [{ pessoas: ['Ana'] }, { pessoas: [] }] });
  const s = situacao(e, dados, '2026-12-02');
  assert.equal(s.preparar.st, 'feito');
  assert.equal(s.doacoes.st, 'feito');
  assert.equal(s.etiquetas.st, 'anda');
  assert.equal(s.etiquetas.resumo, '1 peça sem etiqueta');
  assert.equal(s.equipe.st, 'anda');
  assert.equal(s.abrir.st, 'espera');
  assert.equal(sugerido(e, s, '2026-12-02'), 'etiquetas');
  // Falta de assinatura deixa Preparar pela metade e é ele que abre.
  const sem = edicaoTeste({ assinaturas: { pastor1: 'A' } });
  const s2 = situacao(sem, dados, '2026-12-02');
  assert.equal(s2.preparar.st, 'anda');
  assert.equal(sugerido(sem, s2, '2026-12-02'), 'preparar');
});

test('passo a passo: no dia abre em Abrir e depois em Vender; após o último dia, em Fechar', () => {
  const { situacao, sugerido } = passosBazar();
  const e = edicaoTeste({ estado: 'aberta' });
  let s = situacao(e, vazioBazar, '2026-12-13');
  assert.equal(s.abrir.st, 'anda');
  assert.equal(sugerido(e, s, '2026-12-13'), 'abrir');
  const comCaixa = { ...vazioBazar, caixas: [{ edicaoId: 'e1', estado: 'aberto' }, { edicaoId: 'outra', estado: 'aberto' }] };
  s = situacao(e, comCaixa, '2026-12-13');
  assert.equal(s.abrir.st, 'feito');
  assert.equal(s.vender.resumo, '1 caixa aberto');
  assert.equal(sugerido(e, s, '2026-12-13'), 'vender');
  assert.equal(sugerido(e, s, '2026-12-15'), 'fechar');
});

test('passo a passo: encerrada com caixa aberto fica em Fechar; tudo fechado vai para Prestar contas', () => {
  const { situacao, sugerido } = passosBazar();
  const e = edicaoTeste({ estado: 'encerrada' });
  let s = situacao(e, { ...vazioBazar, caixas: [{ edicaoId: 'e1', estado: 'aberto' }] }, '2026-12-20');
  assert.equal(s.fechar.st, 'anda');
  assert.equal(sugerido(e, s, '2026-12-20'), 'fechar');
  s = situacao(e, { ...vazioBazar, caixas: [{ edicaoId: 'e1', estado: 'fechado' }] }, '2026-12-20');
  assert.equal(s.fechar.st, 'feito');
  assert.equal(s.contas.st, 'pronto');
  assert.equal(sugerido(e, s, '2026-12-20'), 'contas');
});

function passosSimplesBazar() {
  const ctx = passosBazar();
  const js = ler('bazar.js');
  const trecho = js.slice(js.indexOf('const PASSOS_BAZAR'), js.indexOf('function edicaoPassosBazar'));
  const sandbox = { reaisBazar: (c) => `R$ ${(c / 100).toFixed(2)}`, dataBazar: ctx.dataBazar, periodoBazar: ctx.periodoBazar };
  vm.runInNewContext(`${trecho}; this.simples = situacaoSimplesBazar; this.passosDe = passosDaEdicaoBazar; this.lista = PASSOS_SIMPLES_BAZAR; this.sugerido = passoSugeridoBazar;`, sandbox);
  return sandbox;
}

test('edição simplificada: 4 passos (vendas, despesas, fechar, balanço); a completa segue com 8', () => {
  const { passosDe, lista } = passosSimplesBazar();
  assert.equal(lista.map((p) => p.id).join(' '), 's-vendas s-despesas s-fechar s-balanco');
  assert.equal(passosDe({ modo: 'simples' }).length, 4);
  assert.equal(passosDe({ modo: 'completo' }).length, 8);
  assert.equal(passosDe(undefined).length, 8);
  const html = ler('painel.html');
  for (const id of lista.map((p) => p.id)) assert.match(html, new RegExp(`data-corpo="${id}"`), id);
});

test('edição simplificada: a situação sai do caixa e o balanço só fica final com o caixa fechado', () => {
  const { simples, sugerido } = passosSimplesBazar();
  const e = { id: 'e1', modo: 'simples', estado: 'aberta' };
  const aberto = { edicaoId: 'e1', estado: 'aberto', trocoCentavos: 10000, movimentos: [], resumo: { totalCentavos: 0 } };
  let s = simples(e, { caixas: [aberto] });
  assert.equal(s['s-vendas'].st, 'falta');
  assert.equal(s['s-despesas'].st, 'espera');
  assert.equal(s['s-balanco'].st, 'espera');
  assert.equal(sugerido(e, s, '2026-12-08'), 's-vendas');
  s = simples(e, { caixas: [{ ...aberto, resumo: { totalCentavos: 220000 }, movimentos: [{ tipo: 'vale', valorCentavos: 100 }, { tipo: 'vale', anulado: true }] }] });
  assert.equal(s['s-vendas'].st, 'anda');
  assert.equal(s['s-vendas'].resumo, 'R$ 2200.00 lançados');
  assert.equal(s['s-despesas'].resumo, '1 despesa');
  assert.equal(s['s-fechar'].st, 'falta');
  assert.equal(s['s-balanco'].resumo, 'Parcial');
  const fechado = { ...aberto, estado: 'fechado', resumo: { totalCentavos: 220000 }, fechamento: { diferencaCentavos: -500 } };
  s = simples({ ...e, estado: 'encerrada' }, { caixas: [fechado] });
  assert.deepEqual(['s-vendas', 's-despesas', 's-fechar'].map((id) => s[id].st), ['feito', 'feito', 'feito']);
  assert.equal(s['s-fechar'].resumo, 'Diferença R$ -5.00');
  assert.equal(s['s-balanco'].st, 'pronto');
  assert.equal(sugerido({ ...e, estado: 'encerrada' }, s, '2026-12-08'), 's-balanco');
});

test('nova edição pergunta simplificada ou completa; simplificada não tem estoque, site nem TV no formulário', () => {
  const js = ler('bazar.js');
  assert.ok(js.includes('escolherModoEdicaoBazar'));
  assert.ok(js.includes("v.modo = 'simples'") && js.includes('trocoCentavos'));
  assert.ok(js.includes('/completa'));
  assert.ok(js.includes('/lancamentos'));
});

test('Auditoria: busca no texto todo, filtro do Bazar e rótulos das ações novas', () => {
  const html = ler('painel.html');
  const secao = html.slice(html.indexOf('data-painel="auditoria"'), html.indexOf('data-painel="recados"'));
  assert.ok(secao.includes('id="aud-busca"') && secao.includes('id="aud-contagem"'));
  assert.ok(secao.includes('name="filtro-auditoria" value="bazar"'));
  const js = ler('painel.js');
  assert.match(js, /\$\('aud-busca'\)\.addEventListener\('input'/);
  // Paginação no servidor: pede só a página, não o registro inteiro.
  assert.match(js, /new URLSearchParams\(\{ pagina: paginaAuditoria, porPagina: \$\('aud-por-pagina'\)\.value \}\)/);
  assert.ok(!js.includes("/api/auditoria?limite=1000"));
  for (const id of ['aud-anterior', 'aud-proxima', 'aud-por-pagina', 'aud-pagina-atual']) assert.ok(html.includes(`id="${id}"`), id);
  for (const acao of ['lancamento-anulado', 'edicao-completa', 'venda-cancelada', 'caixa-fechado', 'conta-vinculada'])
    assert.ok(js.includes(`'${acao}':`), acao);
  assert.ok(!/desenharAuditoria[\s\S]{0,2500}innerHTML/.test(js.slice(js.indexOf('function desenharAuditoria'), js.indexOf('async function carregarAuditoria'))));
});
