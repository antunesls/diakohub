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
/** Minutos previstos por tópico (escritos no tópico, como "(10 min)"). */
let minutosTopicosPalavra = {};
let analiseAgendada = null;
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
      texto: $('palavra-texto').value,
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
  $('palavra-texto').value = palavraAtual.texto;
  $('palavra-titulo-tela').textContent = id ? palavraAtual.titulo || 'Palavra' : 'Nova Palavra';
  $('palavra-excluir').hidden = !id;
  $('palavra-ensaio-info').textContent = textoUltimoEnsaio(palavraAtual.ultimoEnsaio);
  marcarPalavraAlterada(false);
  desenharAnalisePalavra(palavraAtual.trechos, palavraAtual.minutosTopicos);
  desenharVersoesPalavra();
  $('palavras-lista-tela').hidden = true;
  $('palavra-editor').hidden = false;
  $('palavra-campo-titulo').focus();
}

function marcarPalavraAlterada(alterada = true) {
  palavraAlterada = alterada;
  const situacao = palavraAtual && palavraAtual.id ? SITUACOES_PALAVRA[palavraAtual.situacao] : 'Nova';
  $('palavra-salvo').textContent = alterada ? 'Alterações não salvas' : situacao;
  $('palavra-pronta').textContent = palavraAtual && palavraAtual.pronta ? 'Voltar para rascunho' : 'Marcar como pronta';
}

/** Pede ao servidor os trechos e versículos do texto atual (o mesmo cálculo que o tablet usa). */
function agendarAnalisePalavra(espera = 600) {
  clearTimeout(analiseAgendada);
  analiseAgendada = setTimeout(async () => {
    try {
      const r = await api('POST', '/api/palavras/analisar',
        { texto: $('palavra-texto').value, decisoes: decisoesPalavra, imagens: imagensPalavra });
      desenharAnalisePalavra(r.trechos, r.minutosTopicos);
    } catch (err) {
      mensagem($('palavra-contagem'), err.message, false);
    }
  }, espera);
}

const ROTULO_STATUS = { pendente: 'Conferir', confirmada: 'Confirmado', ignorada: 'Ignorado', incompleta: 'Incompleto' };

function desenharAnalisePalavra(trechos, minutosTopicos = {}) {
  trechosPalavra = trechos;
  minutosTopicosPalavra = minutosTopicos || {};
  const refs = trechos.flatMap((t) => t.referencias);
  const somaTopicos = Object.values(minutosTopicosPalavra).reduce((s, m) => s + m, 0);
  const previsto = Number($('palavra-campo-minutos').value) || 40;
  $('palavra-contagem').textContent = [
    `${trechos.length} trecho(s)`,
    `${refs.filter((r) => r.status !== 'ignorada' && r.ref).length} versículo(s)`,
    trechos.some((t) => (t.destaques || []).length) ? `${trechos.reduce((s, t) => s + (t.destaques || []).length, 0)} destaque(s)` : null,
    trechos.some((t) => (t.imagens || []).length) ? `${trechos.reduce((s, t) => s + (t.imagens || []).length, 0)} imagem(ns)` : null,
    somaTopicos ? `tópicos somam ${somaTopicos} de ${previsto} min` : null,
  ].filter(Boolean).join(' · ');

  // Trechos numerados como vão para a TV do palco, com os versículos destacados.
  let topico = null;
  const blocos = [];
  for (const t of trechos) {
    if (t.topico && t.topico !== topico) {
      const min = minutosTopicosPalavra[t.topico];
      blocos.push(el('h3', { class: 'palavra-topico' }, t.topico, min ? el('span', { class: 'palavra-topico-min' }, ` · ${min} min`) : null));
    }
    topico = t.topico;
    const partes = [];
    let pos = 0;
    for (const r of t.referencias) {
      partes.push(t.texto.slice(pos, r.inicio));
      partes.push(el('mark', { class: 'palavra-ref ' + r.status, title: r.nome || 'Referência incompleta' }, t.texto.slice(r.inicio, r.fim)));
      pos = r.fim;
    }
    partes.push(t.texto.slice(pos));
    blocos.push(el('div', { class: 'palavra-trecho' }, el('span', { class: 'palavra-num' }, String(t.numero)),
      el('div', {}, el('p', {}, partes),
        (t.destaques || []).map((d) => el('p', { class: 'palavra-destaque' }, '“' + d + '”')),
        (t.imagens || []).map(chipImagemNoTrecho))));
  }
  $('palavra-trechos').replaceChildren(...(blocos.length ? blocos
    : [el('p', { class: 'dica' }, 'Escreva ou cole o texto: cada parágrafo vira um trecho.')]));

  // Uma linha por referência (a mesma escrita em vários trechos aparece uma vez só).
  const vistas = new Map();
  for (const r of refs) if (!vistas.has(r.original)) vistas.set(r.original, r);
  $('palavra-versiculos').replaceChildren(...(vistas.size ? [...vistas.values()].map(linhaVersiculo)
    : [el('p', { class: 'dica' }, 'Nenhum versículo achado. Escreva as referências no texto, como "Jo 3.16" ou "1 Coríntios 13:4-7".')]));
  desenharImagensPalavra();
}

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

/** A marca [Imagem: …] na prévia: miniatura e legenda, ou o aviso de que falta a imagem. */
function chipImagemNoTrecho(marca) {
  const imagem = marca.id && imagensPalavra.find((i) => i.id === marca.id);
  if (!imagem) {
    return el('div', { class: 'palavra-imagem-chip faltando' },
      `Imagem não encontrada: "${marca.legenda}". Envie uma imagem com essa legenda ou corrija a marca.`);
  }
  return el('div', { class: 'palavra-imagem-chip' },
    miniaturaPalavra(imagem.miniatura, ''), imagem.legenda, imagem.legendaNoTelao ? el('span', { class: 'dica' }, ' · com legenda') : null);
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
  agendarAnalisePalavra(0);
}

function desenharImagensPalavra() {
  const uso = usoDasImagens(trechosPalavra);
  $('palavra-imagens-contagem').textContent = imagensPalavra.length ? `${imagensPalavra.length} de 20` : '';
  $('palavra-imagens').replaceChildren(...(imagensPalavra.length ? imagensPalavra.map((i) => linhaImagemPalavra(i, uso.get(i.id) || []))
    : [el('p', { class: 'dica' }, 'Mapas, fotos e ilustrações para o telão. Cada imagem entra no texto pela marca [Imagem: legenda] e vira um botão no tablet.')]));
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
      // As marcas da legenda antiga passam a usar a nova (o texto fica para salvar).
      const t = $('palavra-texto');
      const trocado = trocarLegendaNoTexto(t.value, imagem.legenda, nova);
      if (trocado !== t.value) {
        t.value = trocado;
        marcarPalavraAlterada();
      }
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
        botao('Inserir no texto', () => inserirMarcaNoTexto(imagem.legenda)),
        botao('Excluir', async () => {
          const aviso = usada ? ' A marca no texto vai ficar sem imagem.' : '';
          if (!confirm(`Excluir a imagem "${imagem.legenda}"?${aviso}`)) return;
          erroImagens('');
          try {
            atualizarImagensPalavra((await api('DELETE', caminho)).imagens);
          } catch (err) {
            erroImagens(err.message);
          }
        }, 'perigo pequeno'))));
}

/** Escreve [Imagem: legenda] onde está o cursor do texto. */
function inserirMarcaNoTexto(legenda) {
  const t = $('palavra-texto');
  const r = inserirMarcaImagem(t.value, t.selectionStart ?? t.value.length, legenda);
  t.value = r.texto;
  t.focus();
  t.setSelectionRange(r.cursor, r.cursor);
  marcarPalavraAlterada();
  agendarAnalisePalavra(0);
}

/** Envia as imagens (a Palavra nova é salva antes como rascunho). Com [inserir], põe a marca no texto. */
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
      if (inserir) inserirMarcaNoTexto(r.imagens[r.imagens.length - 1].legenda);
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
  // Imagem colada: no texto, entra com a marca onde está o cursor; na área de imagens, só é enviada.
  const colar = (inserir) => (e) => {
    const arquivos = [...(e.clipboardData?.files || [])].filter((f) => f.type.startsWith('image/'));
    if (!arquivos.length) return;
    e.preventDefault();
    enviarImagensPalavra(arquivos, { inserir });
  };
  $('palavra-texto').addEventListener('paste', colar(true));
  zona.addEventListener('paste', colar(false));
}

function decidir(original, status, ajuste) {
  if (status) decisoesPalavra[original] = ajuste ? { status, ajuste } : { status };
  else delete decisoesPalavra[original];
  marcarPalavraAlterada();
  agendarAnalisePalavra(0);
}

function linhaVersiculo(r) {
  const acoes = [];
  if (r.status === 'pendente') {
    acoes.push(botao('Confirmar', () => decidir(r.original, 'confirmada'), 'pequeno'));
    acoes.push(botao('Ajustar', () => abrirAjuste(linha, r)));
    acoes.push(botao('Ignorar', () => decidir(r.original, 'ignorada')));
  } else if (r.status === 'incompleta') {
    acoes.push(botao('Ajustar', () => abrirAjuste(linha, r), 'pequeno'));
    acoes.push(botao('Ignorar', () => decidir(r.original, 'ignorada')));
  } else {
    acoes.push(botao('Desfazer', () => decidir(r.original, null)));
  }
  const linha = el('div', { class: 'palavra-versiculo ' + r.status },
    el('div', { class: 'palavra-versiculo-texto' },
      el('strong', {}, r.nome || r.original),
      el('div', { class: 'dica' }, [
        ROTULO_STATUS[r.status],
        r.nome && r.nome !== r.original ? `escrito "${r.original}"` : null,
        r.status === 'incompleta' ? 'falta o versículo' : null,
      ].filter(Boolean).join(' · '))),
    el('div', { class: 'palavra-versiculo-acoes' }, acoes));
  return linha;
}

/** Campo para digitar a referência certa no lugar da achada. */
function abrirAjuste(linha, r) {
  const campo = el('input', { type: 'text', value: r.ref || r.original, 'aria-label': 'Referência certa, ex.: Jo 3.16' });
  const erro = el('p', { class: 'erro', hidden: true });
  const confirmar = () => {
    if (!/\d+\s*[.:]\s*\d+/.test(campo.value)) {
      erro.textContent = 'Escreva livro, capítulo e versículo, como "Sl 23.1-6".';
      erro.hidden = false;
      return;
    }
    decidir(r.original, 'confirmada', campo.value.trim());
  };
  campo.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); confirmar(); } });
  linha.querySelector('.palavra-versiculo-acoes').replaceChildren(campo, botao('OK', confirmar, 'pequeno'), botao('Cancelar', () => desenharAnalisePalavra(trechosPalavra)));
  linha.append(erro);
  campo.focus();
  campo.select();
}

function desenharVersoesPalavra() {
  const versoes = palavraAtual.versoes || [];
  $('palavra-versoes').replaceChildren(...(versoes.length ? versoes.map((v) =>
    el('div', { class: 'palavra-versao' },
      el('span', {}, `${dataCurta(v.em)}${v.por ? ' · ' + v.por : ''}`),
      botao('Restaurar', () => {
        if (palavraAlterada && !confirm('Trocar o texto atual, que tem alterações não salvas, por esta versão?')) return;
        $('palavra-campo-titulo').value = v.titulo;
        $('palavra-texto').value = v.texto;
        marcarPalavraAlterada();
        agendarAnalisePalavra(0);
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
  const erro = $('palavra-erro');
  erro.hidden = true;
  clearTimeout(analiseAgendada);
  const corpo = {
    titulo: $('palavra-campo-titulo').value.trim(),
    data: $('palavra-campo-data').value,
    serie: $('palavra-campo-serie').value.trim(),
    minutos: Number($('palavra-campo-minutos').value) || 40,
    texto: $('palavra-texto').value,
    decisoes: decisoesPalavra,
    pronta,
  };
  try {
    palavraAtual = palavraAtual.id
      ? await api('PUT', '/api/palavras/' + palavraAtual.id, corpo)
      : await api('POST', '/api/palavras', corpo);
    decisoesPalavra = { ...palavraAtual.decisoes };
    imagensPalavra = palavraAtual.imagens || [];
    $('palavra-titulo-tela').textContent = palavraAtual.titulo || 'Palavra';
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
  $(id).addEventListener('input', () => marcarPalavraAlterada());
}
$('palavra-texto').addEventListener('input', () => {
  marcarPalavraAlterada();
  agendarAnalisePalavra();
});

// Destacar: envolve o trecho selecionado em **…** (vira uma frase para projetar no telão).
$('palavra-destacar').addEventListener('click', () => {
  const t = $('palavra-texto');
  const [ini, fim] = [t.selectionStart, t.selectionEnd];
  const selecionado = t.value.slice(ini, fim).trim();
  if (!selecionado) {
    $('palavra-importar-erro').textContent = 'Selecione no texto a frase que vai para o telão e toque em Destacar.';
    $('palavra-importar-erro').hidden = false;
    return;
  }
  $('palavra-importar-erro').hidden = true;
  t.value = t.value.slice(0, ini) + '**' + selecionado + '**' + t.value.slice(fim);
  t.focus();
  t.setSelectionRange(ini, ini + selecionado.length + 4);
  marcarPalavraAlterada();
  agendarAnalisePalavra(0);
});

$('palavra-topico').addEventListener('click', () => {
  const t = $('palavra-texto');
  const antes = t.value.slice(0, t.selectionStart).replace(/\s*$/, '');
  const depois = t.value.slice(t.selectionEnd).replace(/^\s*/, '');
  const marca = '# Novo tópico (5 min)';
  t.value = (antes ? antes + '\n\n' : '') + marca + '\n' + depois;
  const inicio = (antes ? antes.length + 2 : 0) + 2;
  t.focus();
  t.setSelectionRange(inicio, inicio + 'Novo tópico'.length);
  marcarPalavraAlterada();
  agendarAnalisePalavra();
});

$('palavra-arquivo').addEventListener('change', async (e) => {
  const arquivo = e.target.files[0];
  e.target.value = '';
  if (!arquivo) return;
  const erro = $('palavra-importar-erro');
  erro.hidden = true;
  if ($('palavra-texto').value.trim() && !confirm(`Trocar o texto atual pelo de "${arquivo.name}"?`)) return;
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
  $('palavra-texto').value = texto;
  if (titulo && !$('palavra-campo-titulo').value.trim()) $('palavra-campo-titulo').value = titulo;
  marcarPalavraAlterada();
  agendarAnalisePalavra(0);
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
  if ($('palavra-texto').value.trim() && !confirm('Trocar o texto atual pelo do documento do Google Docs?')) return;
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
