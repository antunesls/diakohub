'use strict';
// Imagens da Palavra no painel: as regras das marcas [Imagem: legenda] no texto, testáveis no Node.
// (A leitura das marcas para os trechos é do servidor, a mesma do tablet.)

const MARCA_IMAGEM = /\[\s*imagem\s*:\s*([^\]\n]*?)\s*\]/gi;

/** Para comparar legendas: sem acento, minúsculas, espaços simples (como o servidor). */
function chaveLegenda(legenda) {
  return legenda.trim().toLowerCase().replace(/\s+/g, ' ').normalize('NFD').replace(/[\u0300-\u036f]/g, '');
}

/** A marca que vai no texto. */
function marcaImagem(legenda) {
  return `[Imagem: ${legenda.trim()}]`;
}

/** Troca as marcas da legenda [antiga] pela [nova] (sem diferenciar maiúsculas e acentos). */
function trocarLegendaNoTexto(texto, antiga, nova) {
  const chave = chaveLegenda(antiga);
  return texto.replace(MARCA_IMAGEM, (marca, legenda) => (chaveLegenda(legenda) === chave ? marcaImagem(nova) : marca));
}

/** Em que trechos cada imagem aparece: id -> [números dos trechos]. */
function usoDasImagens(trechos) {
  const uso = new Map();
  for (const t of trechos) {
    for (const i of t.imagens || []) {
      if (!i.id) continue;
      if (!uso.has(i.id)) uso.set(i.id, []);
      if (!uso.get(i.id).includes(t.numero)) uso.get(i.id).push(t.numero);
    }
  }
  return uso;
}

/** Legenda a partir do nome do arquivo ("mapa_de-israel.jpg" -> "mapa de israel"); vazio para
 * nomes genéricos de imagem colada ("image.png"), e o servidor dá "Imagem N". */
function legendaDoArquivo(nome) {
  const base = (nome || '').replace(/\.[^.]+$/, '').replace(/[_-]+/g, ' ').replace(/[[\]]/g, '').replace(/\s+/g, ' ').trim();
  if (!base || /^(image|imagem|img|screenshot|captura|foto)?\s*\d*$/i.test(base)) return '';
  return base.slice(0, 80);
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = { chaveLegenda, marcaImagem, trocarLegendaNoTexto, usoDasImagens, legendaDoArquivo };
}
