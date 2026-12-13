'use strict';

// Aba "Momentos" do painel: fotos e vídeos dos eventos, que aparecem como bolinhas
// (estilo stories) no topo da página inicial. Feita para funcionar bem no celular.

const MOMENTOS_DIAS_NA_FAIXA = 30;
const MOMENTOS_VIDEO_SEGUNDOS = 60;

let momentosLista = [];
let momentoAberto = null;
let momentosEnviando = false;

const momentoHoje = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

/** "2026-12-13" → "13/12/2026" (ou "13/12" com curta). */
function momentoData(iso, curta = false) {
  const [a, m, d] = String(iso || '').split('-');
  return curta ? `${d}/${m}` : `${d}/${m}/${a}`;
}

/** Último dia em que o momento fica na faixa da página inicial. */
function momentoFimDaFaixa(iso) {
  const [a, m, d] = iso.split('-').map(Number);
  const fim = new Date(a, m - 1, d + MOMENTOS_DIAS_NA_FAIXA);
  return `${String(fim.getDate()).padStart(2, '0')}/${String(fim.getMonth() + 1).padStart(2, '0')}`;
}

/** Situação do momento, em palavras, para a lista e para o detalhe. */
function momentoSituacao(m) {
  if (!m.midias.length) return { texto: 'Sem fotos ainda', classe: '' };
  if (m.ativo === false) return { texto: 'Oculto da página inicial', classe: 'oculto' };
  if (m.naFaixa) return { texto: 'Na página inicial até ' + momentoFimDaFaixa(m.data), classe: 'no-ar' };
  if (m.data > momentoHoje()) return { texto: 'Aparece no dia ' + momentoData(m.data, true), classe: '' };
  return { texto: 'Arquivado (mais de ' + MOMENTOS_DIAS_NA_FAIXA + ' dias)', classe: '' };
}

/** Imagem que representa a mídia: miniatura da foto ou capa do vídeo. */
const momentoImagem = (x) => x.urlMiniatura || x.urlCapa || null;

async function carregarMomentos() {
  momentosLista = await api('GET', '/api/momentos');
  if (momentoAberto) {
    const atual = momentosLista.find((m) => m.id === momentoAberto);
    if (atual) return mostrarMomento(atual);
    momentoAberto = null;
  }
  $('mo-detalhe').hidden = true;
  $('mo-tela-lista').hidden = false;
  $('mo-lista').replaceChildren(...(momentosLista.length
    ? momentosLista.map(cartaoMomento)
    : [el('p', { class: 'vazio' }, 'Nenhum momento ainda. Use "Novo momento" no dia do evento.')]));
}

function cartaoMomento(m) {
  const capa = m.midias.map(momentoImagem).find(Boolean);
  const fotos = m.midias.filter((x) => x.tipo === 'foto').length, videos = m.midias.length - fotos;
  const partes = [fotos && `${fotos} ${fotos === 1 ? 'foto' : 'fotos'}`, videos && `${videos} ${videos === 1 ? 'vídeo' : 'vídeos'}`].filter(Boolean);
  const s = momentoSituacao(m);
  return el('button', { type: 'button', class: 'mo-cartao' + (m.ativo === false ? ' oculto' : ''), onclick: () => abrirMomento(m.id) },
    el('span', { class: 'mo-anel ' + s.classe }, capa ? el('img', { src: capa, alt: '', loading: 'lazy' }) : el('span', { class: 'mo-sem-capa' })),
    el('span', { class: 'mo-cartao-texto' },
      el('strong', {}, m.titulo),
      el('span', { class: 'dica' }, momentoData(m.data) + (partes.length ? ' · ' + partes.join(' · ') : '')),
      el('span', { class: 'mo-situacao ' + s.classe }, s.texto)));
}

function abrirMomento(id) {
  momentoAberto = id;
  const m = momentosLista.find((x) => x.id === id);
  if (m) mostrarMomento(m);
}

function voltarMomentos() {
  if (momentosEnviando && !confirm('Ainda há arquivos sendo enviados. Sair mesmo assim?')) return;
  momentoAberto = null;
  carregarMomentos();
}

function mostrarMomento(m) {
  $('mo-tela-lista').hidden = true;
  const detalhe = $('mo-detalhe');
  detalhe.hidden = false;
  const resultado = el('p', { id: 'mo-resultado-detalhe', role: 'status' });
  const s = momentoSituacao(m);

  const salvarCampo = (campo, input) => async () => {
    const valor = input.value.trim();
    if (valor === m[campo]) return;
    try {
      await api('PUT', '/api/momentos/' + m.id, { [campo]: valor });
      mensagem(resultado, campo === 'titulo' ? 'Nome salvo.' : 'Data salva.');
      await carregarMomentos();
    } catch (err) {
      input.value = m[campo];
      mensagem(resultado, err.message, false);
    }
  };
  const titulo = el('input', { id: 'mo-titulo', type: 'text', value: m.titulo, maxlength: 60, required: true });
  titulo.addEventListener('change', salvarCampo('titulo', titulo));
  titulo.addEventListener('keydown', (e) => e.key === 'Enter' && titulo.blur());
  const data = el('input', { id: 'mo-data', type: 'date', value: m.data, required: true });
  data.addEventListener('change', salvarCampo('data', data));

  // Três jeitos de enviar: câmera (foto), câmera (vídeo) e galeria do aparelho.
  const entrada = (props) => {
    const input = el('input', { type: 'file', class: 'escondido', ...props });
    input.addEventListener('change', (e) => {
      const arquivos = [...e.target.files];
      e.target.value = '';
      if (arquivos.length) enviarMidias(m.id, arquivos);
    });
    return input;
  };
  const camFoto = entrada({ accept: 'image/*', capture: 'environment' });
  const camVideo = entrada({ accept: 'video/*', capture: 'environment' });
  const galeria = entrada({ accept: 'image/jpeg,image/png,video/mp4,video/quicktime,video/webm', multiple: true });

  detalhe.replaceChildren(
    el('div', { class: 'barra' },
      botao('← Momentos', voltarMomentos),
      el('span', { class: 'espaco' }),
      botao(m.ativo === false ? 'Mostrar na página inicial' : 'Ocultar da página inicial', async () => {
        try {
          await api('PUT', '/api/momentos/' + m.id, { ativo: m.ativo === false });
          await carregarMomentos();
        } catch (err) { mensagem(resultado, err.message, false); }
      }),
      botao('Excluir momento', async () => {
        if (!confirm(`Excluir "${m.titulo}" com ${m.midias.length} ${m.midias.length === 1 ? 'arquivo' : 'arquivos'}? Não dá para desfazer.`)) return;
        try {
          await api('DELETE', '/api/momentos/' + m.id);
          momentoAberto = null;
          await carregarMomentos();
        } catch (err) { mensagem(resultado, err.message, false); }
      }, 'perigo pequeno')),
    el('div', { class: 'mo-campos' },
      el('label', { for: 'mo-titulo' }, 'Nome do evento', titulo),
      el('label', { for: 'mo-data' }, 'Data', data)),
    el('p', { class: 'mo-situacao ' + s.classe }, s.texto),
    el('div', { class: 'mo-enviar' },
      el('button', { type: 'button', class: 'botao secundario', onclick: () => camFoto.click() }, 'Tirar foto'),
      el('button', { type: 'button', class: 'botao secundario', onclick: () => camVideo.click() }, 'Gravar vídeo'),
      el('button', { type: 'button', class: 'botao', onclick: () => galeria.click() }, 'Escolher da galeria'),
      camFoto, camVideo, galeria),
    el('p', { class: 'dica' }, `Fotos JPG ou PNG. Vídeos MP4 de até ${MOMENTOS_VIDEO_SEGUNDOS} segundos (no iPhone, use Ajustes › Câmera › Formatos › Mais compatível).`),
    el('div', { id: 'mo-progresso', class: 'mo-progresso', hidden: true },
      el('span', { id: 'mo-progresso-texto' }),
      el('progress', { id: 'mo-progresso-barra', max: 1, value: 0 })),
    resultado,
    el('div', { class: 'mo-midias' }, m.midias.length
      ? m.midias.map((x, i) => itemMidia(m, x, i, resultado))
      : el('p', { class: 'vazio' }, 'Nenhuma foto ou vídeo ainda.')));
}

function itemMidia(m, x, i, resultado) {
  const imagem = momentoImagem(x);
  const legenda = el('input', { type: 'text', value: x.legenda || '', maxlength: 140, placeholder: 'Legenda (opcional)',
    'aria-label': 'Legenda ' + (i + 1) });
  legenda.addEventListener('change', async () => {
    try {
      await api('PUT', `/api/momentos/${m.id}/midias/${x.id}`, { legenda: legenda.value.trim() });
      x.legenda = legenda.value.trim();
      mensagem(resultado, 'Legenda salva.');
    } catch (err) {
      legenda.value = x.legenda || '';
      mensagem(resultado, err.message, false);
    }
  });
  legenda.addEventListener('keydown', (e) => e.key === 'Enter' && legenda.blur());
  const mover = (delta) => async () => {
    const ids = m.midias.map((y) => y.id);
    const j = i + delta;
    [ids[i], ids[j]] = [ids[j], ids[i]];
    await api('PUT', `/api/momentos/${m.id}/ordem`, ids);
    await carregarMomentos();
  };
  const antes = botao('↑', mover(-1)), depois = botao('↓', mover(1));
  antes.setAttribute('aria-label', `Mover ${i + 1} para antes`);
  depois.setAttribute('aria-label', `Mover ${i + 1} para depois`);
  antes.disabled = i === 0;
  depois.disabled = i === m.midias.length - 1;
  const rotulo = x.tipo === 'video' ? 'Vídeo' + (x.duracao ? ` · ${Math.round(x.duracao)} s` : '') : 'Foto';
  return el('article', { class: 'mo-midia' },
    el('a', { href: x.url, target: '_blank', rel: 'noopener', class: 'mo-midia-img', 'aria-label': `Abrir ${x.tipo === 'video' ? 'vídeo' : 'foto'} ${i + 1}` },
      imagem ? el('img', { src: imagem, alt: '', loading: 'lazy' }) : el('span', { class: 'mo-sem-capa' }),
      x.tipo === 'video' ? el('span', { class: 'mo-play', 'aria-hidden': 'true' }, '▶') : null),
    el('div', { class: 'mo-midia-corpo' },
      el('span', { class: 'dica' }, `${i + 1}. ${rotulo}`),
      legenda,
      el('div', { class: 'acoes' }, antes, depois,
        botao('Excluir', async () => {
          if (!confirm('Excluir este arquivo do momento?')) return;
          try {
            await api('DELETE', `/api/momentos/${m.id}/midias/${x.id}`);
            await carregarMomentos();
          } catch (err) { mensagem(resultado, err.message, false); }
        }, 'perigo pequeno'))));
}

/** Envia com barra de progresso (o fetch não informa o progresso do envio). */
function enviarComProgresso(url, arquivo, aoProgresso) {
  return new Promise((resolver, rejeitar) => {
    const x = new XMLHttpRequest();
    x.open('POST', url);
    x.setRequestHeader('Authorization', 'Bearer ' + token);
    if (arquivo.type) x.setRequestHeader('Content-Type', arquivo.type);
    x.upload.addEventListener('progress', (e) => e.lengthComputable && aoProgresso(e.loaded / e.total));
    x.addEventListener('load', () => {
      let j = {};
      try { j = JSON.parse(x.responseText); } catch (_) { /* resposta sem JSON */ }
      if (x.status === 401) { sair(); rejeitar(new Error('Sessão expirada. Entre novamente.')); return; }
      if (x.status >= 200 && x.status < 300) resolver(j);
      else rejeitar(new Error(j.erro || (x.status === 413 ? 'Arquivo grande demais.' : 'Erro ' + x.status)));
    });
    x.addEventListener('error', () => rejeitar(new Error('Falha de conexão. Confira a internet e tente de novo.')));
    x.send(arquivo);
  });
}

/** Duração e um quadro do vídeo (para a capa), lidos no próprio aparelho. Sem suporte: nulls. */
function lerVideo(arquivo) {
  return new Promise((resolver) => {
    const url = URL.createObjectURL(arquivo);
    const video = document.createElement('video');
    video.muted = true;
    video.playsInline = true;
    video.preload = 'auto';
    let duracao = null;
    const fim = (capa) => { URL.revokeObjectURL(url); resolver({ duracao, capa }); };
    const tempo = setTimeout(() => fim(null), 15000);
    video.addEventListener('error', () => { clearTimeout(tempo); fim(null); });
    video.addEventListener('loadedmetadata', () => {
      duracao = Number.isFinite(video.duration) ? video.duration : null;
      video.currentTime = Math.min(0.5, (duracao || 1) / 2);
    });
    video.addEventListener('seeked', () => {
      clearTimeout(tempo);
      const escala = Math.min(1, 1080 / Math.max(video.videoWidth, 1));
      const largura = Math.round(video.videoWidth * escala), altura = Math.round(video.videoHeight * escala);
      if (!largura || !altura) return fim(null);
      const tela = document.createElement('canvas');
      tela.width = largura;
      tela.height = altura;
      try {
        tela.getContext('2d').drawImage(video, 0, 0, largura, altura);
        tela.toBlob((b) => fim(b), 'image/jpeg', 0.85);
      } catch (_) { fim(null); }
    }, { once: true });
    video.src = url;
  });
}

async function enviarMidias(id, arquivos) {
  const resultado = $('mo-resultado-detalhe');
  const caixa = $('mo-progresso'), texto = $('mo-progresso-texto'), barra = $('mo-progresso-barra');
  momentosEnviando = true;
  caixa.hidden = false;
  const erros = [];
  let enviados = 0;
  for (let i = 0; i < arquivos.length; i++) {
    const a = arquivos[i];
    const nome = arquivos.length > 1 ? `Enviando ${i + 1} de ${arquivos.length}` : 'Enviando';
    texto.textContent = nome + '…';
    barra.value = 0;
    try {
      const video = a.type.startsWith('video/');
      let info = { duracao: null, capa: null };
      if (video) {
        texto.textContent = nome + ' (preparando o vídeo)…';
        info = await lerVideo(a);
        if (info.duracao && info.duracao > MOMENTOS_VIDEO_SEGUNDOS + 0.5) {
          throw new Error(`vídeo de ${Math.round(info.duracao)} s. O limite é ${MOMENTOS_VIDEO_SEGUNDOS} s: corte no celular e envie de novo.`);
        }
        texto.textContent = nome + '…';
      }
      const url = `/api/momentos/${id}/midias` + (info.duracao ? '?duracao=' + info.duracao.toFixed(1) : '');
      const midia = await enviarComProgresso(url, a, (p) => { barra.value = p; });
      if (video && info.capa) {
        await api('PUT', `/api/momentos/${id}/midias/${midia.id}/capa`, info.capa, { bruto: true, tipo: 'image/jpeg' }).catch(() => {});
      }
      enviados++;
    } catch (err) {
      erros.push(`${a.name}: ${err.message}`);
    }
  }
  momentosEnviando = false;
  caixa.hidden = true;
  await carregarMomentos();
  const r = $('mo-resultado-detalhe') || resultado;
  if (erros.length) mensagem(r, (enviados ? `${enviados} enviado(s). ` : '') + 'Não foi possível enviar ' + erros.join(' · '), false);
  else mensagem(r, enviados === 1 ? 'Arquivo enviado.' : `${enviados} arquivos enviados.`);
}

// "Novo momento": nome e data (hoje, por padrão). Já abre o momento para enviar as fotos.
$('mo-novo').addEventListener('click', () => {
  $('mo-form-novo').hidden = false;
  $('mo-novo-titulo').value = '';
  $('mo-novo-data').value = momentoHoje();
  $('mo-novo-titulo').focus();
});
$('mo-novo-cancelar').addEventListener('click', () => { $('mo-form-novo').hidden = true; });
$('mo-form-novo').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    const m = await api('POST', '/api/momentos', { titulo: $('mo-novo-titulo').value.trim(), data: $('mo-novo-data').value });
    $('mo-form-novo').hidden = true;
    momentoAberto = m.id;
    await carregarMomentos();
  } catch (err) {
    mensagem($('mo-resultado'), err.message, false);
  }
});

window.addEventListener('beforeunload', (e) => {
  if (momentosEnviando) e.preventDefault();
});
