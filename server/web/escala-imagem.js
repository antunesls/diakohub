'use strict';
// Imagem da escala para o grupo do WhatsApp: paisagem (quadro do mês) ou retrato (cartões por culto),
// de todas as semanas ou só uma. Desenhada no navegador, sem passar pelo servidor e sem dado interno.

const LARGURA_RETRATO_IMAGEM_ESCALA = 1080;
const LARGURA_PAISAGEM_IMAGEM_ESCALA = 1920;
const FONTE_IMAGEM_ESCALA = 'Inter, "Segoe UI", system-ui, -apple-system, Arial, sans-serif';
const fonteImagemEscala = (peso, px) => `${peso} ${px}px ${FONTE_IMAGEM_ESCALA}`;
const CORES_IMAGEM_ESCALA = { fundo: '#f7f5f0', cartao: '#ffffff', borda: '#e4e0d6', texto: '#2e2d2a', suave: '#5f5c55', primaria: '#1f5f5b', primariaEscura: '#16443f', linhaAlternada: '#faf8f4', neutro: '#f1eee6', alerta: '#b3261e' };

/** Observação marcada como "Destacar": negrito e vermelho; as outras, normal e cinza. */
const estiloObsImagemEscala = (culto) => (culto.observacaoDestaque ? { peso: 700, cor: CORES_IMAGEM_ESCALA.alerta } : { peso: 400, cor: CORES_IMAGEM_ESCALA.suave });

/** Qualidade escolhida vira fator de pixels; Alta (2×) é o padrão. */
const FATORES_IMAGEM_ESCALA = { padrao: 1, alta: 2, maxima: 3 };
function escalaImagemEscala(qualidade) {
  if (typeof qualidade === 'number') return Math.min(3, Math.max(1, Math.round(qualidade)));
  return FATORES_IMAGEM_ESCALA[qualidade] || 2;
}

/** Limite de altura do canvas (celulares antigos): cai para 2× e depois 1× se precisar. */
function fatorImagemEscala(blocos, alturaLogica = 0) {
  let fator = escalaImagemEscala(blocos?.qualidade);
  while (fator > 1 && alturaLogica * fator > 20000) fator -= 1;
  return fator;
}

/** Só cultos com pelo menos uma pessoa na aba pedida (mesma regra do PDF). */
function cultosDaImagemEscala(cultos, tipo) {
  return (cultos || []).filter((c) => (c?.funcoes?.[tipo] || []).some((f) => (c[tipo]?.[f] || []).length > 0));
}

/** "Santo (G · 1ª nota D)": o mesmo texto curto que a banda lê no PDF. */
function linhaMusicaEscala(m) {
  const extra = [m?.tom || '', m?.primeiraNota ? '1ª nota ' + m.primeiraNota : ''].filter(Boolean).join(' · ');
  return extra ? `${m.titulo} (${extra})` : String(m?.titulo || '');
}

/** Observação longa demais para a célula vai para o bloco do fim, como no PDF paisagem. */
const notaExtensaImagemEscala = (texto) => String(texto || '').length > 160 || /[\r\n]/.test(String(texto || ''));
const notaResumoImagemEscala = (texto) => (notaExtensaImagemEscala(texto) ? 'Ver observações dos cultos.' : texto);

/** Funções que viram colunas no quadro paisagem, na ordem oficial da escala. */
function colunasImagemEscala(cultos, tipo, ordemFuncoes = []) {
  const usadas = new Set();
  for (const c of cultos) for (const f of c.funcoes) usadas.add(f.nome);
  const ordem = ordemFuncoes.filter((f) => usadas.has(f));
  for (const nome of usadas) if (!ordem.includes(nome)) ordem.push(nome);
  return ordem;
}

/** "Ana Maria Souza" → "Ana"; título fica junto ("Pr. João"), como no PDF e na grade. */
const TITULO_MINISTERIO_IMAGEM_ESCALA = /^(pr|pra|pb|dc|dca|ev|miss|ap)\.?$/i;
function primeiroNomeImagemEscala(nome) {
  const partes = String(nome || '').trim().split(/\s+/).filter(Boolean);
  return partes.length > 1 && TITULO_MINISTERIO_IMAGEM_ESCALA.test(partes[0]) ? `${partes[0]} ${partes[1]}` : (partes[0] || '');
}

/** Conteúdo da imagem em blocos de texto: sem HTML, sem dado interno e sem culto vazio. */
function montarImagemEscala({ titulo, subtitulo, tipo, mes, formato = 'retrato', semana = '', qualidade = 'alta', cultos, ordemFuncoes = [], nomes = {}, rodape }) {
  const lista = cultosDaImagemEscala(cultos, tipo).map((c) => ({
    data: `${c.rotulo} · ${c.horaTexto}`,
    nome: c.nome || '',
    tema: tipo === 'pastoral' ? (c.tema || '') : '',
    ceia: !!c.ceia,
    funcoes: (c.funcoes?.[tipo] || [])
      .map((f) => ({ nome: f, pessoas: (c[tipo]?.[f] || []).map((p) => nomes[p.id] || primeiroNomeImagemEscala(p.nome)) }))
      .filter((f) => f.pessoas.length),
    musicas: tipo === 'louvor' ? (c.musicas || []).map(linhaMusicaEscala) : [],
    observacao: (c.observacoes || {})[tipo] || '',
    observacaoDestaque: !!(c.observacoes || {})[tipo] && (c.observacoesDestaque || []).includes(tipo),
  }));
  return {
    titulo: String(titulo || ''),
    subtitulo: String(subtitulo || ''),
    tipo,
    mes,
    formato: formato === 'paisagem' ? 'paisagem' : 'retrato',
    semana: semana || '',
    qualidade: FATORES_IMAGEM_ESCALA[qualidade] ? qualidade : 'alta',
    rodape: String(rodape || ''),
    colunas: colunasImagemEscala(lista, tipo, ordemFuncoes),
    cultos: lista,
  };
}

/** Quebra em linhas que caibam na largura; nunca devolve lista vazia. */
function quebrarTextoEscala(ctx, texto, largura) {
  const palavras = String(texto || '').split(/\s+/).filter(Boolean);
  const linhas = [];
  let atual = '';
  for (const palavra of palavras) {
    const teste = atual ? atual + ' ' + palavra : palavra;
    if (!atual || ctx.measureText(teste).width <= largura) atual = teste;
    else { linhas.push(atual); atual = palavra; }
  }
  if (atual) linhas.push(atual);
  return linhas.length ? linhas : [''];
}

// ---------- Retrato: cartões por culto ----------

/** Mede e prepara uma vez; desenhar e medir usam exatamente as mesmas alturas. */
function layoutCultoImagemEscala(ctx, culto, largura) {
  ctx.font = fonteImagemEscala(500, 23);
  const linhasNome = culto.nome ? quebrarTextoEscala(ctx, culto.nome, largura - 48) : [];
  ctx.font = fonteImagemEscala(400, 22);
  const funcoes = culto.funcoes.map((f) => ({
    nome: f.nome,
    linhas: quebrarTextoEscala(ctx, f.pessoas.join(', '), largura - 48 - 210),
  }));
  ctx.font = fonteImagemEscala(estiloObsImagemEscala(culto).peso, 20);
  const observacao = culto.observacao ? quebrarTextoEscala(ctx, culto.observacao, largura - 48) : [];
  let altura = 22 + 38 + 8 + 20; // topo, data, respiro e rodapé
  altura += linhasNome.length * 30;
  for (const f of funcoes) altura += f.linhas.length * 29 + 7;
  if (culto.musicas.length) altura += 6 + culto.musicas.length * 29;
  if (observacao.length) altura += 8 + observacao.length * 27;
  return { linhasNome, funcoes, observacao, altura };
}

function desenharRetratoImagemEscala(ctx, blocos, { medir = false, logo = null } = {}) {
  const margem = 56;
  const largura = LARGURA_RETRATO_IMAGEM_ESCALA - margem * 2;
  const cor = CORES_IMAGEM_ESCALA;
  const escrever = (texto, x, y, { peso = 400, px = 22, cor: c = cor.texto, alinhamento = 'left' } = {}) => {
    if (medir) return;
    ctx.font = fonteImagemEscala(peso, px);
    ctx.fillStyle = c;
    ctx.textAlign = alinhamento;
    ctx.textBaseline = 'top';
    ctx.fillText(texto, x, y);
  };
  const cartao = (x, y, w, h) => {
    if (typeof ctx.roundRect === 'function') ctx.roundRect(x, y, w, h, 18);
    else ctx.rect(x, y, w, h);
  };

  let y = margem;
  if (!medir) {
    ctx.fillStyle = cor.fundo;
    ctx.fillRect(0, 0, LARGURA_RETRATO_IMAGEM_ESCALA, ctx.canvas.height);
  }

  if (logo?.naturalWidth) {
    const alturaLogo = Math.min(64, Math.round(logo.naturalHeight * (240 / logo.naturalWidth)));
    const larguraLogo = Math.round(logo.naturalWidth * (alturaLogo / logo.naturalHeight));
    if (!medir) ctx.drawImage(logo, margem, y, larguraLogo, alturaLogo);
    y += alturaLogo + 20;
  }

  escrever(blocos.titulo, margem, y, { peso: 700, px: 38 });
  y += 48;
  escrever(blocos.subtitulo, margem, y, { peso: 400, px: 24, cor: cor.suave });
  y += 38;
  if (!medir) { ctx.fillStyle = cor.primaria; ctx.fillRect(margem, y, 72, 4); }
  y += 24;

  for (const culto of blocos.cultos) {
    const layout = layoutCultoImagemEscala(ctx, culto, largura);
    if (!medir) {
      ctx.beginPath();
      cartao(margem, y, largura, layout.altura);
      ctx.fillStyle = cor.cartao;
      ctx.fill();
      ctx.strokeStyle = cor.borda;
      ctx.lineWidth = 2;
      ctx.stroke();
    }
    let cy = y + 22;
    escrever(culto.data, margem + 24, cy, { peso: 700, px: 26 });
    if (culto.ceia) escrever('Santa Ceia', margem + largura - 24, cy + 3, { peso: 600, px: 19, cor: cor.primaria, alinhamento: 'right' });
    cy += 38;
    for (const linha of layout.linhasNome) { escrever(linha, margem + 24, cy, { peso: 500, px: 23 }); cy += 30; }
    cy += 8;
    for (const f of layout.funcoes) {
      escrever(f.nome, margem + 24, cy + 1, { peso: 600, px: 19, cor: cor.suave });
      for (const linha of f.linhas) { escrever(linha, margem + 24 + 210, cy, { px: 22 }); cy += 29; }
      cy += 7;
    }
    if (culto.musicas.length) {
      cy += 6;
      culto.musicas.forEach((texto, i) => { escrever(`${i + 1}. ${texto}`, margem + 24, cy, { px: 21 }); cy += 29; });
    }
    if (layout.observacao.length) {
      cy += 8;
      layout.observacao.forEach((linha, i) => {
        escrever((i === 0 ? 'Observação: ' : '') + linha, margem + 24, cy, { px: 20, ...estiloObsImagemEscala(culto) });
        cy += 27;
      });
    }
    y += layout.altura + 18;
  }

  y = desenharRodapeImagemEscala(ctx, blocos, { medir, y: y + 18, margem, escrever });
  return Math.ceil(y);
}

/** Rodapé comum: "Acompanhe sua escala em" + link da Minha Escala (sem QR). */
function desenharRodapeImagemEscala(ctx, blocos, { medir, y, margem, escrever }) {
  const altura = 64;
  escrever('Acompanhe sua escala em', margem + 24, y + 6, { px: 20, cor: CORES_IMAGEM_ESCALA.suave });
  escrever(blocos.rodape || '', margem + 24, y + 32, { peso: 600, px: 21, cor: CORES_IMAGEM_ESCALA.primaria });
  void medir;
  return y + altura;
}

// ---------- Paisagem: quadro mensal ----------

function layoutPaisagemImagemEscala(ctx, blocos, largura) {
  const comMusicas = blocos.tipo === 'louvor';
  const larguraCulto = 360;
  const larguraMusicas = comMusicas ? Math.round(largura * 0.24) : 0;
  const larguraFuncoes = largura - larguraCulto - larguraMusicas;
  const larguraFuncao = blocos.colunas.length ? larguraFuncoes / blocos.colunas.length : 0;
  const pad = 10;
  const passo = { data: 22, detalhe: 20, obs: 19, celula: 21 };

  const linhas = blocos.cultos.map((culto) => {
    const detalhe = [culto.nome, culto.tema, culto.ceia ? 'Santa Ceia' : ''].filter(Boolean).join(' · ');
    const obs = culto.observacao ? notaResumoImagemEscala(culto.observacao) : '';
    ctx.font = fonteImagemEscala(700, 17);
    const data = quebrarTextoEscala(ctx, culto.data, larguraCulto - pad * 2);
    ctx.font = fonteImagemEscala(400, 15);
    const detalheLinhas = detalhe ? quebrarTextoEscala(ctx, detalhe, larguraCulto - pad * 2) : [];
    ctx.font = fonteImagemEscala(estiloObsImagemEscala(culto).peso, 14);
    const obsLinhas = obs ? quebrarTextoEscala(ctx, 'Obs.: ' + obs, larguraCulto - pad * 2) : [];
    let altura = data.length * passo.data + detalheLinhas.length * passo.detalhe + obsLinhas.length * passo.obs + pad * 2;

    const funcoes = blocos.colunas.map((nome) => {
      const f = culto.funcoes.find((x) => x.nome === nome);
      ctx.font = fonteImagemEscala(400, 16);
      const l = quebrarTextoEscala(ctx, f ? f.pessoas.join(', ') : '', larguraFuncao - pad * 2);
      altura = Math.max(altura, l.length * passo.celula + pad * 2);
      return l;
    });
    let musicas = [];
    if (comMusicas) {
      ctx.font = fonteImagemEscala(400, 16);
      musicas = culto.musicas.map((m, i) => quebrarTextoEscala(ctx, `${i + 1}. ${m}`, larguraMusicas - pad * 2)).flat();
      altura = Math.max(altura, (musicas.length || 1) * passo.celula + pad * 2);
    }
    return { culto, data, detalheLinhas, obsLinhas, passo, funcoes, musicas, altura };
  });
  return { larguraCulto, larguraMusicas, larguraFuncao, linhas };
}

function desenharPaisagemImagemEscala(ctx, blocos, { medir = false, logo = null } = {}) {
  const margem = 56;
  const largura = LARGURA_PAISAGEM_IMAGEM_ESCALA - margem * 2;
  const cor = CORES_IMAGEM_ESCALA;
  const escrever = (texto, x, y, { peso = 400, px = 20, cor: c = cor.texto, alinhamento = 'left' } = {}) => {
    if (medir) return;
    ctx.font = fonteImagemEscala(peso, px);
    ctx.fillStyle = c;
    ctx.textAlign = alinhamento;
    ctx.textBaseline = 'top';
    ctx.fillText(texto, x, y);
  };

  let y = margem;
  if (!medir) {
    ctx.fillStyle = cor.fundo;
    ctx.fillRect(0, 0, LARGURA_PAISAGEM_IMAGEM_ESCALA, ctx.canvas.height);
  }

  // Cabeçalho em uma linha: logo à esquerda, título e subtítulo ao lado.
  const alturaCabecalhoPagina = 64;
  let xTexto = margem;
  if (logo?.naturalWidth) {
    const alturaLogo = Math.min(56, Math.round(logo.naturalHeight * (220 / logo.naturalWidth)));
    const larguraLogo = Math.round(logo.naturalWidth * (alturaLogo / logo.naturalHeight));
    if (!medir) ctx.drawImage(logo, margem, y, larguraLogo, alturaLogo);
    xTexto = margem + larguraLogo + 22;
  }
  escrever(blocos.titulo, xTexto, y + 2, { peso: 700, px: 32 });
  escrever(blocos.subtitulo, xTexto, y + 42, { px: 19, cor: cor.suave });
  y += alturaCabecalhoPagina + 18;

  const { larguraCulto, larguraMusicas, larguraFuncao, linhas } = layoutPaisagemImagemEscala(ctx, blocos, largura);
  const comMusicas = blocos.tipo === 'louvor';
  const alturaCabecalho = 50;

  const celula = (x, y, w, h, fundo = null) => {
    if (medir) return;
    if (fundo) { ctx.fillStyle = fundo; ctx.fillRect(x, y, w, h); }
    ctx.strokeStyle = cor.borda;
    ctx.lineWidth = 1;
    ctx.strokeRect(x + 0.5, y + 0.5, w - 1, h - 1);
  };
  const textoNaCelula = (texto, x, y, w, { peso = 400, px = 16, c = cor.texto } = {}) => {
    if (medir) return;
    ctx.font = fonteImagemEscala(peso, px);
    ctx.fillStyle = c;
    ctx.textAlign = 'left';
    ctx.textBaseline = 'top';
    ctx.fillText(texto, x, y, w);
  };

  // Cabeçalho da tabela
  let x = margem;
  celula(x, y, larguraCulto, alturaCabecalho, cor.neutro);
  textoNaCelula('Culto', x + 10, y + 15, larguraCulto - 20, { peso: 700, px: 15, c: cor.primariaEscura });
  x += larguraCulto;
  for (const nome of blocos.colunas) {
    celula(x, y, larguraFuncao, alturaCabecalho, cor.neutro);
    const linhasNome = quebrarTextoEscala(ctx, nome, larguraFuncao - 20);
    if (!medir) {
      ctx.font = fonteImagemEscala(700, 13);
      ctx.fillStyle = cor.primariaEscura;
      linhasNome.slice(0, 2).forEach((l, i) => ctx.fillText(l, x + 10, y + 8 + i * 15, larguraFuncao - 20));
    }
    x += larguraFuncao;
  }
  if (comMusicas) {
    celula(x, y, larguraMusicas, alturaCabecalho, cor.neutro);
    textoNaCelula('Músicas', x + 10, y + 15, larguraMusicas - 20, { peso: 700, px: 15, c: cor.primariaEscura });
  }
  y += alturaCabecalho;

  // Linhas
  linhas.forEach((linha, indice) => {
    const fundo = indice % 2 ? cor.linhaAlternada : cor.cartao;
    x = margem;
    celula(x, y, larguraCulto, linha.altura, fundo);
    let cy = y + 10;
    linha.data.forEach((l) => { textoNaCelula(l, x + 10, cy, larguraCulto - 20, { peso: 700, px: 17 }); cy += linha.passo.data; });
    linha.detalheLinhas.forEach((l) => { textoNaCelula(l, x + 10, cy, larguraCulto - 20, { px: 15, c: cor.suave }); cy += linha.passo.detalhe; });
    const estiloObs = estiloObsImagemEscala(linha.culto);
    linha.obsLinhas.forEach((l) => { textoNaCelula(l, x + 10, cy, larguraCulto - 20, { px: 14, peso: estiloObs.peso, c: estiloObs.cor }); cy += linha.passo.obs; });
    x += larguraCulto;
    linha.funcoes.forEach((l) => {
      celula(x, y, larguraFuncao, linha.altura, fundo);
      l.forEach((texto, i) => textoNaCelula(texto, x + 10, y + 10 + i * linha.passo.celula, larguraFuncao - 20, { px: 16 }));
      x += larguraFuncao;
    });
    if (comMusicas) {
      celula(x, y, larguraMusicas, linha.altura, fundo);
      linha.musicas.forEach((texto, i) => textoNaCelula(texto, x + 10, y + 10 + i * linha.passo.celula, larguraMusicas - 20, { px: 16 }));
    }
    y += linha.altura;
  });

  // Observações longas, fora da tabela (como no PDF paisagem).
  const longas = blocos.cultos.filter((c) => c.observacao && notaExtensaImagemEscala(c.observacao));
  if (longas.length) {
    y += 22;
    escrever('Observações dos cultos', margem, y, { peso: 700, px: 22, cor: cor.primariaEscura });
    y += 34;
    for (const c of longas) {
      escrever(`${c.data} · ${c.nome}`, margem, y, { peso: 600, px: 17 });
      y += 24;
      for (const linha of c.observacao.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n')) {
        escrever(linha, margem, y, { px: 17, ...estiloObsImagemEscala(c) });
        y += 23;
      }
      y += 6;
    }
  }

  y = desenharRodapeImagemEscala(ctx, blocos, { medir, y: y + 22, margem, escrever });
  return Math.ceil(y + margem);
}

// ---------- Escolha do formato, arquivo e canvas ----------

function desenharImagemEscala(ctx, blocos, opcoes = {}) {
  return blocos.formato === 'paisagem'
    ? desenharPaisagemImagemEscala(ctx, blocos, opcoes)
    : desenharRetratoImagemEscala(ctx, blocos, opcoes);
}

function larguraImagemEscala(blocos) {
  return blocos.formato === 'paisagem' ? LARGURA_PAISAGEM_IMAGEM_ESCALA : LARGURA_RETRATO_IMAGEM_ESCALA;
}

function nomeArquivoImagemEscala(blocos) {
  const partes = ['escala', blocos.tipo || 'mes', blocos.mes || ''];
  if (blocos.semana) partes.push('semana', blocos.semana);
  partes.push(blocos.formato || 'retrato');
  return partes.filter(Boolean).join('-') + '.png';
}

function carregarImagemEscala(url) {
  return new Promise((ok) => {
    const img = new Image();
    img.onload = () => ok(img);
    img.onerror = () => ok(null);
    img.src = url;
  });
}

/** Monta o canvas na largura do formato e na altura do conteúdo, no fator da qualidade. */
async function gerarImagemEscala(blocos) {
  // As fontes da página precisam estar disponíveis antes de medir o texto.
  try {
    await Promise.all([document.fonts.load(fonteImagemEscala(700, 38)), document.fonts.load(fonteImagemEscala(400, 22))]);
  } catch (_) { /* segue com a fonte de reserva */ }
  const largura = larguraImagemEscala(blocos);
  const logo = await carregarImagemEscala('/logo.png');
  // Medir no tamanho lógico: o fator não pode estourar o limite de dimensão do canvas.
  const medida = document.createElement('canvas');
  medida.width = largura;
  medida.height = 20000;
  const alturaLogica = desenharImagemEscala(medida.getContext('2d'), blocos, { medir: true, logo });
  const fator = fatorImagemEscala(blocos, alturaLogica);
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(largura * fator);
  canvas.height = Math.round(Math.max(alturaLogica, 600) * fator);
  const ctx = canvas.getContext('2d');
  ctx.setTransform(fator, 0, 0, fator, 0, 0);
  desenharImagemEscala(ctx, blocos, { logo });
  return canvas;
}

function blobImagemEscala(canvas) {
  return new Promise((ok, falha) => {
    canvas.toBlob((b) => (b ? ok(b) : falha(new Error('Não foi possível gerar a imagem.'))), 'image/png');
  });
}

// ---------- Janela de prévia (só no navegador) ----------

const imagemEscalaAtual = { canvas: null, blob: null, nome: '' };
let qualidadePreferidaImagemEscala = 'alta'; // Alta (2×) é o padrão
let gerandoImagemEscala = false;

function podeCompartilharImagemEscala(blob, nome) {
  try {
    return typeof navigator !== 'undefined' && !!navigator.canShare && !!navigator.share &&
      navigator.canShare({ files: [new File([blob], nome, { type: 'image/png' })] });
  } catch (_) { return false; }
}

/** Controles do diálogo: formato (paisagem/retrato) e período (todas as semanas ou uma). */
function controlesImagemEscala({ semanas, escolhido, aoMudar }) {
  const formatos = el('div', { class: 'formatos-escala imagem-escala-formatos', role: 'radiogroup', 'aria-label': 'Formato da imagem' },
    ...[['paisagem', 'Paisagem · quadro do mês', 'Tabela com funções e músicas lado a lado, como o PDF.'],
      ['retrato', 'Retrato · cartões por culto', 'Mais espaço para nomes, músicas e observações.']]
      .map(([valor, titulo, detalhe]) => {
        const b = el('button', { type: 'button', 'data-formato': valor, 'aria-pressed': String(escolhido.formato === valor),
          onclick: () => { escolhido.formato = valor; pintarFormatos(); aoMudar(); } },
          el('strong', {}, titulo), el('span', {}, detalhe));
        return b;
      }));
  const pintarFormatos = () => {
    for (const b of formatos.querySelectorAll('[data-formato]')) b.setAttribute('aria-pressed', String(b.dataset.formato === escolhido.formato));
  };

  const qualidades = el('div', { class: 'imagem-escala-qualidades', role: 'radiogroup', 'aria-label': 'Qualidade da imagem' },
    ...[['padrao', 'Padrão', '1×'], ['alta', 'Alta', '2×'], ['maxima', 'Máxima', '3×']]
      .map(([valor, nome, rotulo]) => el('button', {
        type: 'button', 'data-qualidade': valor, 'aria-pressed': String(escolhido.qualidade === valor),
        onclick: () => {
          escolhido.qualidade = valor;
          qualidadePreferidaImagemEscala = valor;
          pintarQualidades();
          aoMudar();
        },
      }, el('strong', {}, nome), el('span', {}, rotulo))));
  const pintarQualidades = () => {
    for (const b of qualidades.querySelectorAll('[data-qualidade]')) b.setAttribute('aria-pressed', String(b.dataset.qualidade === escolhido.qualidade));
  };

  const partes = [
    el('div', { class: 'campo' }, el('label', {}, 'Formato'), formatos),
    el('div', { class: 'campo' }, el('label', {}, 'Qualidade'), qualidades,
      el('p', { class: 'dica' }, 'Alta (2×) já fica nítida no celular; Máxima (3×) vale para imprimir ou enviar como documento.')),
  ];
  if (semanas.length > 1) {
    const select = el('select', { id: 'imagem-escala-semana' },
      new Option('Todas as semanas', ''),
      ...semanas.map((s) => new Option('Semana de ' + s.rotulo, s.chave)));
    select.value = escolhido.semana;
    select.addEventListener('change', () => { escolhido.semana = select.value; aoMudar(); });
    partes.push(el('div', { class: 'campo' }, el('label', { for: 'imagem-escala-semana' }, 'Período'), select,
      el('p', { class: 'dica' }, 'Uma semana mostra só os cultos dela; todas mostra o mês inteiro.')));
  }
  return el('div', { class: 'imagem-escala-escolhas' }, ...partes);
}

/**
 * Abre a prévia. `blocosPara(formato, semana, qualidade)` devolve o conteúdo já montado.
 */
async function abrirImagemEscala({ semanas = [], formato = 'retrato', semana = '', qualidade = '', blocosPara }) {
  const dlg = $('dlg-imagem-escala');
  if (!dlg || dlg.open || gerandoImagemEscala) return; // clique duplo não abre duas janelas
  const controles = $('imagem-escala-controles');
  const previa = $('imagem-escala-previa');
  const resultado = $('imagem-escala-resultado');
  const compartilhar = $('imagem-escala-compartilhar');
  const escolhido = { formato, semana, qualidade: FATORES_IMAGEM_ESCALA[qualidade] ? qualidade : qualidadePreferidaImagemEscala };
  let versao = 0;

  async function atualizar() {
    const minha = ++versao;
    const baixar = $('imagem-escala-baixar');
    resultado.textContent = '';
    Object.assign(imagemEscalaAtual, { canvas: null, blob: null, nome: '' });
    if (baixar) baixar.disabled = true;
    if (compartilhar) compartilhar.hidden = true;
    previa.replaceChildren(el('p', { class: 'dica' }, 'Gerando a imagem…'));
    try {
      const blocos = blocosPara(escolhido.formato, escolhido.semana, escolhido.qualidade);
      if (!blocos.cultos.length) {
        previa.replaceChildren(el('p', { class: 'dica' }, 'Nenhuma pessoa escalada neste período.'));
        mensagem(resultado, 'Nenhuma pessoa escalada neste período.', false);
        return;
      }
      const canvas = await gerarImagemEscala(blocos);
      if (minha !== versao) return; // trocou de opção enquanto desenhava
      const blob = await blobImagemEscala(canvas);
      if (minha !== versao) return;
      Object.assign(imagemEscalaAtual, { canvas, blob, nome: nomeArquivoImagemEscala(blocos) });
      previa.replaceChildren(canvas);
      if (baixar) baixar.disabled = false;
      if (compartilhar) compartilhar.hidden = !podeCompartilharImagemEscala(blob, imagemEscalaAtual.nome);
    } catch (err) {
      if (minha !== versao) return;
      previa.replaceChildren();
      mensagem(resultado, err.message, false);
    }
  }

  gerandoImagemEscala = true;
  try {
    controles.replaceChildren(controlesImagemEscala({ semanas, escolhido, aoMudar: atualizar }));
    dlg.showModal();
    await atualizar();
    $('imagem-escala-baixar')?.focus();
  } catch (err) {
    dlg.close();
    throw err;
  } finally {
    gerandoImagemEscala = false;
  }
}

function baixarImagemEscalaAtual() {
  if (!imagemEscalaAtual.blob) return;
  const url = URL.createObjectURL(imagemEscalaAtual.blob);
  const a = el('a', { href: url, download: imagemEscalaAtual.nome });
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 30000);
  mensagem($('imagem-escala-resultado'), 'Imagem baixada. Anexe no WhatsApp.', true);
}

async function compartilharImagemEscalaAtual() {
  if (!imagemEscalaAtual.blob) return;
  const resultado = $('imagem-escala-resultado');
  try {
    await navigator.share({
      files: [new File([imagemEscalaAtual.blob], imagemEscalaAtual.nome, { type: 'image/png' })],
      title: 'Escala do mês',
    });
    mensagem(resultado, 'Imagem enviada para o compartilhamento do aparelho.', true);
  } catch (err) {
    if (err?.name === 'AbortError') return; // a pessoa cancelou: nada a avisar
    mensagem(resultado, 'Não foi possível compartilhar. Use "Baixar imagem" e anexe no WhatsApp.', false);
  }
}

if (typeof document !== 'undefined' && typeof $ === 'function') {
  $('imagem-escala-baixar')?.addEventListener('click', baixarImagemEscalaAtual);
  $('imagem-escala-compartilhar')?.addEventListener('click', compartilharImagemEscalaAtual);
  $('imagem-escala-fechar')?.addEventListener('click', () => $('dlg-imagem-escala').close());
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = {
    cultosDaImagemEscala, linhaMusicaEscala, montarImagemEscala, quebrarTextoEscala, nomeArquivoImagemEscala, primeiroNomeImagemEscala,
    colunasImagemEscala, notaExtensaImagemEscala, notaResumoImagemEscala, larguraImagemEscala,
    escalaImagemEscala, fatorImagemEscala,
    LARGURA_RETRATO_IMAGEM_ESCALA, LARGURA_PAISAGEM_IMAGEM_ESCALA,
  };
}
