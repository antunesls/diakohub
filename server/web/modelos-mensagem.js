'use strict';

// Administração › Modelos de mensagem. Hoje: os dois textos de aniversário de casamento
// (Casais e Família). Depende de admin.js (cfg, salvar, confirmar) e modelos-casais.js.

const modelosMensagem = {
  whatsapp: { chave: 'modeloCasaisWhatsapp', padrao: 'whatsappPadrao', titulo: 'Aniversário de casamento · WhatsApp' },
  email: { chave: 'modeloCasaisEmail', padrao: 'emailPadrao', titulo: 'Aniversário de casamento · E-mail' },
};
let modeloAtual = 'whatsapp';
let modeloAlterado = false;
let modelosIniciados = false;

// Casal de exemplo da prévia: 12 de dezembro deste ano, 25 anos.
const casalExemploModelo = () => ({
  nome: 'João Silva', conjugeNome: 'Maria Silva', anos: 25, dataAniversario: `${new Date().getFullYear()}-12-12`,
});

const textoModeloSalvo = (tipo) => cfg[modelosMensagem[tipo].chave] || cfg.modelosCasais?.[modelosMensagem[tipo].padrao] || '';

function dataHoraModelo(iso) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleDateString('pt-BR') + ' às ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
}

/** Chamado pelo preencher() do admin.js a cada carga ou gravação das configurações. */
function preencherModelosMensagem() {
  if (!cfg.modelosCasais) return;
  if (!modelosIniciados) iniciarModelosMensagem();
  for (const [tipo, m] of Object.entries(modelosMensagem)) {
    const edicao = cfg[m.chave + 'Edicao'];
    $('modelo-situacao-' + tipo).textContent = cfg[m.chave]
      ? 'Editado' + (edicao?.em ? ' em ' + new Date(edicao.em).toLocaleDateString('pt-BR') : '')
      : 'Texto original';
  }
  if (!modeloAlterado) $('modelo-texto').value = textoModeloSalvo(modeloAtual);
  mostrarModeloAtual();
}

function iniciarModelosMensagem() {
  modelosIniciados = true;
  const texto = $('modelo-texto');
  $('modelo-campos').replaceChildren(...Object.entries(cfg.modelosCasais.campos).flatMap(([campo, descricao]) => [
    el('button', { type: 'button', title: 'Inserir {' + campo + '}', onclick: () => inserirCampoModelo('{' + campo + '}') }, '{' + campo + '}'),
    el('span', {}, descricao),
  ]));
  texto.addEventListener('input', () => { modeloAlterado = texto.value !== textoModeloSalvo(modeloAtual); mostrarModeloAtual(); });
  for (const b of document.querySelectorAll('.modelos-lista [data-modelo]')) {
    b.addEventListener('click', () => trocarModelo(b.dataset.modelo));
  }
  $('modelo-salvar').addEventListener('click', salvarModeloAtual);
  $('modelo-original').addEventListener('click', restaurarModeloOriginal);
  window.addEventListener('beforeunload', (e) => { if (modeloAlterado) { e.preventDefault(); e.returnValue = ''; } });
}

function trocarModelo(tipo) {
  if (tipo === modeloAtual) return;
  if (modeloAlterado && !window.confirm('Descartar as mudanças que ainda não foram salvas neste modelo?')) return;
  modeloAtual = tipo;
  modeloAlterado = false;
  $('modelo-texto').value = textoModeloSalvo(tipo);
  mensagem($('res-modelo'), '');
  mostrarModeloAtual();
}

function inserirCampoModelo(campo) {
  const t = $('modelo-texto');
  const inicio = t.selectionStart ?? t.value.length, fim = t.selectionEnd ?? t.value.length;
  t.value = t.value.slice(0, inicio) + campo + t.value.slice(fim);
  t.focus();
  t.selectionStart = t.selectionEnd = inicio + campo.length;
  t.dispatchEvent(new Event('input'));
}

function mostrarModeloAtual() {
  const m = modelosMensagem[modeloAtual];
  for (const b of document.querySelectorAll('.modelos-lista [data-modelo]')) {
    b.setAttribute('aria-pressed', String(b.dataset.modelo === modeloAtual));
  }
  $('modelo-titulo').textContent = m.titulo;
  const edicao = cfg[m.chave + 'Edicao'];
  $('modelo-edicao').textContent = (cfg[m.chave]
    ? 'Editado' + (edicao ? ` por ${edicao.por} em ${dataHoraModelo(edicao.em)}` : '') + '.'
    : 'Texto original do DiakoHub.') + (modeloAlterado ? ' Há mudanças não salvas.' : '');
  $('modelo-original').disabled = !cfg[m.chave] && !modeloAlterado;

  const texto = $('modelo-texto').value;
  const desconhecidos = [...new Set(partesModeloCasais(texto, casalExemploModelo(), cfg.nomeIgreja)
    .filter((p) => p.desconhecido).map((p) => p.desconhecido))];
  const aviso = $('modelo-aviso');
  aviso.hidden = !desconhecidos.length && texto.trim() !== '';
  aviso.textContent = !texto.trim() ? 'Escreva o texto do modelo.'
    : `Campo desconhecido: ${desconhecidos.join(', ')}. Use um dos campos da lista ao lado.`;
  $('modelo-salvar').disabled = !aviso.hidden || !modeloAlterado;
  desenharPreviaModelo(texto);
}

/** Prévia: no WhatsApp, *negrito* vira negrito; campo desconhecido fica destacado em vermelho. */
function desenharPreviaModelo(texto) {
  const previa = $('modelo-previa');
  const whatsapp = modeloAtual === 'whatsapp';
  previa.className = 'modelo-previa ' + (whatsapp ? 'whatsapp' : 'email');
  // Marca os campos desconhecidos antes do negrito, que pode abraçar um campo (*{nomes}*).
  const marcado = partesModeloCasais(texto, casalExemploModelo(), cfg.nomeIgreja)
    .map((p) => p.desconhecido ? '\u0001' + p.desconhecido + '\u0002' : p.texto.replace(/[\u0001\u0002]/g, '')).join('');
  const comDestaque = (trecho) => trecho.split(/\u0001([^\u0002]*)\u0002/).map((pedaco, i) =>
    i % 2 ? el('span', { class: 'desconhecido' }, pedaco) : pedaco);
  const nos = whatsapp
    ? marcado.split(/\*([^*\n]+)\*/).flatMap((pedaco, i) => i % 2 ? [el('b', {}, ...comDestaque(pedaco))] : comDestaque(pedaco))
    : comDestaque(marcado);
  previa.replaceChildren(whatsapp ? el('div', { class: 'balao' }, ...nos) : el('div', {}, ...nos));
}

async function salvarModeloAtual() {
  const chave = modelosMensagem[modeloAtual].chave;
  const texto = $('modelo-texto').value;
  modeloAlterado = false;
  await salvar({ [chave]: texto }, $('res-modelo'));
  // Erro na gravação: o texto digitado continua na caixa para corrigir.
  if (textoModeloSalvo(modeloAtual) !== texto) { $('modelo-texto').value = texto; modeloAlterado = true; mostrarModeloAtual(); }
}

async function restaurarModeloOriginal() {
  const ok = await confirmar('Restaurar o texto original?',
    'O texto atual deste modelo será trocado pelo original do DiakoHub. As mensagens já enviadas não mudam.', 'Restaurar');
  if (!ok) return;
  modeloAlterado = false;
  await salvar({ [modelosMensagem[modeloAtual].chave]: '' }, $('res-modelo'));
}
