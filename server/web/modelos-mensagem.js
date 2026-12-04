'use strict';

// Editor dos textos padrão de Casais e Família (aniversário de casamento, WhatsApp e e-mail).
// Usado na Administração › Modelos de mensagem e na própria área de Casais, por quem tem
// "Gerenciar Casais e Família". Fala com /api/casais/modelos. Depende de comum.js
// (api, el, mensagem) e modelos-casais.js (partesModeloCasais).

const TIPOS_MODELO_CASAIS = {
  whatsapp: 'Aniversário de casamento · WhatsApp',
  email: 'Aniversário de casamento · E-mail',
};

// Casal de exemplo da prévia: 12 de dezembro deste ano, 25 anos.
const casalExemploModelo = () => ({
  nome: 'João Silva', conjugeNome: 'Maria Silva', anos: 25, dataAniversario: `${new Date().getFullYear()}-12-12`,
});

function dataHoraModelo(iso) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleDateString('pt-BR') + ' às ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
}

/**
 * Monta o editor dentro de [raiz]. [aoSalvar] recebe a resposta do servidor depois de cada
 * gravação (o painel de Casais atualiza os textos do "Preparar mensagem").
 * Devolve { alterado() }: quem monta pergunta antes de sair da página (beforeunload).
 */
function montarEditorModelosCasais(raiz, { grupo = true, aoSalvar } = {}) {
  let dados = null;
  let atual = 'whatsapp';
  let alterado = false;

  const texto = el('textarea', { id: 'modelo-texto-' + Math.random().toString(36).slice(2), maxlength: 10000, rows: 16 });
  const aviso = el('p', { class: 'erro', role: 'alert', hidden: true });
  const status = el('span', { role: 'status' });
  const salvarBtn = el('button', { class: 'botao', type: 'button', onclick: () => salvarTexto(texto.value) }, 'Salvar');
  const originalBtn = el('button', { class: 'botao secundario', type: 'button', onclick: restaurar }, 'Restaurar o original');
  const titulo = el('h3', {});
  const edicao = el('p', { class: 'dica' });
  const campos = el('div', { class: 'modelos-campos-lista' });
  const previa = el('div', { class: 'modelo-previa whatsapp', 'aria-live': 'polite' });
  const botoes = {}, situacoes = {};
  for (const [tipo, nome] of Object.entries(TIPOS_MODELO_CASAIS)) {
    situacoes[tipo] = el('span', { class: 'dica' });
    botoes[tipo] = el('button', { type: 'button', 'aria-pressed': 'false', onclick: () => trocar(tipo) }, nome, situacoes[tipo]);
  }

  raiz.replaceChildren(el('div', { class: 'modelos-grade' },
    el('nav', { class: 'modelos-lista', 'aria-label': 'Modelos de mensagem' },
      grupo ? el('p', { class: 'modelos-grupo' }, 'Casais e Família') : null, ...Object.values(botoes)),
    el('div', { class: 'modelos-editor' }, titulo, edicao,
      el('div', { class: 'modelos-colunas' },
        el('div', {},
          el('div', { class: 'campo' }, el('label', { for: texto.id }, 'Texto'), texto),
          aviso,
          el('div', { class: 'acoes' }, salvarBtn, originalBtn, status)),
        el('div', {},
          el('div', { class: 'modelos-campos' }, el('p', {}, el('strong', {}, 'Campos disponíveis')), campos,
            el('p', { class: 'dica' }, 'Clique num campo para inserir onde está o cursor.')),
          el('p', { class: 'modelos-previa-titulo' }, el('strong', {}, 'Prévia'), ' ', el('span', { class: 'dica' }, '(casal de exemplo)')),
          previa)))));

  texto.addEventListener('input', () => { alterado = texto.value !== dados.modelos[atual].texto; mostrar(); });

  function aplicar(novos) {
    dados = novos;
    campos.replaceChildren(...Object.entries(dados.campos).flatMap(([campo, descricao]) => [
      el('button', { type: 'button', title: 'Inserir {' + campo + '}', onclick: () => inserir('{' + campo + '}') }, '{' + campo + '}'),
      el('span', {}, descricao),
    ]));
    for (const tipo of Object.keys(TIPOS_MODELO_CASAIS)) {
      const m = dados.modelos[tipo];
      situacoes[tipo].textContent = m.personalizado
        ? 'Editado' + (m.edicao?.em ? ' em ' + new Date(m.edicao.em).toLocaleDateString('pt-BR') : '')
        : 'Texto original';
    }
    if (!alterado) texto.value = dados.modelos[atual].texto;
    mostrar();
  }

  function trocar(tipo) {
    if (tipo === atual) return;
    if (alterado && !confirm('Descartar as mudanças que ainda não foram salvas neste texto?')) return;
    atual = tipo;
    alterado = false;
    texto.value = dados.modelos[tipo].texto;
    mensagem(status, '');
    mostrar();
  }

  function inserir(campo) {
    const inicio = texto.selectionStart ?? texto.value.length, fim = texto.selectionEnd ?? texto.value.length;
    texto.value = texto.value.slice(0, inicio) + campo + texto.value.slice(fim);
    texto.focus();
    texto.selectionStart = texto.selectionEnd = inicio + campo.length;
    texto.dispatchEvent(new Event('input'));
  }

  function mostrar() {
    const m = dados.modelos[atual];
    for (const [tipo, b] of Object.entries(botoes)) b.setAttribute('aria-pressed', String(tipo === atual));
    titulo.textContent = TIPOS_MODELO_CASAIS[atual];
    edicao.textContent = (m.personalizado
      ? 'Editado' + (m.edicao ? ` por ${m.edicao.por} em ${dataHoraModelo(m.edicao.em)}` : '') + '.'
      : 'Texto original do DiakoHub.') + (alterado ? ' Há mudanças não salvas.' : '');
    originalBtn.disabled = !m.personalizado && !alterado;
    const partes = partesModeloCasais(texto.value, casalExemploModelo(), dados.igreja);
    const desconhecidos = [...new Set(partes.filter((p) => p.desconhecido).map((p) => p.desconhecido))];
    aviso.hidden = !desconhecidos.length && texto.value.trim() !== '';
    aviso.textContent = !texto.value.trim() ? 'Escreva o texto.'
      : `Campo desconhecido: ${desconhecidos.join(', ')}. Use um dos campos da lista.`;
    salvarBtn.disabled = !aviso.hidden || !alterado;
    desenharPrevia(partes);
  }

  // No WhatsApp, *negrito* vira negrito; campo desconhecido fica destacado em vermelho.
  function desenharPrevia(partes) {
    const whatsapp = atual === 'whatsapp';
    previa.className = 'modelo-previa ' + (whatsapp ? 'whatsapp' : 'email');
    // Marca os desconhecidos antes do negrito, que pode abraçar um campo (*{nomes}*).
    const marcado = partes.map((p) => p.desconhecido ? '\u0001' + p.desconhecido + '\u0002' : p.texto.replace(/[\u0001\u0002]/g, '')).join('');
    const comDestaque = (trecho) => trecho.split(/\u0001([^\u0002]*)\u0002/).map((pedaco, i) =>
      i % 2 ? el('span', { class: 'desconhecido' }, pedaco) : pedaco);
    const nos = whatsapp
      ? marcado.split(/\*([^*\n]+)\*/).flatMap((pedaco, i) => i % 2 ? [el('b', {}, ...comDestaque(pedaco))] : comDestaque(pedaco))
      : comDestaque(marcado);
    previa.replaceChildren(el('div', { class: whatsapp ? 'balao' : '' }, ...nos));
  }

  async function salvarTexto(valor) {
    try {
      const novos = await api('PUT', '/api/casais/modelos', { [atual]: valor });
      alterado = false;
      aplicar(novos);
      mensagem(status, valor ? 'Salvo.' : 'Texto original restaurado.');
      aoSalvar?.(novos);
    } catch (err) {
      mensagem(status, err.message, false);
    }
  }

  async function restaurar() {
    if (!confirm('Trocar este texto pelo original do DiakoHub? As mensagens já enviadas não mudam.')) return;
    alterado = false;
    await salvarTexto('');
  }

  api('GET', '/api/casais/modelos').then(aplicar).catch((err) => raiz.replaceChildren(el('p', { class: 'erro' }, err.message)));
  return { alterado: () => alterado };
}
