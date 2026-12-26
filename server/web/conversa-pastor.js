'use strict';

// Aba "Falar com o pastor": conversa da equipe com o tablet durante o culto.
// O tablet mostra a mensagem em destaque; aqui aparece se ela chegou e se o pastor viu.

const CHAVE_PASTOR_LIDA = 'diako_conversa_pastor_lida';
let conversaPastor = { tabletConectado: false, frases: [], mensagens: [] };
let pedidoConversaPastor = 0;

/** Situação da mensagem da equipe, em palavras. */
function situacaoMensagemPastor(m) {
  if (m.doTablet) return '';
  if (m.vistaEm) return 'Vista pelo pastor';
  return m.entregueEm ? 'No tablet' : 'Enviada';
}

/** Respostas do pastor que esta pessoa ainda não viu neste aparelho. */
function respostasNovasPastor(mensagens, lidaAte) {
  return mensagens.filter((m) => m.doTablet && m.criadoEm > (lidaAte || '')).length;
}

async function carregarConversaPastor() {
  const pedido = ++pedidoConversaPastor;
  const dados = await api('GET', '/api/conversa-pastor');
  if (pedido !== pedidoConversaPastor) return; // chegou depois de um pedido mais novo
  conversaPastor = dados;
  renderConversaPastor();
}

function atualizarAvisoPastor() {
  const lendo = abaAtual === 'conversaPastor' && !document.hidden;
  const ultima = conversaPastor.mensagens.filter((m) => m.doTablet).at(-1);
  if (lendo && ultima) localStorage.setItem(CHAVE_PASTOR_LIDA, ultima.criadoEm);
  const novas = respostasNovasPastor(conversaPastor.mensagens, localStorage.getItem(CHAVE_PASTOR_LIDA));
  const badge = $('badge-pastor');
  if (!badge) return;
  badge.textContent = novas;
  badge.hidden = !novas;
}

function renderConversaPastor() {
  const { tabletConectado, frases, mensagens } = conversaPastor;
  $('cp-situacao').textContent = tabletConectado
    ? 'Tablet conectado'
    : 'Tablet sem conexão. A mensagem chega quando ele voltar.';
  $('cp-situacao').className = 'cp-situacao ' + (tabletConectado ? 'sucesso' : 'erro');

  const lista = $('cp-lista');
  const noFim = lista.scrollHeight - lista.scrollTop - lista.clientHeight < 60;
  const quantas = lista.querySelectorAll('.cp-msg').length;
  // As frases antes de rolar: elas mudam a altura da lista.
  $('cp-frases').replaceChildren(...frases.map((f) =>
    el('button', { type: 'button', class: 'botao secundario pequeno', onclick: () => enviarAoPastor(f) }, f)));
  lista.replaceChildren(...(mensagens.length ? mensagens.map(bolhaPastor)
    : [el('p', { class: 'dica cp-vazia' }, 'Nenhuma mensagem hoje. Toque numa frase pronta ou escreva.')]));
  if (noFim || !quantas) lista.scrollTop = lista.scrollHeight;

  atualizarAvisoPastor();
}

function bolhaPastor(m) {
  const minha = !m.doTablet && m.autorId === eu?.id;
  const autor = m.doTablet ? 'Pastor' : minha ? 'Você' : m.autorNome;
  const hora = new Date(m.criadoEm).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
  const situacao = situacaoMensagemPastor(m);
  return el('div', { class: 'cp-msg' + (m.doTablet ? '' : ' equipe') + (m.urgente ? ' urgente' : '') },
    el('small', {}, m.urgente ? el('strong', {}, 'Urgente · ') : null, `${autor} · ${hora}`),
    el('div', {}, m.texto),
    situacao ? el('small', { class: m.vistaEm ? 'sucesso' : '' }, situacao) : null);
}

let enviandoAoPastor = false;
async function enviarAoPastor(texto) {
  if (enviandoAoPastor || !texto.trim()) return false;
  enviandoAoPastor = true;
  $('cp-resultado').textContent = '';
  try {
    await api('POST', '/api/conversa-pastor', { texto, urgente: $('cp-urgente').checked });
    $('cp-urgente').checked = false;
    $('cp-lista').scrollTop = $('cp-lista').scrollHeight;
    await carregarConversaPastor();
    return true;
  } catch (err) {
    mensagem($('cp-resultado'), 'Não foi enviada: ' + (err instanceof TypeError ? 'sem conexão com o site. Tente de novo.' : err.message), false);
    return false;
  } finally {
    enviandoAoPastor = false;
  }
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = { situacaoMensagemPastor, respostasNovasPastor };
} else {
  carregar.conversaPastor = carregarConversaPastor;

  // Avisa no menu mesmo com outra aba aberta.
  document.addEventListener('dados-painel', (e) => {
    if ((e.detail.tipo === 'conversaPastor' || e.detail.tipo === 'configConversaPastor') && pode('falarComPastor')) {
      carregarConversaPastor().catch(() => {});
    }
  });
  document.addEventListener('visibilitychange', atualizarAvisoPastor);
  // Teclado do celular aberto ou tela virada: a última mensagem continua à vista.
  window.addEventListener('resize', () => { $('cp-lista').scrollTop = $('cp-lista').scrollHeight; });

  $('cp-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const texto = $('cp-texto').value;
    if (await enviarAoPastor(texto) && $('cp-texto').value === texto) $('cp-texto').value = '';
  });

  $('cp-editar').addEventListener('click', () => {
    $('cp-frases-texto').value = conversaPastor.frases.join('\n');
    $('cp-frases-erro').textContent = '';
    $('dlg-frases-pastor').showModal();
  });
  $('cp-frases-cancelar').addEventListener('click', () => $('dlg-frases-pastor').close());
  $('cp-frases-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    try {
      await api('PUT', '/api/conversa-pastor/frases', { frases: $('cp-frases-texto').value.split('\n') });
      $('dlg-frases-pastor').close();
      await carregarConversaPastor();
    } catch (err) {
      mensagem($('cp-frases-erro'), err.message, false);
    }
  });
}
