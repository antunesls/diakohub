const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ler = arquivo => fs.readFileSync(path.join(__dirname, '../web', arquivo), 'utf8');

test('impressão oficial de membros e LGPD baixa PDF privado em vez de imprimir HTML', () => {
  const codigo = ler('painel.js');
  assert.match(codigo, /\/api\/membros\/relatorio\.pdf/);
  assert.match(codigo, /termo-lgpd\.pdf/);
  assert.doesNotMatch(codigo, /window\.print\(\)/);
});

test('PDF e CSV do patrimônio enviam filtros iguais aos da tela', () => {
  const codigo = ler('patrimonio.js');
  const inicio = codigo.indexOf('const ptQueryEscopo =');
  const fim = codigo.indexOf("$('pt-pdf')", inicio);
  const campos = { 'pt-escopo': 'louvor', 'pt-busca': 'Cabo', 'pt-situacao': 'manutencao' };
  const contexto = vm.createContext({ URLSearchParams, ptCategoria: 'Som', $: id => ({ value: campos[id] }) });
  vm.runInContext(codigo.slice(inicio, fim), contexto);
  const consulta = vm.runInContext('ptQueryEscopo()', contexto);
  const qs = new URLSearchParams(consulta.slice(1));
  assert.equal(qs.get('ministerioId'), 'louvor');
  assert.equal(qs.get('busca'), 'Cabo');
  assert.equal(qs.get('situacao'), 'manutencao');
  assert.equal(qs.get('categoria'), 'Som');
});
