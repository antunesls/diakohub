const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { textoAvisoCulto, textoAvisoMes, linkWhatsappTexto, SEPARADOR_AVISO } = require('../web/aviso-whatsapp.js');

const LINK = 'https://igreja.exemplo/minha-escala';

test('aviso de um culto do louvor: cartão da equipe, linha e repertório com tom e 1ª nota', () => {
  const texto = textoAvisoCulto({
    culto: { titulo: 'Dom 06/12 · 9h', nome: 'Culto', ceia: true },
    equipe: [['Ministro', ['Ana']], ['Vocal', ['Bruno', 'Carla']], ['Bateria', []]],
    musicas: [{ titulo: 'Grande é o Senhor', tom: 'A', primeiraNota: 'E' }, { titulo: 'Lugar Secreto' }],
    link: LINK,
  });
  assert.equal(texto, [
    '📅 *Dom 06/12 · 9h* — Santa Ceia',
    '> *Ministro:* Ana',
    '> Vocal: Bruno e Carla',
    '',
    SEPARADOR_AVISO,
    '',
    '🎵 *Repertório*',
    '1. Grande é o Senhor — `A` · 1ª nota `E`',
    '2. Lugar Secreto',
    '',
    `Ouça e ensaie: ${LINK}`,
  ].join('\n'));
});

test('o aviso nunca leva link do YouTube', () => {
  const texto = textoAvisoCulto({
    culto: { titulo: 'Dom 06/12 · 9h' },
    musicas: [{ titulo: 'Ousado Amor', tom: 'C', youtube: 'https://www.youtube.com/watch?v=aaaaaaaaaaa' }], link: LINK,
  });
  assert.doesNotMatch(texto, /youtu/);
});

test('observação da escala entra no fim do cartão, linha a linha, com 📝 na primeira', () => {
  const texto = textoAvisoCulto({ culto: { titulo: 'Dom 06/12 · 19h' }, equipe: [['Ministro', ['Ana']]],
    observacao: 'Ensaio sábado 17h\n\nChegar 18h30 ' });
  assert.equal(texto, '📅 *Dom 06/12 · 19h*\n> *Ministro:* Ana\n> 📝 Ensaio sábado 17h\n> Chegar 18h30');
});

test('ministro a definir, culto sem músicas e escala sem repertório', () => {
  const louvor = textoAvisoCulto({ culto: { titulo: 'Qui 31/12 · 19h', nome: 'Culto da Virada' },
    equipe: [['Ministro', []], ['Vocal', ['Ana S.', 'Ana L.']]], musicas: [], link: LINK });
  assert.match(louvor, /^📅 \*Qui 31\/12 · 19h\* — Culto da Virada\n> \*Ministro:\* _a definir_\n> Vocal: Ana S\. e Ana L\./);
  assert.match(louvor, /🎵 \*Repertório\*\n_O ministro ainda vai escolher\._/);
  assert.match(louvor, /Veja sua escala: /);
  const pastoral = textoAvisoCulto({ culto: { titulo: 'Dom 06/12 · 9h', tema: 'Gratidão' },
    equipe: [['Direção', ['Bruno']], ['Pregação', ['Pr. João']]] });
  assert.equal(pastoral, '📅 *Dom 06/12 · 9h*\n> *Pregação:* Pr. João\n> Direção: Bruno\n> Tema: Gratidão');
});

test('aviso do ministro (sem equipe) traz só a data e o repertório', () => {
  const texto = textoAvisoCulto({ culto: { titulo: 'Domingo, 06/12 · 19h' }, musicas: [{ titulo: 'Abertura', tom: 'G' }] });
  assert.equal(texto, `📅 *Domingo, 06/12 · 19h*\n\n${SEPARADOR_AVISO}\n\n🎵 *Repertório*\n1. Abertura — \`G\``);
});

test('texto do mês ganha a linha e o link; o link do WhatsApp leva o texto codificado', () => {
  assert.equal(textoAvisoMes('*Louvor · dezembro*', LINK, true), `*Louvor · dezembro*\n\n${SEPARADOR_AVISO}\nOuça e ensaie na Minha Escala: ${LINK}`);
  assert.equal(textoAvisoMes('*Pastoral · dezembro*', LINK), `*Pastoral · dezembro*\n\n${SEPARADOR_AVISO}\nVeja sua escala na Minha Escala: ${LINK}`);
  assert.equal(textoAvisoMes('*Louvor*', ''), '*Louvor*');
  assert.equal(linkWhatsappTexto('*Oi* & tchau'), 'https://api.whatsapp.com/send/?text=*Oi*%20%26%20tchau');
});

test('painel e Minha Escala carregam o aviso e o painel não tem mais o cartão antigo', () => {
  const painel = fs.readFileSync(path.join(__dirname, '../web/painel.html'), 'utf8');
  assert.match(painel, /<script src="\/aviso-whatsapp\.js\?v=5"><\/script>\r?\n<script src="\/escalas\.js/);
  assert.match(painel, /id="escala-avisar"/);
  assert.doesNotMatch(painel, /id="escala-whatsapp"/);
  const minha = fs.readFileSync(path.join(__dirname, '../web/minha-escala.html'), 'utf8');
  assert.match(minha, /<script src="\/aviso-whatsapp\.js\?v=5"><\/script>/);
  assert.match(minha, /Avisar o grupo do louvor/);
});
