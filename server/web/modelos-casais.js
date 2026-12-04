'use strict';

// Modelos de mensagem de Casais e Família: troca {nomes}, {tempo}, {anos}, {data} e {igreja}
// pelos dados do casal. Mesma regra de server/lib/modelos_casais.dart. Usado no painel
// (Preparar mensagem) e na Administração (prévia do modelo).

const CAMPO_MODELO_CASAIS = /\{([^{}\s]{1,30})\}/g;

function valoresModeloCasais(casal, igreja) {
  return {
    nomes: `${casal.nome} e ${casal.conjugeNome || 'seu cônjuge'}`,
    tempo: `${casal.anos} ${casal.anos === 1 ? 'ano' : 'anos'} de casamento`,
    anos: String(casal.anos),
    data: String(casal.dataAniversario || '').slice(0, 10).split('-').reverse().join('/'),
    igreja: igreja || '',
  };
}

/** Texto pronto para o casal. Campos desconhecidos ficam como estão. */
function preencherModeloCasais(modelo, casal, igreja) {
  const valores = valoresModeloCasais(casal, igreja);
  return String(modelo || '').replace(CAMPO_MODELO_CASAIS, (todo, nome) =>
    Object.prototype.hasOwnProperty.call(valores, nome) ? valores[nome] : todo);
}

/** Pedaços do texto preenchido: { texto } normal ou { desconhecido } para destacar na prévia. */
function partesModeloCasais(modelo, casal, igreja) {
  const valores = valoresModeloCasais(casal, igreja);
  const partes = [];
  let ultimo = 0;
  for (const m of String(modelo || '').matchAll(CAMPO_MODELO_CASAIS)) {
    if (m.index > ultimo) partes.push({ texto: modelo.slice(ultimo, m.index) });
    if (Object.prototype.hasOwnProperty.call(valores, m[1])) partes.push({ texto: valores[m[1]] });
    else partes.push({ desconhecido: m[0] });
    ultimo = m.index + m[0].length;
  }
  if (ultimo < String(modelo || '').length) partes.push({ texto: modelo.slice(ultimo) });
  return partes;
}

if (typeof module !== 'undefined') module.exports = { preencherModeloCasais, partesModeloCasais };
