const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const M = require('../web/momentos-inicio.js');

function memoria(inicial = {}) {
  const dados = { ...inicial };
  return { getItem: (k) => (k in dados ? dados[k] : null), setItem: (k, v) => { dados[k] = String(v); }, dados };
}

const momento = (id, n) => ({ id, titulo: id, data: '2026-12-13', midias: Array.from({ length: n }, (_, i) => ({ id: id + i })) });

test('vistos: lê com segurança e marca o maior índice visto', () => {
  assert.deepEqual(M.lerVistos(memoria()), {});
  assert.deepEqual(M.lerVistos(memoria({ [M.CHAVE_VISTOS]: 'não é json' })), {});
  assert.deepEqual(M.lerVistos(memoria({ [M.CHAVE_VISTOS]: '[1,2]' })), {});

  const arm = memoria();
  const a = momento('a', 3);
  let vistos = M.marcarVisto(arm, {}, a, 1, ['a']);
  assert.equal(vistos.a, 2);
  vistos = M.marcarVisto(arm, vistos, a, 0, ['a']);
  assert.equal(vistos.a, 2, 'voltar não diminui');
  assert.equal(M.foiVisto(a, vistos), false);
  assert.equal(M.indiceInicial(a, vistos), 2, 'continua de onde parou');
  vistos = M.marcarVisto(arm, vistos, a, 2, ['a']);
  assert.equal(M.foiVisto(a, vistos), true);
  assert.equal(M.indiceInicial(a, vistos), 0, 'já viu tudo: começa do início');
  assert.deepEqual(JSON.parse(arm.dados[M.CHAVE_VISTOS]), { a: 3 });
});

test('vistos: mídia nova acende a bolinha e momentos que saíram são esquecidos', () => {
  const arm = memoria();
  let vistos = M.marcarVisto(arm, { velho: 5 }, momento('a', 2), 1, ['a']);
  assert.deepEqual(vistos, { a: 2 });
  assert.equal(M.foiVisto(momento('a', 3), vistos), false);
  assert.equal(M.indiceInicial(momento('a', 3), vistos), 2);
});

test('rótulo da data', () => {
  const hoje = new Date(2026, 11, 13, 20);
  assert.equal(M.rotuloData('2026-12-13', hoje), 'hoje');
  assert.equal(M.rotuloData('2026-12-12', hoje), 'ontem');
  assert.equal(M.rotuloData('2026-11-30', hoje), '30 nov');
});

test('página inicial e painel carregam os arquivos dos momentos', () => {
  const inicio = fs.readFileSync(path.join(__dirname, '../web/inicio.html'), 'utf8');
  assert.match(inicio, /<script src="\/momentos-inicio\.js\?v=\d+"><\/script>/);
  assert.match(inicio, /<link rel="stylesheet" href="\/momentos-inicio\.css\?v=\d+">/);
  assert.match(inicio, /id="momentos"/);
  const painel = fs.readFileSync(path.join(__dirname, '../web/painel.html'), 'utf8');
  assert.ok(painel.indexOf('/momentos.js?v=') < painel.indexOf('/painel.js?v='), 'momentos.js antes do painel.js (o mapa de abas usa carregarMomentos)');
  assert.match(painel, /data-painel="momentos"/);
  const menu = fs.readFileSync(path.join(__dirname, '../web/menu-lateral.js'), 'utf8');
  assert.match(menu, /id: 'momentos', titulo: 'Momentos', permissao: 'momentos'/);
});
