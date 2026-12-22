const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { linkGoogle, textoIcs } = require('../web/agenda-culto.js');

const culto = { data: '2026-12-27', hora: '19:30' };

test('agenda do culto: horário de Brasília em UTC, 2 horas, no Google e no .ics', () => {
  const q = new URL(linkGoogle(culto, 'Violão — Culto', 'Igreja')).searchParams;
  assert.equal(q.get('dates'), '20261227T223000Z/20261228T003000Z');
  assert.equal(q.get('text'), 'Violão — Culto');
  const ics = textoIcs([culto], () => 'Voz, Violão', 'Igreja');
  assert.match(ics, /DTSTART:20261227T223000Z\r\nDTEND:20261228T003000Z/);
  assert.match(ics, /SUMMARY:Voz\\, Violão/);
});

test('Minha Escala e página do convidado oferecem "+ Agenda"', () => {
  for (const pagina of ['minha-escala.html', 'convidado.html']) {
    const html = fs.readFileSync(path.join(__dirname, '../web', pagina), 'utf8');
    assert.match(html, /src="\/agenda-culto\.js\?v=1"/, pagina);
    assert.match(html, /botaoAgenda\(c, /, pagina);
  }
});
