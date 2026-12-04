const { test } = require('node:test');
const assert = require('node:assert/strict');
const { preencherModeloCasais, partesModeloCasais } = require('../web/modelos-casais.js');

const casal = { nome: 'Ana', conjugeNome: 'Bruno', anos: 10, dataAniversario: '2026-11-18' };

test('preenche os campos como o servidor', () => {
  assert.equal(preencherModeloCasais('{nomes} · {tempo} · {anos} · {data} · {igreja} · {nome}', casal, 'Igreja X'),
    'Ana e Bruno · 10 anos de casamento · 10 · 18/11/2026 · Igreja X · {nome}');
  assert.equal(preencherModeloCasais('{tempo}', { ...casal, anos: 1 }, ''), '1 ano de casamento');
  assert.equal(preencherModeloCasais('{constructor}', casal, ''), '{constructor}');
});

test('partes separam campos desconhecidos para a prévia destacar', () => {
  assert.deepEqual(partesModeloCasais('Oi *{nomes}* {nome}!', casal, ''),
    [{ texto: 'Oi *' }, { texto: 'Ana e Bruno' }, { texto: '* ' }, { desconhecido: '{nome}' }, { texto: '!' }]);
});
