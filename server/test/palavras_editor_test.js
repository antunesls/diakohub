const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const f = require('../web/palavras-editor.js');
const semIds = (blocos) => blocos.map(({ id, ...b }) => b);

test('texto com marcas vira blocos e volta igual', () => {
  const texto = '# A mesa (10 min)\n\nJesus **serviu a mesa** (Lc 22.19).\n\n[Imagem: Mapa]\n\n# Fim\n\nAmém.';
  const blocos = f.lerTexto(texto);
  assert.deepEqual(semIds(blocos), [
    { tipo: 'topico', titulo: 'A mesa', min: 10 },
    { tipo: 'texto', texto: 'Jesus **serviu a mesa** (Lc 22.19).' },
    { tipo: 'imagem', legenda: 'Mapa' },
    { tipo: 'topico', titulo: 'Fim', min: null },
    { tipo: 'texto', texto: 'Amém.' },
  ]);
  assert.equal(f.escreverTexto(blocos), texto);
});

test('linhas seguidas são um parágrafo; imagem no meio da frase sai para depois dela', () => {
  assert.equal(f.escreverTexto(f.lerTexto('Uma\nduas.\r\n\r\nVeja [Imagem: Mapa] aqui.')), 'Uma duas.\n\nVeja aqui.\n\n[Imagem: Mapa]');
  assert.deepEqual(semIds(f.lerTexto('')), [{ tipo: 'texto', texto: '' }]);
});

test('destacar liga e desliga, sem espaços nas pontas', () => {
  assert.equal(f.alternarDestaque('Deus é amor. Sempre.', 0, 13), '**Deus é amor.** Sempre.');
  assert.equal(f.alternarDestaque('**Deus é amor.** Sempre.', 3, 4), 'Deus é amor. Sempre.');
});

test('o ponto da referência não termina a frase', () => {
  const t = 'Ele correu (Lc 15.20). E abraçou!';
  assert.deepEqual(f.frasesDe(t).map(([a, b]) => t.slice(a, b).trim()), ['Ele correu (Lc 15.20).', 'E abraçou!']);
});

test('livros iguais aos do servidor, com os 1189 capítulos', () => {
  const dart = fs.readFileSync(path.join(__dirname, '../../packages/diako_core/lib/src/palavra.dart'), 'utf8');
  const doServidor = [...dart.matchAll(/^ {2}LivroBiblia\(\d+, '([^']+)', '([^']+)'/gm)].map((m) => [m[1], m[2]]);
  assert.deepEqual(f.LIVROS.map((l) => l.slice(0, 2)), doServidor);
  assert.equal(f.LIVROS.reduce((s, l) => s + l[2], 0), 1189);
});

test('montar referência: um versículo, faixa e o que corrigir', () => {
  const lc = f.LIVROS.findIndex((l) => l[1] === 'Lc');
  assert.equal(f.montarReferencia(lc, '15', '11', '13'), 'Lc 15.11-13');
  assert.equal(f.montarReferencia(lc, '15', '20', ''), 'Lc 15.20');
  assert.equal(f.montarReferencia(lc, '15', '20', '20'), 'Lc 15.20');
  assert.throws(() => f.montarReferencia(-1, '1', '1', ''), /livro/);
  assert.throws(() => f.montarReferencia(lc, '25', '1', ''), /24 capítulos/);
  assert.throws(() => f.montarReferencia(lc, '15', '', ''), /versículo/);
  assert.throws(() => f.montarReferencia(lc, '15', '13', '11'), /depois do primeiro/);
});

test('inserir versículo onde está o cursor', () => {
  const por = (t, pos) => { const r = f.porReferencia(t, pos, 'Jo 3.16'); return [r.texto, r.cursor]; };
  assert.deepEqual(por('', 0), ['Jo 3.16', 7]);
  assert.deepEqual(por('Deus amou', Infinity), ['Deus amou (Jo 3.16)', 19]);
  assert.deepEqual(por('Deus amou.', 9), ['Deus amou (Jo 3.16).', 19]);
  assert.equal(por('Deus amou o mundo', 10)[0], 'Deus amou (Jo 3.16) o mundo');
  assert.equal(por('Leia (', 6)[0], 'Leia (Jo 3.16');
  // Não corta a frase destacada, e as frases seguintes continuam destacadas.
  assert.equal(por('**Deus amou.** Sim, **amou**.', 4)[0], '**Deus amou.** (Jo 3.16) Sim, **amou**.');
});

test('marca no texto as referências achadas, sem confundir a curta com a longa', () => {
  const t = 'Jo 3.1 e Jo 3.16, Lc 15.20 e Lc 15.20-22.';
  const achadas = f.acharEscritas(t, ['Jo 3.1', 'Jo 3.16', 'Lc 15.20', 'Lc 15.20-22']);
  assert.deepEqual(achadas.map((a) => t.slice(a.inicio, a.fim)), ['Jo 3.1', 'Jo 3.16', 'Lc 15.20', 'Lc 15.20-22']);
});
