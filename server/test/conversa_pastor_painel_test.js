const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { situacaoMensagemPastor, respostasNovasPastor } = require('../web/conversa-pastor.js');
const menu = require('../web/menu-lateral.js');

test('situação da mensagem: enviada, no tablet e vista', () => {
  assert.equal(situacaoMensagemPastor({}), 'Enviada');
  assert.equal(situacaoMensagemPastor({ entregueEm: 'x' }), 'No tablet');
  assert.equal(situacaoMensagemPastor({ entregueEm: 'x', vistaEm: 'y' }), 'Vista pelo pastor');
  assert.equal(situacaoMensagemPastor({ doTablet: true }), '');
});

test('o aviso do menu conta só as respostas do pastor ainda não lidas', () => {
  const ms = [
    { doTablet: true, criadoEm: '2026-12-27T19:00:00.000' },
    { doTablet: false, criadoEm: '2026-12-27T19:05:00.000' },
    { doTablet: true, criadoEm: '2026-12-27T19:10:00.000' },
  ];
  assert.equal(respostasNovasPastor(ms, null), 2);
  assert.equal(respostasNovasPastor(ms, '2026-12-27T19:00:00.000'), 1);
});

test('a página só entra no menu de quem tem a permissão', () => {
  const ids = (ps) => menu.gruposPermitidos(ps).flatMap((g) => g.itens.map((i) => i.id));
  assert.ok(ids(['falarComPastor']).includes('conversaPastor'));
  assert.ok(!ids(['painel', 'recados', 'mensagens']).includes('conversaPastor'));
  const html = fs.readFileSync(path.join(__dirname, '../web/painel.html'), 'utf8');
  assert.ok(html.includes('data-painel="conversaPastor"'));
});

test('o painel só inicia depois de carregar os scripts que registram as abas', () => {
  const js = fs.readFileSync(path.join(__dirname, '../web/painel.js'), 'utf8');
  assert.match(js, /if \(token\) document\.addEventListener\('DOMContentLoaded', iniciar\);/);
});
