const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

test('painel carrega a versão atual das escalas, não a versão anterior em cache', () => {
  const html = fs.readFileSync(path.join(__dirname, '../web/painel.html'), 'utf8');
  assert.match(html, /<script src="\/escalas\.js\?v=31"><\/script>/);
  assert.doesNotMatch(html, /<script src="\/escalas\.js\?v=(?:[1-9]|1[0-7]|2[0-9])"><\/script>/);
  assert.ok(html.indexOf('/horarios-escalas.js?v=2') < html.indexOf('/escalas.js?v=31'));
  assert.match(html, /<link rel="icon" href="\/icone-192\.png" sizes="192x192" type="image\/png">/);
});
