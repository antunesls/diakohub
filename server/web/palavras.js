'use strict';
// Página Palavras: o pregador prepara o sermão; no culto, o tablet passa o texto trecho por
// trecho na TV do palco e projeta os versículos. Usa api, el, botao e $ de comum.js.

/** Palavra em edição (o documento completo do servidor; sem id quando é nova). */
let palavraAtual = null;
/** Decisões sobre os versículos achados: texto original -> {status, ajuste}. */
let decisoesPalavra = {};
/** Última análise do texto (trechos com as referências). */
let trechosPalavra = [];
let palavraAlterada = false;
/** Estados anteriores e seguintes do texto e das decisões (Desfazer e Refazer). */
let desfazerPalavra = [];
let refazerPalavra = [];
let ultimaMudancaPalavra = { chave: '', em: 0 };
/** Minutos previstos por tópico (escritos no tópico, como "(10 min)"). */
let minutosTopicosPalavra = {};
let analiseAgendada = null;
/** Numera os pedidos de análise: resposta de um texto que já mudou é descartada. */
let pedidoAnalise = 0;
/** Imagens da Palavra em edição. Vão ao servidor na hora (não esperam o Salvar). */
let imagensPalavra = [];
/** Miniaturas já baixadas (a rota pede login): "<palavra>/<arquivo>" -> endereço local. */
const urlsMiniaturas = new Map();

const SITUACOES_PALAVRA = { rascunho: 'Rascunho', pronta: 'Pronta para o culto', pregada: 'Pregada' };

/** "2026-11-02" -> "dom., 02/11/2026" */
function dataDaPalavra(iso) {
  const [a, m, d] = iso.split('-').map(Number);
  return new Date(a, m - 1, d).toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit', year: 'numeric' });
}

/** Séries já usadas (para o filtro da lista e a sugestão no editor). */
let seriesPalavras = [];

async function carregarPalavras() {
  $('palavras-lista-tela').hidden = false;
  $('palavra-editor').hidden = true;
  await buscarPalavras();
}
carregar.palavras = carregarPalavras;

/** Lista com a busca e a série escolhidas (a busca acha título, série, texto e versículo, como "Jo 3"). */
async function buscarPalavras() {
  const busca = $('palavras-busca').value.trim();
  const serie = $('palavras-serie').value;
  const q = new URLSearchParams({ ...(busca ? { busca } : {}), ...(serie ? { serie } : {}) }).toString();
  try {
    const lista = await api('GET', '/api/palavras' + (q ? '?' + q : ''));
    if (!busca && !serie) atualizarSeries(lista);
    desenharListaPalavras(lista);
    $('palavras-contagem').textContent = busca || serie ? `${lista.length} Palavra(s) encontrada(s).` : '';
  } catch (err) {
    mensagem($('palavras-resultado'), err.message, false);
  }
}

function atualizarSeries(lista) {
  seriesPalavras = [...new Set(lista.map((p) => p.serie).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'pt-BR'));
  const atual = $('palavras-serie').value;
  $('palavras-serie').replaceChildren(el('option', { value: '' }, 'Todas as séries'), ...seriesPalavras.map((s) => el('option', { value: s }, s)));
  $('palavras-serie').value = seriesPalavras.includes(atual) ? atual : '';
  $('palavra-series-lista').replaceChildren(...seriesPalavras.map((s) => el('option', { value: s })));
}

let buscaAgendada = null;
$('palavras-busca').addEventListener('input', () => {
  clearTimeout(buscaAgendada);
  buscaAgendada = setTimeout(buscarPalavras, 300);
});
$('palavras-serie').addEventListener('change', buscarPalavras);
$('palavras-limpar').addEventListener('click', () => {
  $('palavras-busca').value = '';
  $('palavras-serie').value = '';
  buscarPalavras();
});

// Resumo do sermão para o WhatsApp, com o que está no editor (sem precisar salvar).
$('palavra-resumo').addEventListener('click', async () => {
  const erro = $('palavra-importar-erro');
  erro.hidden = true;
  try {
    const r = await api('POST', '/api/palavras/resumo', {
      titulo: $('palavra-campo-titulo').value.trim(),
      data: $('palavra-campo-data').value,
      serie: $('palavra-campo-serie').value.trim(),
      texto: textoPalavra(),
      decisoes: decisoesPalavra,
      ...(palavraAtual && palavraAtual.autorNome ? { autorNome: palavraAtual.autorNome } : {}),
    });
    $('palavra-resumo-texto').value = r.texto;
    $('palavra-resumo-resultado').textContent = '';
    $('dlg-resumo-palavra').showModal();
    $('palavra-resumo-copiar').focus();
  } catch (err) {
    erro.textContent = err.message;
    erro.hidden = false;
  }
});
$('palavra-resumo-copiar').addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText($('palavra-resumo-texto').value);
    mensagem($('palavra-resumo-resultado'), 'Copiado! Cole no grupo do WhatsApp.');
  } catch {
    // Sem permissão de área de transferência (ex: http): seleciona para Ctrl+C.
    $('palavra-resumo-texto').select();
    mensagem($('palavra-resumo-resultado'), 'Texto selecionado: use Ctrl+C para copiar.');
  }
});
$('palavra-resumo-fechar').addEventListener('click', () => $('dlg-resumo-palavra').close());

function desenharListaPalavras(lista) {
  $('palavras-lista').replaceChildren(...(lista.length ? lista.map((p) =>
    el('div', { class: 'cartao palavra-item' },
      el('div', { class: 'palavra-item-texto' },
        el('strong', {}, p.titulo || '(sem título)'),
        el('div', { class: 'dica' }, [
          p.data ? dataDaPalavra(p.data) : 'sem data',
          p.serie,
          pode('palavrasTodas') ? p.autorNome : null,
          `${p.trechos} trecho(s)`,
          `${p.versiculos} versículo(s)`,
          p.ultimoEnsaio ? `ensaiada em ${duracaoLegivel(p.ultimoEnsaio.totalSegundos)}` : null,
        ].filter(Boolean).join(' · '))),
      el('span', { class: 'palavra-situacao ' + p.situacao }, SITUACOES_PALAVRA[p.situacao]),
      botao('Abrir', () => abrirPalavra(p.id))))
    : [el('p', { class: 'dica' }, 'Nenhuma Palavra ainda. Toque em "+ Nova Palavra" para começar.')]));
}

async function abrirPalavra(id) {
  $('palavra-erro').hidden = true;
  try {
    palavraAtual = id ? await api('GET', '/api/palavras/' + id)
      : { titulo: '', data: '', serie: '', minutos: 40, texto: '', decisoes: {}, versoes: [], trechos: [], pronta: false };
  } catch (err) {
    mensagem($('palavras-resultado'), err.message, false);
    return;
  }
  decisoesPalavra = { ...palavraAtual.decisoes };
  imagensPalavra = palavraAtual.imagens || [];
  $('palavra-imagens-erro').hidden = true;
  avisarImagensSemHolyrics();
  $('palavra-campo-titulo').value = palavraAtual.titulo;
  $('palavra-campo-data').value = palavraAtual.data;
  $('palavra-campo-serie').value = palavraAtual.serie;
  $('palavra-campo-minutos').value = palavraAtual.minutos;
  abrirTextoPalavra(palavraAtual.texto);
  $('palavra-excluir').hidden = !id;
  $('palavra-ensaio-info').textContent = textoUltimoEnsaio(palavraAtual.ultimoEnsaio);
  marcarPalavraAlterada(false);
  desenharAnalisePalavra(palavraAtual.trechos, palavraAtual.minutosTopicos);
  desenharVersoesPalavra();
  $('palavras-lista-tela').hidden = true;
  $('palavra-editor').hidden = false;
  $('palavra-campo-titulo').focus();
  window.scrollTo(0, 0);
}

function marcarPalavraAlterada(alterada = true) {
  palavraAlterada = alterada;
  const situacao = palavraAtual && palavraAtual.id ? SITUACOES_PALAVRA[palavraAtual.situacao] : 'Nova';
  $('palavra-salvo').textContent = alterada ? 'Alterações não salvas' : situacao;
  $('palavra-pronta').textContent = palavraAtual && palavraAtual.pronta ? 'Voltar para rascunho' : 'Marcar como pronta';
}

function cancelarAnalisePalavra() {
  clearTimeout(analiseAgendada);
  pedidoAnalise++;
}

/** Pede ao servidor os trechos e versículos do texto atual (o mesmo cálculo que o tablet usa). */
function agendarAnalisePalavra(espera = 600) {
  clearTimeout(analiseAgendada);
  const pedido = ++pedidoAnalise;
  analiseAgendada = setTimeout(async () => {
    try {
      const r = await api('POST', '/api/palavras/analisar',
        { texto: textoPalavra(), decisoes: decisoesPalavra, imagens: imagensPalavra });
      if (pedido === pedidoAnalise) desenharAnalisePalavra(r.trechos, r.minutosTopicos);
    } catch (err) {
      mensagem($('palavra-contagem'), err.message, false);
    }
  }, espera);
}

function desenharAnalisePalavra(trechos, minutosTopicos = {}) {
  trechosPalavra = trechos;
  minutosTopicosPalavra = minutosTopicos || {};
  const refs = referenciasPalavra();
  const destaques = trechos.reduce((s, t) => s + (t.destaques || []).length, 0);
  const imagens = trechos.reduce((s, t) => s + (t.imagens || []).length, 0);
  $('palavra-contagem').className = 'dica';
  $('palavra-contagem').textContent = [
    `${trechos.length} trecho(s)`,
    `${refs.filter((r) => r.status !== 'ignorada' && r.ref).length} versículo(s)`,
    destaques ? `${destaques} frase(s)` : null,
    imagens ? `${imagens} imagem(ns)` : null,
  ].filter(Boolean).join(' · ');
  editorPalavra.situacoes = new Map(refs.map((r) => [r.chave, r.status]));
  editorPalavra.desenhar();
  desenharPendenciasPalavra();
  desenharTemposPalavra();
  desenharImagensPalavra();
}

/** Uma por referência (a mesma escrita em vários trechos aparece uma vez só). */
function referenciasPalavra() {
  const vistas = new Map();
  for (const r of trechosPalavra.flatMap((t) => t.referencias)) {
    const chave = folhaPalavra.chaveRef(r.original);
    if (!vistas.has(chave)) vistas.set(chave, { ...r, chave });
  }
  return [...vistas.values()];
}

const faltaConferir = (r) => r.status === 'pendente' || r.status === 'incompleta';

/** O quadro ao lado do texto: só o que impede de marcar como pronta. Embaixo, o que já foi conferido. */
function desenharPendenciasPalavra() {
  const caixa = $('palavra-falta');
  // Uma análise que chega enquanto a pessoa corrige uma referência não apaga o que ela digitou.
  const digitando = caixa.contains(document.activeElement) && document.activeElement.matches('input') ? document.activeElement : null;
  const refs = referenciasPalavra();
  const conferir = refs.filter(faltaConferir);
  const outras = pendenciasPalavra().filter((p) => !/versículos|referências/.test(p));
  const n = conferir.length + outras.length;
  const pronta = palavraAtual && palavraAtual.pronta && !palavraAlterada;
  caixa.classList.toggle('tem', n > 0);
  caixa.replaceChildren(
    el('h2', {}, n === 1 ? 'Falta 1 coisa' : n ? `Faltam ${n} coisas` : pronta ? 'Palavra pronta' : 'Tudo conferido'),
    el('p', { class: 'dica' }, n ? 'Resolva para poder marcar como pronta.' : pronta ? 'Ela vai para o tablet no dia do culto.' : 'Já pode marcar como pronta.'),
    ...outras.map((p) => el('div', { class: 'palavra-conferir' }, p)),
    ...conferir.map(cartaoConferir));
  const novo = digitando && [...caixa.querySelectorAll('input')].find((i) => i.dataset.ref === digitando.dataset.ref);
  if (novo) {
    novo.value = digitando.value;
    novo.focus();
  }
  const feitas = refs.filter((r) => !faltaConferir(r));
  $('palavra-conferidos').replaceChildren(...(feitas.length ? [
    el('h2', {}, 'Versículos conferidos'),
    ...feitas.map((r) => el('div', { class: 'palavra-linha' },
      el('span', {}, r.nome || r.original, r.status === 'ignorada' ? el('span', { class: 'dica' }, ' · não projetar') : null),
      botao('Desfazer', () => decidir(r.chave, null)))),
  ] : []));
}

/** Cartão para conferir uma referência: confirmar, corrigir ou não projetar. */
function cartaoConferir(r) {
  const campo = el('input', { type: 'text', value: r.ref || r.original, autocomplete: 'off', 'data-ref': r.chave });
  const erro = el('p', { class: 'erro', role: 'alert', hidden: true });
  const confirmar = () => {
    const valor = campo.value.trim();
    if (!/\d+\s*[.:]\s*\d+/.test(valor)) {
      erro.textContent = 'Escreva livro, capítulo e versículo, como "Sl 23.1-6".';
      erro.hidden = false;
      campo.focus();
      return;
    }
    // Sem mudança, vale a referência achada no texto.
    decidir(r.chave, 'confirmada', valor === r.ref ? undefined : valor);
  };
  campo.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); confirmar(); } });
  return el('div', { class: 'palavra-conferir' },
    el('strong', {}, r.nome || r.original),
    el('p', { class: 'dica' }, {
      pendente: `Escrito "${r.original}". É este mesmo?`,
      incompleta: 'Falta dizer quais versículos vão ao telão.',
      confirmada: `Confirmado. No texto: "${r.original}".`,
      ignorada: 'Não vai ao telão.',
    }[r.status]),
    el('label', {}, 'Referência', campo), erro,
    el('div', { class: 'palavra-conferir-acoes' },
      botao('Confirmar', confirmar, 'pequeno'),
      r.status === 'ignorada' ? null : botao('Não projetar', () => decidir(r.chave, 'ignorada')),
      faltaConferir(r) ? null : botao('Conferir de novo', () => decidir(r.chave, null))));
}

function desenharTemposPalavra() {
  const topicos = editorPalavra.blocos.filter((b) => b.tipo === 'topico');
  const soma = topicos.reduce((s, b) => s + (b.min || 0), 0);
  const previsto = Number($('palavra-campo-minutos').value) || 40;
  const mudar = (b, d) => {
    editorPalavra.ler();
    mudarPalavra(editorPalavra.blocos.map((x) => (x.id === b.id ? { ...x, min: Math.max(0, (x.min || 0) + d) || null } : x)), 'min' + b.id);
  };
  const tempo = (b, d) => el('button', { type: 'button', class: 'botao secundario pequeno', 'aria-label': `${d < 0 ? 'Menos' : 'Mais'} tempo em ${b.titulo}`, 'data-tempo': b.id + d, onclick: () => mudar(b, d) }, d < 0 ? '−' : '+');
  const foco = document.activeElement?.dataset?.tempo;
  $('palavra-tempos').replaceChildren(...(topicos.length ? topicos.map((b) => el('div', { class: 'palavra-linha' },
    el('span', {}, b.titulo || 'Sem nome'),
    el('div', { class: 'palavra-minutos' }, tempo(b, -1), el('span', {}, b.min ? `${b.min} min` : 'sem tempo'), tempo(b, 1))))
    : [el('p', { class: 'dica' }, 'Crie tópicos para dividir o tempo da pregação.')]),
  ...(soma ? [el('p', { class: soma > previsto ? 'erro' : 'dica' }, `Os tópicos somam ${soma} de ${previsto} min${soma > previsto ? `: passou ${soma - previsto} min` : ''}`)] : []));
  if (foco) $('palavra-tempos').querySelector(`[data-tempo="${foco}"]`)?.focus();
}

// ---------- Texto ----------

const editorPalavra = new folhaPalavra.Editor($('palavra-texto'), {
  gravar: (blocos, chave) => mudarPalavra(blocos, chave),
  imagem: figuraNoTexto,
  colarImagem: (arquivos) => enviarImagensPalavra(arquivos, { inserir: true }),
});
/** O texto como veio do servidor, enquanto ninguém mexe nele. */
let textoOriginalPalavra = null;

/** O texto no formato guardado, com o que acabou de ser digitado. */
function textoPalavra() {
  editorPalavra.ler();
  return textoOriginalPalavra ?? editorPalavra.texto();
}

function abrirTextoPalavra(texto) {
  cancelarAnalisePalavra();
  desfazerPalavra = [];
  refazerPalavra = [];
  ultimaMudancaPalavra = { chave: '', em: 0 };
  editorPalavra.situacoes = new Map();
  editorPalavra.definir(folhaPalavra.lerTexto(texto));
  textoOriginalPalavra = texto;
  botoesDesfazerPalavra();
}

/** Toda mudança do texto ou das decisões passa por aqui (é o que o Desfazer percorre). */
function mudarPalavra(blocos, chave = '', decisoes = decisoesPalavra) {
  const agora = Date.now();
  // Digitação seguida é um passo só.
  if (!chave || chave !== ultimaMudancaPalavra.chave || agora - ultimaMudancaPalavra.em > 1500) {
    desfazerPalavra.push(estadoPalavra());
    if (desfazerPalavra.length > 200) desfazerPalavra.shift();
  }
  ultimaMudancaPalavra = { chave, em: agora };
  refazerPalavra = [];
  aplicarEstadoPalavra({ blocos, decisoes, original: blocos === editorPalavra.blocos ? textoOriginalPalavra : null }, chave === 'texto' ? 600 : 0);
}

const estadoPalavra = () => ({ blocos: editorPalavra.blocos, decisoes: decisoesPalavra, original: textoOriginalPalavra });

function aplicarEstadoPalavra({ blocos, decisoes, original }, espera = 0) {
  editorPalavra.blocos = blocos;
  textoOriginalPalavra = original;
  decisoesPalavra = decisoes;
  editorPalavra.desenhar();
  $('palavra-balao').hidden = true;
  marcarPalavraAlterada();
  botoesDesfazerPalavra();
  desenharTemposPalavra();
  agendarAnalisePalavra(espera);
}

function andarNoHistoricoPalavra(de, para) {
  editorPalavra.ler();
  if (!de.length) return;
  para.push(estadoPalavra());
  ultimaMudancaPalavra = { chave: '', em: 0 };
  aplicarEstadoPalavra(de.pop());
}

function botoesDesfazerPalavra() {
  $('palavra-desfazer').disabled = !desfazerPalavra.length;
  $('palavra-refazer').disabled = !refazerPalavra.length;
}

$('palavra-desfazer').addEventListener('click', () => andarNoHistoricoPalavra(desfazerPalavra, refazerPalavra));
$('palavra-refazer').addEventListener('click', () => andarNoHistoricoPalavra(refazerPalavra, desfazerPalavra));
$('palavra-texto').addEventListener('keydown', (e) => {
  const tecla = e.key.toLowerCase();
  if (!(e.ctrlKey || e.metaKey) || (tecla !== 'z' && tecla !== 'y')) return;
  e.preventDefault();
  $(tecla === 'y' || e.shiftKey ? 'palavra-refazer' : 'palavra-desfazer').click();
});
$('palavra-editor').addEventListener('keydown', (e) => {
  if (e.key === 'Escape') $('palavra-balao').hidden = true;
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') {
    e.preventDefault();
    $('palavra-salvar').click();
  }
});
// Os botões da barra não tiram o cursor do texto.
$('palavra-ferramentas').addEventListener('mousedown', (e) => { if (e.target.closest('button')) e.preventDefault(); });

/** Tocar num versículo do texto abre o cartão dele ali mesmo. */
document.addEventListener('click', (e) => {
  const balao = $('palavra-balao');
  const marca = e.target.closest('#palavra-texto mark');
  const r = marca && referenciasPalavra().find((x) => x.chave === marca.dataset.ref);
  if (!r) {
    if (!e.target.closest('#palavra-balao')) balao.hidden = true;
    return;
  }
  balao.replaceChildren(cartaoConferir(r));
  balao.hidden = false;
  const m = marca.getBoundingClientRect();
  const pai = (balao.offsetParent || document.body).getBoundingClientRect();
  balao.style.left = Math.max(12, Math.min(m.left, document.documentElement.clientWidth - balao.offsetWidth - 12)) - pai.left + 'px';
  balao.style.top = m.bottom + 8 - pai.top + 'px';
});

// Inserir versículo: livro, capítulo e versículos, na posição do cursor e já confirmado.
$('versiculo-livro').replaceChildren(el('option', { value: '' }, 'Escolha o livro'),
  ...[['Antigo Testamento', 0, 39], ['Novo Testamento', 39, 66]].map(([nome, a, b]) => el('optgroup', { label: nome },
    folhaPalavra.LIVROS.slice(a, b).map((l, i) => el('option', { value: String(a + i) }, l[0])))));

function referenciaDaJanela() {
  const livro = $('versiculo-livro').value;
  return folhaPalavra.montarReferencia(livro === '' ? -1 : Number(livro), $('versiculo-capitulo').value, $('versiculo-de').value, $('versiculo-ate').value);
}

function previaVersiculo() {
  $('versiculo-erro').hidden = true;
  try {
    $('versiculo-previa').textContent = `No texto: ${referenciaDaJanela()}`;
  } catch {
    $('versiculo-previa').textContent = 'Entra onde está o cursor e já fica confirmado para o telão.';
  }
}
for (const id of ['versiculo-livro', 'versiculo-capitulo', 'versiculo-de', 'versiculo-ate']) $(id).addEventListener('input', previaVersiculo);

$('versiculo-cancelar').addEventListener('click', () => $('dlg-versiculo').close());
$('palavra-versiculo').addEventListener('click', () => {
  editorPalavra.ler();
  for (const id of ['versiculo-capitulo', 'versiculo-de', 'versiculo-ate']) $(id).value = '';
  previaVersiculo();
  abrirDialogo($('dlg-versiculo'), $('versiculo-erro'), async () => {
    const ref = referenciaDaJanela();
    const r = editorPalavra.comReferencia(ref);
    mudarPalavra(r.blocos, '', { ...decisoesPalavra, [ref]: { status: 'confirmada' } });
    // Depois que a janela fecha, a pessoa continua escrevendo dali.
    setTimeout(() => editorPalavra.focar(r.id, { em: r.em }));
  });
  $('versiculo-livro').focus();
});

// ---------- Imagens ----------

/** Põe no <img> a imagem da Palavra (baixada com o login, guardada para não baixar de novo). */
function miniaturaPalavra(arquivo, alt) {
  const img = el('img', { alt, loading: 'lazy' });
  const id = palavraAtual && palavraAtual.id;
  if (!id || !arquivo) return img;
  const chave = id + '/' + arquivo;
  if (urlsMiniaturas.has(chave)) {
    img.src = urlsMiniaturas.get(chave);
    return img;
  }
  fetch(`/api/palavras/${encodeURIComponent(id)}/imagens/${encodeURIComponent(arquivo)}`, { headers: { Authorization: 'Bearer ' + token } })
    .then((r) => (r.ok ? r.blob() : null))
    .then((b) => {
      if (!b) return;
      urlsMiniaturas.set(chave, URL.createObjectURL(b));
      img.src = urlsMiniaturas.get(chave);
    })
    .catch(() => {});
  return img;
}

/** A imagem no meio do texto, ou o aviso de que ela não foi enviada. */
function figuraNoTexto(bloco) {
  const imagem = imagensPalavra.find((i) => chaveLegenda(i.legenda) === chaveLegenda(bloco.legenda));
  return el('figure', { class: imagem ? null : 'faltando' },
    imagem ? miniaturaPalavra(imagem.miniatura, imagem.legenda) : null,
    el('figcaption', {},
      el('span', {}, imagem ? 'Imagem no telão: ' : 'Imagem não encontrada: ', el('strong', {}, bloco.legenda),
        imagem ? null : '. Envie uma imagem com essa legenda.'),
      botao('Tirar do texto', () => {
        editorPalavra.ler();
        mudarPalavra(editorPalavra.blocos.filter((b) => b.id !== bloco.id));
      })));
}

async function avisarImagensSemHolyrics() {
  try {
    const est = await api('GET', '/api/estado');
    $('palavra-imagens-aviso').hidden = est.cartazesNoHolyrics !== false;
  } catch {
    $('palavra-imagens-aviso').hidden = true;
  }
}

function erroImagens(texto) {
  $('palavra-imagens-erro').textContent = texto;
  $('palavra-imagens-erro').hidden = !texto;
}

function atualizarImagensPalavra(lista) {
  imagensPalavra = lista || [];
  palavraAtual.imagens = imagensPalavra;
  desenharImagensPalavra();
  editorPalavra.desenhar();
  agendarAnalisePalavra(0);
}

function desenharImagensPalavra() {
  const uso = usoDasImagens(trechosPalavra);
  $('palavra-imagens-contagem').textContent = imagensPalavra.length ? `${imagensPalavra.length} de 20` : '';
  $('palavra-imagens').replaceChildren(...(imagensPalavra.length ? imagensPalavra.map((i) => linhaImagemPalavra(i, uso.get(i.id) || []))
    : [el('p', { class: 'dica' }, 'Mapas, fotos e ilustrações para o telão. No tablet, cada imagem do texto vira um botão.')]));
}

function linhaImagemPalavra(imagem, trechos) {
  const caminho = `/api/palavras/${encodeURIComponent(palavraAtual.id)}/imagens/${encodeURIComponent(imagem.id)}`;
  const legenda = el('input', { type: 'text', value: imagem.legenda, maxlength: '80', autocomplete: 'off' });
  legenda.addEventListener('change', async () => {
    const nova = legenda.value.trim();
    if (!nova || nova === imagem.legenda) {
      legenda.value = imagem.legenda;
      return;
    }
    erroImagens('');
    try {
      const r = await api('PUT', caminho, { legenda: nova });
      // A imagem no texto passa a usar a legenda nova (o texto fica para salvar).
      const atual = textoPalavra();
      const trocado = trocarLegendaNoTexto(atual, imagem.legenda, nova);
      imagensPalavra = r.imagens;
      if (trocado !== atual) mudarPalavra(folhaPalavra.lerTexto(trocado));
      atualizarImagensPalavra(r.imagens);
    } catch (err) {
      legenda.value = imagem.legenda;
      erroImagens(err.message);
    }
  });
  const comLegenda = el('input', { type: 'checkbox', checked: !!imagem.legendaNoTelao });
  comLegenda.addEventListener('change', async () => {
    erroImagens('');
    try {
      atualizarImagensPalavra((await api('PUT', caminho, { legendaNoTelao: comLegenda.checked })).imagens);
    } catch (err) {
      comLegenda.checked = !comLegenda.checked;
      erroImagens(err.message);
    }
  });
  const usada = trechos.length;
  return el('div', { class: 'palavra-imagem' },
    miniaturaPalavra(imagem.miniatura, imagem.legenda),
    el('div', {},
      el('label', {}, 'Legenda', legenda),
      el('label', { class: 'marcar' }, comLegenda, 'Mostrar legenda no telão'),
      el('div', { class: 'palavra-imagem-acoes' },
        el('span', { class: 'palavra-imagem-uso' + (usada ? '' : ' nao-usada') },
          usada ? (usada === 1 ? `No trecho ${trechos[0]}` : `Nos trechos ${trechos.join(', ')}`) : 'Não usada'),
        botao('Inserir no texto', () => editorPalavra.inserirImagem(imagem.legenda)),
        botao('Excluir', async () => {
          const aviso = usada ? ' No texto, vai aparecer que ela falta.' : '';
          if (!confirm(`Excluir a imagem "${imagem.legenda}"?${aviso}`)) return;
          erroImagens('');
          try {
            atualizarImagensPalavra((await api('DELETE', caminho)).imagens);
          } catch (err) {
            erroImagens(err.message);
          }
        }, 'perigo pequeno'))));
}

/** Envia as imagens (a Palavra nova é salva antes como rascunho). Com [inserir], põe onde está o cursor. */
async function enviarImagensPalavra(arquivos, { inserir = false } = {}) {
  erroImagens('');
  const lista = [...arquivos];
  if (!lista.length) return;
  if (!palavraAtual.id) {
    await salvarPalavra(false);
    if (!palavraAtual.id) return;
  }
  for (const arquivo of lista) {
    if (!/^image\/(jpeg|png)$/.test(arquivo.type)) {
      erroImagens(`"${arquivo.name}" não é JPG nem PNG.`);
      continue;
    }
    const bytes = await arquivo.arrayBuffer();
    const enviar = (legenda) => api('POST', `/api/palavras/${encodeURIComponent(palavraAtual.id)}/imagens?legenda=${encodeURIComponent(legenda)}`,
      bytes, { bruto: true, tipo: arquivo.type });
    try {
      const sugerida = legendaDoArquivo(arquivo.name);
      let r;
      try {
        r = await enviar(sugerida);
      } catch (err) {
        // Legenda do nome do arquivo repetida ou inválida: o servidor numera ("Imagem 3").
        if (!sugerida || !/legenda/i.test(err.message)) throw err;
        r = await enviar('');
      }
      atualizarImagensPalavra(r.imagens);
      if (inserir) editorPalavra.inserirImagem(r.imagens[r.imagens.length - 1].legenda);
    } catch (err) {
      erroImagens(err.message);
      return;
    }
  }
}

$('palavra-imagens-arquivos').addEventListener('change', (e) => {
  const arquivos = [...e.target.files];
  e.target.value = '';
  enviarImagensPalavra(arquivos);
});
$('palavra-imagem-arquivo').addEventListener('change', (e) => {
  const arquivos = [...e.target.files];
  e.target.value = '';
  enviarImagensPalavra(arquivos, { inserir: true });
});
{
  const zona = $('palavra-imagens-zona');
  zona.addEventListener('dragover', (e) => {
    e.preventDefault();
    zona.classList.add('arrastando');
  });
  zona.addEventListener('dragleave', () => zona.classList.remove('arrastando'));
  zona.addEventListener('drop', (e) => {
    e.preventDefault();
    zona.classList.remove('arrastando');
    enviarImagensPalavra(e.dataTransfer.files);
  });
  // Imagem colada na área de imagens é só enviada (colada no texto, entra onde está o cursor).
  zona.addEventListener('paste', (e) => {
    const arquivos = [...(e.clipboardData?.files || [])].filter((f) => f.type.startsWith('image/'));
    if (!arquivos.length) return;
    e.preventDefault();
    enviarImagensPalavra(arquivos);
  });
}

function decidir(chave, status, ajuste) {
  editorPalavra.ler();
  const decisoes = { ...decisoesPalavra };
  if (status) decisoes[chave] = ajuste ? { status, ajuste } : { status };
  else delete decisoes[chave];
  mudarPalavra(editorPalavra.blocos, '', decisoes);
}

function desenharVersoesPalavra() {
  const versoes = palavraAtual.versoes || [];
  $('palavra-versoes').replaceChildren(...(versoes.length ? versoes.map((v) =>
    el('div', { class: 'palavra-versao' },
      el('span', {}, `${dataCurta(v.em)}${v.por ? ' · ' + v.por : ''}`),
      botao('Restaurar', () => {
        if (palavraAlterada && !confirm('Trocar o texto atual, que tem alterações não salvas, por esta versão?')) return;
        $('palavra-campo-titulo').value = v.titulo;
        editorPalavra.ler();
        mudarPalavra(folhaPalavra.lerTexto(v.texto));
      })))
    : [el('p', { class: 'dica' }, 'Cada vez que você salva, o texto anterior fica guardado aqui.')]));
}

/** O que falta para ficar pronta (a mesma regra do servidor). */
function pendenciasPalavra() {
  const refs = trechosPalavra.flatMap((t) => t.referencias);
  return [
    $('palavra-campo-titulo').value.trim() ? null : 'Falta o título.',
    trechosPalavra.length ? null : 'O texto está vazio.',
    $('palavra-campo-data').value ? null : 'Falta a data do culto.',
    refs.some((r) => r.status === 'pendente') ? 'Há versículos para conferir.' : null,
    refs.some((r) => r.status === 'incompleta') ? 'Há referências incompletas para ajustar ou ignorar.' : null,
    trechosPalavra.some((t) => (t.imagens || []).some((i) => !i.id)) ? 'Há marcas de imagem sem imagem enviada com essa legenda.' : null,
  ].filter(Boolean);
}

async function salvarPalavra(pronta) {
  editorPalavra.ler();
  const erro = $('palavra-erro');
  erro.hidden = true;
  cancelarAnalisePalavra();
  const corpo = {
    titulo: $('palavra-campo-titulo').value.trim(),
    data: $('palavra-campo-data').value,
    serie: $('palavra-campo-serie').value.trim(),
    minutos: Number($('palavra-campo-minutos').value) || 40,
    texto: textoPalavra(),
    decisoes: decisoesPalavra,
    pronta,
  };
  try {
    palavraAtual = palavraAtual.id
      ? await api('PUT', '/api/palavras/' + palavraAtual.id, corpo)
      : await api('POST', '/api/palavras', corpo);
    decisoesPalavra = { ...palavraAtual.decisoes };
    imagensPalavra = palavraAtual.imagens || [];
    $('palavra-excluir').hidden = false;
    marcarPalavraAlterada(false);
    desenharAnalisePalavra(palavraAtual.trechos, palavraAtual.minutosTopicos);
    desenharVersoesPalavra();
  } catch (err) {
    erro.textContent = err.message;
    erro.hidden = false;
  }
}

$('palavra-nova').addEventListener('click', () => abrirPalavra(null));
$('palavra-voltar').addEventListener('click', () => {
  editorPalavra.ler();
  if (palavraAlterada && !confirm('Sair sem salvar as alterações?')) return;
  carregarPalavras();
});
$('palavra-salvar').addEventListener('click', async () => {
  // Uma Palavra pronta que ganhou pendências volta para rascunho ao salvar (e o aviso diz por quê).
  const eraPronta = !!palavraAtual.pronta;
  const falta = pendenciasPalavra();
  await salvarPalavra(eraPronta && !falta.length);
  if (eraPronta && falta.length && $('palavra-erro').hidden) {
    mensagem($('palavra-salvo'), 'Salvo como rascunho: ' + falta.join(' '), false);
  }
});
$('palavra-pronta').addEventListener('click', () => {
  if (palavraAtual.pronta) return salvarPalavra(false);
  const falta = pendenciasPalavra();
  if (falta.length) {
    $('palavra-erro').textContent = 'Ainda não pode ficar pronta: ' + falta.join(' ');
    $('palavra-erro').hidden = false;
    return;
  }
  return salvarPalavra(true);
});
$('palavra-excluir').addEventListener('click', async () => {
  if (!palavraAtual.id || !confirm(`Excluir a Palavra "${palavraAtual.titulo}" e as versões guardadas?`)) return;
  try {
    await api('DELETE', '/api/palavras/' + palavraAtual.id);
    palavraAlterada = false;
    carregarPalavras();
  } catch (err) {
    $('palavra-erro').textContent = err.message;
    $('palavra-erro').hidden = false;
  }
});

for (const id of ['palavra-campo-titulo', 'palavra-campo-data', 'palavra-campo-serie', 'palavra-campo-minutos']) {
  $(id).addEventListener('input', () => {
    marcarPalavraAlterada();
    desenharPendenciasPalavra();
    desenharTemposPalavra();
  });
}
// Mostra "Alterações não salvas" já na primeira letra, sem esperar a leitura do texto.
$('palavra-texto').addEventListener('input', () => marcarPalavraAlterada());

// Destacar: a frase selecionada (ou a do cursor) vira um slide para projetar no telão.
$('palavra-destacar').addEventListener('click', () => {
  const achou = editorPalavra.destacar();
  $('palavra-importar-erro').hidden = achou;
  if (!achou) $('palavra-importar-erro').textContent = 'Selecione a frase que vai para o telão, ou deixe o cursor nela, e toque em Destacar frase.';
});

$('palavra-topico').addEventListener('click', () => editorPalavra.inserirTopico());

$('palavra-arquivo').addEventListener('change', async (e) => {
  const arquivo = e.target.files[0];
  e.target.value = '';
  if (!arquivo) return;
  const erro = $('palavra-importar-erro');
  erro.hidden = true;
  if (textoPalavra().trim() && !confirm(`Trocar o texto atual pelo de "${arquivo.name}"?`)) return;
  try {
    // PDF é lido aqui no navegador; Word e TXT, pelo servidor.
    const texto = /\.pdf$/i.test(arquivo.name) ? await textoDoPdf(arquivo)
      : (await api('POST', '/api/palavras/importar?nome=' + encodeURIComponent(arquivo.name),
        await arquivo.arrayBuffer(), { bruto: true, tipo: 'application/octet-stream' })).texto;
    usarTextoImportado(texto, arquivo.name.replace(/\.[^.]+$/, ''));
  } catch (err) {
    erro.textContent = err.message;
    erro.hidden = false;
  }
});

/** Põe no editor o texto vindo de um arquivo ou do Google Docs (e o título, se ainda não houver). */
function usarTextoImportado(texto, titulo) {
  editorPalavra.ler();
  if (titulo && !$('palavra-campo-titulo').value.trim()) $('palavra-campo-titulo').value = titulo;
  mudarPalavra(folhaPalavra.lerTexto(texto));
}

$('palavra-google').addEventListener('click', () => {
  $('palavra-google-linha').hidden = false;
  $('palavra-google-link').focus();
});
$('palavra-google-cancelar').addEventListener('click', () => {
  $('palavra-google-linha').hidden = true;
  $('palavra-google-link').value = '';
});
async function importarGoogleDocs() {
  const erro = $('palavra-importar-erro');
  erro.hidden = true;
  const link = $('palavra-google-link').value.trim();
  if (!link) return;
  if (textoPalavra().trim() && !confirm('Trocar o texto atual pelo do documento do Google Docs?')) return;
  const botaoImportar = $('palavra-google-importar');
  botaoImportar.disabled = true;
  try {
    const r = await api('POST', '/api/palavras/google', { link });
    usarTextoImportado(r.texto, '');
    $('palavra-google-linha').hidden = true;
    $('palavra-google-link').value = '';
  } catch (err) {
    erro.textContent = err.message;
    erro.hidden = false;
  } finally {
    botaoImportar.disabled = false;
  }
}
$('palavra-google-importar').addEventListener('click', importarGoogleDocs);
$('palavra-google-link').addEventListener('keydown', (e) => {
  if (e.key === 'Enter') {
    e.preventDefault();
    importarGoogleDocs();
  }
});
