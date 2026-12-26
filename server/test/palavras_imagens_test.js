const { test } = require('node:test');
const assert = require('node:assert/strict');

const {
  chaveLegenda, marcaImagem, trocarLegendaNoTexto, usoDasImagens, legendaDoArquivo,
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
