'use strict';
// Texto de aviso para o grupo do WhatsApp (painel › Escalas e Minha Escala).
// O envio é sempre feito pela pessoa: o site só monta o texto, abre o WhatsApp ou copia.
// Nunca leva link do YouTube: o único link é o da Minha Escala, onde cada um ouve no modo ensaio.

/** Linha entre a equipe e o repertório (e entre os cultos no texto do mês, montado no servidor). */
const SEPARADOR_AVISO = '────────────';

/** A função que abre o cartão de cada escala (como funcaoPrincipal no diako_core). */
const FUNCOES_PRINCIPAIS = ['Pregação', 'Ministro', 'Professor(a)', 'Porta'];

/** "Ana", "Ana e Bruno", "Ana, Bruno e Carla". */
const listaNomesAviso = (n) => (n.length <= 1 ? n.join('') : `${n.slice(0, -1).join(', ')} e ${n[n.length - 1]}`);

/**
 * Aviso de UM culto: o cartão da equipe (citação do WhatsApp, a função principal primeiro) e,
 * separado por uma linha, o repertório. Sem equipe (aviso do ministro), só a data e as músicas.
 * [culto]: { titulo: 'Dom 06/12 · 19h', nome, ceia, tema }.
 * [equipe]: [[função, [nomes curtos]]] na ordem das funções; vazias ficam de fora (a principal vira "a definir").
 * [musicas]: [{ titulo, tom, primeiraNota }] ou null quando a escala não tem músicas.
 * [observacao]: recado da escala para este culto ('' omite), no fim do cartão com 📝.
 * [link]: endereço da Minha Escala ('' omite).
 */
function textoAvisoCulto({ culto, equipe = [], musicas = null, link = '', observacao = '' }) {
  const extras = [culto.ceia && 'Santa Ceia', culto.nome && culto.nome !== 'Culto' && culto.nome].filter(Boolean);
  const linhas = [`📅 *${culto.titulo}*${extras.length ? ` — ${extras.join(' · ')}` : ''}`];

  const principal = equipe.find(([f]) => FUNCOES_PRINCIPAIS.includes(f));
  if (principal) linhas.push(`> *${principal[0]}:* ${principal[1] && principal[1].length ? listaNomesAviso(principal[1]) : '_a definir_'}`);
  for (const [funcao, nomes] of equipe) {
    if (funcao !== (principal && principal[0]) && nomes && nomes.length) linhas.push(`> ${funcao}: ${listaNomesAviso(nomes)}`);
  }
  if (culto.tema) linhas.push(`> Tema: ${culto.tema}`);
  String(observacao || '').split('\n').map((l) => l.trim()).filter(Boolean)
    .forEach((l, i) => linhas.push(`> ${i ? '' : '📝 '}${l}`));

  if (musicas) {
    linhas.push('', SEPARADOR_AVISO, '', '🎵 *Repertório*');
    if (!musicas.length) linhas.push('_O ministro ainda vai escolher._');
    musicas.forEach((m, i) => {
      const detalhe = [m.tom && `\`${m.tom}\``, m.primeiraNota && `1ª nota \`${m.primeiraNota}\``].filter(Boolean).join(' · ');
      linhas.push(`${i + 1}. ${m.titulo}${detalhe ? ` — ${detalhe}` : ''}`);
    });
  }

  if (link) linhas.push('', musicas && musicas.length ? `Ouça e ensaie: ${link}` : `Veja sua escala: ${link}`);
  return linhas.join('\n');
}

/** Texto do mês (montado pelo servidor) com uma linha e o link da Minha Escala no fim; [comMusicas] só no louvor. */
function textoAvisoMes(texto, link, comMusicas = false) {
  if (!link) return texto;
  return `${texto}\n\n${SEPARADOR_AVISO}\n${comMusicas ? 'Ouça e ensaie na Minha Escala' : 'Veja sua escala na Minha Escala'}: ${link}`;
}

/**
 * Link que abre o WhatsApp com o texto pronto (a pessoa escolhe o grupo). Direto no
 * api.whatsapp.com/send/: o redirecionamento do wa.me troca os emojis por "?".
 */
function linkWhatsappTexto(texto) {
  return 'https://api.whatsapp.com/send/?text=' + encodeURIComponent(texto);
}

if (typeof module !== 'undefined' && module.exports) module.exports = { textoAvisoCulto, textoAvisoMes, linkWhatsappTexto, SEPARADOR_AVISO };
