'use strict';
// Imagem da escala do mês para o grupo do WhatsApp: desenhada no próprio navegador (canvas),
// com os dados da aba aberta. Não passa pelo servidor e não inclui observação interna.

const LARGURA_IMAGEM_ESCALA = 1080;
const FONTE_IMAGEM_ESCALA = 'Inter, "Segoe UI", system-ui, -apple-system, Arial, sans-serif';
const fonteImagemEscala = (peso, px) => `${peso} ${px}px ${FONTE_IMAGEM_ESCALA}`;

/** Só cultos com pelo menos uma pessoa na aba pedida (mesma regra do PDF). */
function cultosDaImagemEscala(cultos, tipo) {
  return (cultos || []).filter((c) => (c?.funcoes?.[tipo] || []).some((f) => (c[tipo]?.[f] || []).length > 0));
}

/** "Santo (G · 1ª nota D)": o mesmo texto curto que a banda lê no PDF. */
function linhaMusicaEscala(m) {
  const extra = [m?.tom || '', m?.primeiraNota ? '1ª nota ' + m.primeiraNota : ''].filter(Boolean).join(' · ');
  return extra ? `${m.titulo} (${extra})` : String(m?.titulo || '');
}

/** Conteúdo da imagem em blocos de texto: sem HTML, sem dado interno e sem culto vazio. */
function montarImagemEscala({ titulo, subtitulo, tipo, mes, cultos, rodape }) {
  const lista = cultosDaImagemEscala(cultos, tipo).map((c) => ({
    data: `${c.rotulo} · ${c.horaTexto}`,
    nome: c.nome || '',
    tema: tipo === 'pastoral' ? (c.tema || '') : '',
    ceia: !!c.ceia,
    funcoes: (c.funcoes?.[tipo] || [])
      .map((f) => ({ nome: f, pessoas: (c[tipo]?.[f] || []).map((p) => p.nome) }))
      .filter((f) => f.pessoas.length),
    musicas: tipo === 'louvor' ? (c.musicas || []).map(linhaMusicaEscala) : [],
    observacao: (c.observacoes || {})[tipo] || '',
  }));
  return { titulo: String(titulo || ''), subtitulo: String(subtitulo || ''), tipo, mes, rodape: String(rodape || ''), cultos: lista };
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

/** Mede e prepara uma vez; desenhar e medir usam exatamente as mesmas alturas. */
function layoutCultoImagemEscala(ctx, culto, largura) {
  ctx.font = fonteImagemEscala(500, 23);
  const linhasNome = culto.nome ? quebrarTextoEscala(ctx, culto.nome, largura - 48) : [];
  ctx.font = fonteImagemEscala(400, 22);
  const funcoes = culto.funcoes.map((f) => ({
    nome: f.nome,
    linhas: quebrarTextoEscala(ctx, f.pessoas.join(', '), largura - 48 - 210),
  }));
  ctx.font = fonteImagemEscala(400, 20);
  const observacao = culto.observacao ? quebrarTextoEscala(ctx, culto.observacao, largura - 48) : [];
  let altura = 22 + 38 + 8 + 20; // topo, data, respiro e rodapé
  altura += linhasNome.length * 30;
  for (const f of funcoes) altura += f.linhas.length * 29 + 7;
  if (culto.musicas.length) altura += 6 + culto.musicas.length * 29;
  if (observacao.length) altura += 8 + observacao.length * 27;
  return { linhasNome, funcoes, observacao, altura };
}

/** Desenha (ou só mede, com medir=true) e devolve a altura total em pixels. */
function desenharImagemEscala(ctx, blocos, { medir = false, logo = null, qr = null } = {}) {
  const margem = 56;
  const largura = LARGURA_IMAGEM_ESCALA - margem * 2;
  const cor = { fundo: '#f7f5f0', cartao: '#ffffff', borda: '#e4e0d6', texto: '#2e2d2a', suave: '#5f5c55', primaria: '#1f5f5b' };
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
    ctx.fillRect(0, 0, LARGURA_IMAGEM_ESCALA, ctx.canvas.height);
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
        escrever((i === 0 ? 'Observação: ' : '') + linha, margem + 24, cy, { px: 20, cor: cor.suave });
        cy += 27;
      });
    }
    y += layout.altura + 18;
  }

  // Rodapé: onde cada um vê a escala no celular (o QR só entra se a imagem carregar).
  const alturaRodape = qr?.naturalWidth ? 132 : 64;
  y += 18;
  const textoRodapeX = margem + 24;
  escrever('Acompanhe sua escala em', textoRodapeX, y + (qr?.naturalWidth ? 26 : 6), { px: 20, cor: cor.suave });
  escrever(blocos.rodape || '', textoRodapeX, y + (qr?.naturalWidth ? 54 : 32), { peso: 600, px: 21, cor: cor.primaria });
  if (qr?.naturalWidth) {
    const lado = alturaRodape;
    const x = margem + largura - lado;
    if (!medir) {
      ctx.beginPath();
      ctx.roundRect(x, y, lado, lado, 14);
      ctx.fillStyle = cor.cartao;
      ctx.fill();
      ctx.strokeStyle = cor.borda;
      ctx.lineWidth = 2;
      ctx.stroke();
      const dentro = lado - 20;
      ctx.drawImage(qr, x + 10, y + 10, dentro, dentro);
    }
  }
  y += alturaRodape + margem;
  return Math.ceil(y);
}

function nomeArquivoImagemEscala(blocos) {
  return `escala-${blocos.tipo || 'mes'}-${blocos.mes || ''}.png`.replace(/-\.png$/, '.png');
}

function carregarImagemEscala(url) {
  return new Promise((ok) => {
    const img = new Image();
    img.onload = () => ok(img);
    img.onerror = () => ok(null);
    img.src = url;
  });
}

/** Monta o canvas na largura fixa de 1080 px e a altura do conteúdo. */
async function gerarImagemEscala(blocos) {
  // As fontes da página precisam estar disponíveis antes de medir o texto.
  try {
    await Promise.all([document.fonts.load(fonteImagemEscala(700, 38)), document.fonts.load(fonteImagemEscala(400, 22))]);
  } catch (_) { /* segue com a fonte de reserva */ }
  const [logo, qr] = await Promise.all([carregarImagemEscala('/logo.png'), carregarImagemEscala('/qr-minha-escala.png')]);
  const canvas = document.createElement('canvas');
  canvas.width = LARGURA_IMAGEM_ESCALA;
  canvas.height = 20000;
  const ctx = canvas.getContext('2d');
  const altura = desenharImagemEscala(ctx, blocos, { medir: true, logo, qr });
  canvas.height = Math.min(Math.max(altura, 600), 20000);
  desenharImagemEscala(canvas.getContext('2d'), blocos, { logo, qr });
  return canvas;
}

function blobImagemEscala(canvas) {
  return new Promise((ok, falha) => {
    canvas.toBlob((b) => (b ? ok(b) : falha(new Error('Não foi possível gerar a imagem.'))), 'image/png');
  });
}

// ---------- Janela de prévia (só no navegador) ----------

const imagemEscalaAtual = { canvas: null, blob: null, nome: '' };
let gerandoImagemEscala = false;

function podeCompartilharImagemEscala(blob, nome) {
  try {
    return typeof navigator !== 'undefined' && !!navigator.canShare && !!navigator.share &&
      navigator.canShare({ files: [new File([blob], nome, { type: 'image/png' })] });
  } catch (_) { return false; }
}

async function abrirImagemEscala(blocos) {
  const dlg = $('dlg-imagem-escala');
  if (!dlg || dlg.open || gerandoImagemEscala) return; // clique duplo não abre duas janelas
  const previa = $('imagem-escala-previa');
  const resultado = $('imagem-escala-resultado');
  const compartilhar = $('imagem-escala-compartilhar');
  gerandoImagemEscala = true;
  resultado.textContent = '';
  previa.replaceChildren(el('p', { class: 'dica' }, 'Gerando a imagem…'));
  dlg.showModal();
  try {
    const canvas = await gerarImagemEscala(blocos);
    const blob = await blobImagemEscala(canvas);
    Object.assign(imagemEscalaAtual, { canvas, blob, nome: nomeArquivoImagemEscala(blocos) });
    previa.replaceChildren(canvas);
    if (compartilhar) compartilhar.hidden = !podeCompartilharImagemEscala(blob, imagemEscalaAtual.nome);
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
  module.exports = { cultosDaImagemEscala, linhaMusicaEscala, montarImagemEscala, quebrarTextoEscala, nomeArquivoImagemEscala, LARGURA_IMAGEM_ESCALA };
}
