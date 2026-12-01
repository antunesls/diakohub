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
  for (const id of ['bazarResumo', 'bazar', 'bazarCaixa', 'bazarDoacoes', 'bazarEdicoes', 'bazarEtiquetas']) assert.match(html, new RegExp(`data-painel="${id}"`));
  const grupos = menu.gruposPermitidos(['bazar']);
  assert.deepEqual(grupos.map((g) => g.nome), ['Bazar']);
  assert.deepEqual(grupos[0].itens.map((i) => i.id), ['bazarPdv', 'bazarResumo', 'bazar', 'bazarEquipe', 'bazarDoacoes', 'bazarEdicoes', 'bazarEtiquetas']);
  assert.equal(grupos[0].itens[0].href, '/bazar/pdv');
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
  for (const aba of ['bazar', 'bazarCaixa', 'bazarDoacoes', 'bazarEdicoes', 'bazarEtiquetas']) assert.ok(js.includes(`carregar.${aba} = carregarBazar`), aba);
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
  assert.match(html, /data-painel="bazarEquipe"/);
  assert.ok(js.includes('carregar.bazarEquipe = carregarEquipeBazar'));
  for (const rota of ['/api/bazar/pessoas', '/turnos', '/foto', '/api/bazar/fotos/']) assert.ok(js.includes(rota), rota);
  // O texto da escala não leva link (avisos a membros só levam o da Minha Escala).
  const texto = js.slice(js.indexOf('function textoEquipeBazar'), js.indexOf("$('bz-eq-copiar')"));
  assert.doesNotMatch(texto, /https?:|\/bazar/);
  assert.ok(vitrine.includes("fetch('/api/public/bazar')"));
  assert.match(vitrine, /name="viewport"/);
  for (const ancora of ['id="estoque"', 'id="caixa"', 'id="pdv"', 'id="equipe"', 'id="edicoes"', 'id="relatorios"']) assert.ok(ajuda.includes(ancora), ancora);
  assert.match(html, /href="\/ajuda\/bazar/);
});
