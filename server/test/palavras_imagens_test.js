const { test } = require('node:test');
const assert = require('node:assert/strict');

const {
  chaveLegenda, marcaImagem, trocarLegendaNoTexto, inserirMarcaImagem, usoDasImagens, legendaDoArquivo,
} = require('../web/palavras-imagens.js');

test('legendas comparadas sem acento, maiúsculas nem espaços sobrando', () => {
  assert.equal(chaveLegenda('  MAPA   de Israél '), chaveLegenda('mapa de israel'));
  assert.equal(marcaImagem(' Mapa '), '[Imagem: Mapa]');
});

test('renomear troca só as marcas daquela legenda', () => {
  const texto = 'Veja [Imagem: mapa de ISRAEL] e [imagem:Outra].\n\n[Imagem: Mapa de Israel]';
  assert.equal(trocarLegendaNoTexto(texto, 'Mapa de Israel', 'Mapa antigo'),
    'Veja [Imagem: Mapa antigo] e [imagem:Outra].\n\n[Imagem: Mapa antigo]');
});

test('inserir: em linha vazia vira parágrafo próprio; no meio da frase, fica na frase', () => {
  const texto = 'Primeiro.\n\nSegundo.';
  const entre = inserirMarcaImagem('Primeiro.\n\n\nSegundo.', 'Primeiro.\n\n'.length, 'Mapa');
  assert.equal(entre.texto, 'Primeiro.\n\n[Imagem: Mapa]\n\nSegundo.');
  assert.equal(entre.texto.slice(0, entre.cursor), 'Primeiro.\n\n[Imagem: Mapa]');

  const fim = inserirMarcaImagem(texto, texto.length, 'Mapa');
  assert.equal(fim.texto, 'Primeiro.\n\nSegundo. [Imagem: Mapa]');

  const vazio = inserirMarcaImagem('', 0, 'Mapa');
  assert.equal(vazio.texto, '[Imagem: Mapa]');

  const meio = inserirMarcaImagem(texto, 'Primeiro'.length, 'Mapa');
  assert.equal(meio.texto, 'Primeiro [Imagem: Mapa].\n\nSegundo.');
});

test('uso das imagens por trecho, sem as não encontradas', () => {
  const uso = usoDasImagens([
    { numero: 1, imagens: [{ legenda: 'A', id: 'a' }, { legenda: 'X' }] },
    { numero: 2, imagens: [{ legenda: 'A', id: 'a' }, { legenda: 'B', id: 'b' }] },
    { numero: 3 },
  ]);
  assert.deepEqual(uso.get('a'), [1, 2]);
  assert.deepEqual(uso.get('b'), [2]);
  assert.equal(uso.size, 2);
});

test('legenda pelo nome do arquivo; imagem colada fica sem legenda (o servidor numera)', () => {
  assert.equal(legendaDoArquivo('mapa_de-israel.jpg'), 'mapa de israel');
  assert.equal(legendaDoArquivo('image.png'), '');
  assert.equal(legendaDoArquivo('IMG_2034.JPG'), '');
  assert.equal(legendaDoArquivo('Captura 3.png'), '');
  assert.equal(legendaDoArquivo('[capa].png'), 'capa');
});
