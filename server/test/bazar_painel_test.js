const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const ler = (f) => fs.readFileSync(path.join(__dirname, '../web', f), 'utf8');
const menu = require('../web/menu-lateral.js');

test('Bazar tem quatro páginas no painel, no grupo próprio do menu, só para quem tem a permissão', () => {
  const html = ler('painel.html');
  for (const id of ['bazar', 'bazarDoacoes', 'bazarEdicoes', 'bazarEtiquetas']) assert.match(html, new RegExp(`data-painel="${id}"`));
  const grupos = menu.gruposPermitidos(['bazar']);
  assert.deepEqual(grupos.map((g) => g.nome), ['Bazar']);
  assert.deepEqual(grupos[0].itens.map((i) => i.id), ['bazar', 'bazarDoacoes', 'bazarEdicoes', 'bazarEtiquetas']);
  assert.ok(!menu.gruposPermitidos(['painel', 'gestaoCasa']).some((g) => g.nome === 'Bazar'));
  // Cadastro e botões de alteração ficam escondidos para o voluntário (o servidor também recusa).
  assert.match(html, /class="bz-cartao" data-permissao="bazarGerenciar"/);
  assert.match(html, /id="bz-nova-doacao" data-permissao="bazarGerenciar"/);
});

test('bazar.js carrega depois de painel.js (usa carregar) e registra as quatro abas', () => {
  const html = ler('painel.html');
  const scripts = [...html.matchAll(/<script src="\/([^"?]+)\?v=\d+"><\/script>/g)].map((m) => m[1]);
  assert.ok(scripts.indexOf('bazar.js') > scripts.indexOf('painel.js'));
  assert.match(html, /<link rel="stylesheet" href="\/bazar\.css\?v=\d+">/);
  const js = ler('bazar.js');
  for (const aba of ['bazar', 'bazarDoacoes', 'bazarEdicoes', 'bazarEtiquetas']) assert.match(js, new RegExp(`carregar\.${aba} = carregarBazar`));
  for (const rota of ['/api/bazar/itens', '/baixa', '/ajuste', '/entrada', '/api/bazar/doacoes', '/api/bazar/edicoes',
    '/api/bazar/etiquetas.pdf', '/api/bazar/etiquetas/impressas']) assert.ok(js.includes(rota), rota);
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
