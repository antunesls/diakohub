'use strict';

// Momentos na página inicial: faixa de bolinhas (estilo stories) e visualizador em tela cheia.
// Fotos passam em 5 s; vídeos tocam até o fim. Toque à direita avança, à esquerda volta,
// segurar pausa. "Já visto" fica só neste aparelho (localStorage).

(function () {
  const CHAVE_VISTOS = 'diako_momentos_vistos';
  const TEMPO_FOTO = 5000;
  const MESES = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

  // ---------- Regras (sem DOM; testadas em test/momentos_inicio_test.js) ----------

  /** { id: quantidade de mídias já vistas } guardado no aparelho. */
  function lerVistos(armazenamento) {
    try {
      const v = JSON.parse(armazenamento.getItem(CHAVE_VISTOS) || '{}');
      return v && typeof v === 'object' && !Array.isArray(v) ? v : {};
    } catch (_) {
      return {};
    }
  }

  /** Marca que a mídia [indice] de [m] foi vista; guarda só os momentos que ainda existem. */
  function marcarVisto(armazenamento, vistos, m, indice, idsAtuais) {
    vistos[m.id] = Math.max(vistos[m.id] || 0, indice + 1);
    const limpo = {};
    for (const id of idsAtuais) if (vistos[id]) limpo[id] = vistos[id];
    try { armazenamento.setItem(CHAVE_VISTOS, JSON.stringify(limpo)); } catch (_) { /* modo privado */ }
    return limpo;
  }

  const foiVisto = (m, vistos) => (vistos[m.id] || 0) >= m.midias.length;

  /** Abre na primeira mídia ainda não vista (ou no começo, se já viu tudo). */
  const indiceInicial = (m, vistos) => (foiVisto(m, vistos) ? 0 : Math.min(vistos[m.id] || 0, m.midias.length - 1));

  /** "2026-11-30" → "30 nov"; o dia de hoje vira "hoje" e o de ontem, "ontem". */
  function rotuloData(iso, hoje = new Date()) {
    const [a, mes, d] = String(iso).split('-').map(Number);
    const data = new Date(a, mes - 1, d);
    const zero = new Date(hoje.getFullYear(), hoje.getMonth(), hoje.getDate());
    const dias = Math.round((zero - data) / 86400000);
    if (dias === 0) return 'hoje';
    if (dias === 1) return 'ontem';
    return `${d} ${MESES[mes - 1]}`;
  }

  const capaDo = (m) => (m.midias.find((x) => x.miniatura || x.capa) || {});

  // ---------- Página ----------

  function cria(tag, props = {}, ...filhos) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(props)) {
      if (v === undefined || v === null || v === false) continue;
      if (k === 'class') e.className = v;
      else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
      else e.setAttribute(k, v === true ? '' : v);
    }
    for (const f of filhos.flat()) if (f !== null && f !== undefined && f !== false) e.append(f);
    return e;
  }

  function icone(caminho) {
    const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    s.setAttribute('viewBox', '0 0 24 24');
    s.setAttribute('aria-hidden', 'true');
    s.innerHTML = caminho; // ícone fixo deste arquivo, nunca conteúdo do painel
    return s;
  }
  const ICONES = {
    fechar: '<path d="M6 6l12 12M18 6L6 18" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/>',
    pausar: '<rect x="6" y="5" width="4" height="14" rx="1" fill="currentColor"/><rect x="14" y="5" width="4" height="14" rx="1" fill="currentColor"/>',
    tocar: '<path d="M8 5v14l11-7z" fill="currentColor"/>',
    som: '<path d="M4 9v6h4l5 4V5L8 9z" fill="currentColor"/><path d="M16 9a4 4 0 010 6M18.5 6.5a8 8 0 010 11" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    mudo: '<path d="M4 9v6h4l5 4V5L8 9z" fill="currentColor"/><path d="M17 9l5 6M22 9l-5 6" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    compartilhar: '<path d="M4 12v7h16v-7M12 3v12M7 8l5-5 5 5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>',
  };

  let lista = [];
  let vistos = {};
  let faixa = null;
  let visor = null;
  // Estado do visualizador.
  let atual = { m: -1, i: 0 };
  let pausado = false;
  let segurou = false;
  let timerSegurar = 0;
  let inicioFoto = 0;
  let decorridoFoto = 0;
  let quadro = 0;
  let semSom = false;
  let rolagemAnterior = '';

  function montar(momentos, alvo) {
    faixa = alvo;
    lista = (momentos || []).filter((m) => m.midias && m.midias.length);
    vistos = lerVistos(localStorage);
    desenharFaixa();
    const pedido = new URLSearchParams(location.search).get('momento');
    if (pedido) {
      const k = lista.findIndex((m) => m.id === pedido);
      // Link compartilhado: a página fica em "/" e o visualizador abre por cima.
      history.replaceState(null, '', location.pathname);
      if (k >= 0) abrir(k);
    }
  }

  function desenharFaixa() {
    if (!faixa) return;
    faixa.hidden = !lista.length;
    if (!lista.length) return faixa.replaceChildren();
    faixa.replaceChildren(cria('div', { class: 'mi-dentro' },
      cria('h2', { class: 'mi-titulo', id: 'momentos-t' }, 'Momentos'),
      cria('ul', { class: 'mi-trilho', role: 'list' }, lista.map((m, k) => {
        const capa = capaDo(m);
        const imagem = capa.miniatura || capa.capa;
        const visto = foiVisto(m, vistos);
        return cria('li', {},
          cria('button', { type: 'button', class: 'mi-bola' + (visto ? ' visto' : ''), onclick: () => abrir(k),
            'aria-label': `${m.titulo}, ${rotuloData(m.data)}, ${m.midias.length} ${m.midias.length === 1 ? 'item' : 'itens'}${visto ? '' : ', novo'}` },
            cria('span', { class: 'mi-anel' }, imagem
              ? cria('img', { src: imagem, alt: '', loading: 'lazy' })
              : cria('span', { class: 'mi-inicial' }, m.titulo.trim().charAt(0).toUpperCase())),
            cria('span', { class: 'mi-nome' }, m.titulo),
            cria('span', { class: 'mi-data' }, rotuloData(m.data))));
      }))));
  }

  function criarVisor() {
    if (visor) return visor;
    const barras = cria('div', { class: 'mi-barras', 'aria-hidden': 'true' });
    const midia = cria('div', { class: 'mi-midia' });
    const titulo = cria('strong', {});
    const posicao = cria('span', {});
    const avatar = cria('span', { class: 'mi-avatar', 'aria-hidden': 'true' });
    const pausa = cria('button', { type: 'button', class: 'mi-icone', onclick: () => alternarPausa() });
    const som = cria('button', { type: 'button', class: 'mi-icone', hidden: true, onclick: () => alternarSom() });
    const fechar = cria('button', { type: 'button', class: 'mi-icone', 'aria-label': 'Fechar', onclick: () => visor.dialogo.close() }, icone(ICONES.fechar));
    const anterior = cria('button', { type: 'button', class: 'mi-zona anterior', 'aria-label': 'Anterior' });
    const proxima = cria('button', { type: 'button', class: 'mi-zona proxima', 'aria-label': 'Próxima' });
    const legenda = cria('p', { class: 'mi-legenda' });
    const aviso = cria('p', { class: 'mi-aviso', role: 'status' });
    const compartilhar = cria('button', { type: 'button', class: 'mi-compartilhar', onclick: () => compartilharAtual() },
      icone(ICONES.compartilhar), 'Compartilhar');
    const dialogo = cria('dialog', { class: 'mi-visor', 'aria-labelledby': 'mi-visor-t' },
      cria('div', { class: 'mi-palco' },
        midia, anterior, proxima,
        cria('div', { class: 'mi-topo' }, barras,
          cria('div', { class: 'mi-cabecalho' }, avatar,
            cria('div', { class: 'mi-quem', id: 'mi-visor-t' }, titulo, posicao),
            som, pausa, fechar)),
        cria('div', { class: 'mi-rodape' }, legenda, aviso, compartilhar)));

    for (const zona of [anterior, proxima]) {
      // Segurar pausa (como nos stories); tocar rápido navega.
      zona.addEventListener('pointerdown', () => {
        clearTimeout(timerSegurar);
        timerSegurar = setTimeout(() => { segurou = true; pausar(true); }, 250);
      });
      const soltar = () => {
        clearTimeout(timerSegurar);
        if (segurou) setTimeout(() => { if (segurou) { segurou = false; pausar(false); } }, 0);
      };
      zona.addEventListener('pointerup', soltar);
      zona.addEventListener('pointercancel', soltar);
      zona.addEventListener('pointerleave', soltar);
      zona.addEventListener('contextmenu', (e) => e.preventDefault());
    }
    anterior.addEventListener('click', () => { if (segurou) { segurou = false; pausar(false); return; } ir(-1); });
    proxima.addEventListener('click', () => { if (segurou) { segurou = false; pausar(false); return; } ir(1); });

    dialogo.addEventListener('keydown', (e) => {
      if (e.key === 'ArrowRight') { e.preventDefault(); ir(1); }
      else if (e.key === 'ArrowLeft') { e.preventDefault(); ir(-1); }
      else if (e.key === ' ' && e.target === dialogo) { e.preventDefault(); alternarPausa(); }
    });
    dialogo.addEventListener('close', aoFechar);
    document.body.append(dialogo);
    visor = { dialogo, barras, midia, titulo, posicao, avatar, pausa, som, legenda, aviso };
    return visor;
  }

  function abrir(k) {
    const v = criarVisor();
    atual = { m: k, i: indiceInicial(lista[k], vistos) };
    pausado = false;
    if (!v.dialogo.open) {
      rolagemAnterior = document.body.style.overflow;
      document.body.style.overflow = 'hidden';
      // O "voltar" do celular fecha o visualizador em vez de sair da página.
      history.pushState({ momento: true }, '', '?momento=' + encodeURIComponent(lista[k].id));
      v.dialogo.showModal();
    }
    mostrar();
    // Foco no "Pausar": espaço pausa, Tab chega aos outros botões, Esc fecha.
    v.pausa.focus();
  }

  function aoFechar() {
    cancelAnimationFrame(quadro);
    const video = visor.midia.querySelector('video');
    if (video) video.pause();
    visor.midia.replaceChildren();
    document.body.style.overflow = rolagemAnterior;
    if (history.state && history.state.momento) history.back();
    desenharFaixa();
    const bolas = faixa ? faixa.querySelectorAll('.mi-bola') : [];
    if (bolas[atual.m]) bolas[atual.m].focus();
  }

  if (typeof window !== 'undefined') {
    window.addEventListener('popstate', () => {
      if (visor && visor.dialogo.open) visor.dialogo.close();
    });
  }

  function ir(delta) {
    const m = lista[atual.m];
    let { m: k, i } = atual;
    i += delta;
    if (i >= m.midias.length) { k++; i = 0; }
    else if (i < 0) { k--; i = 0; }
    if (k < 0) { i = 0; k = 0; }
    if (k >= lista.length) { visor.dialogo.close(); return; }
    if (k !== atual.m) {
      history.replaceState({ momento: true }, '', '?momento=' + encodeURIComponent(lista[k].id));
      if (delta > 0) i = indiceInicial(lista[k], vistos);
    }
    atual = { m: k, i };
    pausado = false;
    mostrar();
  }

  function mostrar() {
    const v = visor, m = lista[atual.m], x = m.midias[atual.i];
    cancelAnimationFrame(quadro);
    const anterior = v.midia.querySelector('video');
    if (anterior) anterior.pause();

    v.titulo.textContent = m.titulo;
    v.posicao.textContent = `${rotuloData(m.data)} · ${atual.i + 1} de ${m.midias.length}`;
    const capa = capaDo(m);
    v.avatar.replaceChildren(capa.miniatura || capa.capa ? cria('img', { src: capa.miniatura || capa.capa, alt: '' }) : '');
    v.legenda.textContent = x.legenda || '';
    v.legenda.hidden = !x.legenda;
    v.aviso.textContent = '';
    v.barras.replaceChildren(...m.midias.map((_, j) =>
      cria('span', { class: 'mi-barra' }, cria('span', { class: 'mi-preenchido', style: `width:${j < atual.i ? 100 : 0}%` }))));

    if (x.tipo === 'video') {
      const video = cria('video', { src: x.url, playsinline: true, preload: 'auto', poster: x.capa || undefined });
      video.muted = semSom;
      video.addEventListener('ended', () => ir(1));
      video.addEventListener('error', () => { v.aviso.textContent = 'Não foi possível tocar este vídeo neste aparelho.'; });
      v.midia.replaceChildren(video);
      v.som.hidden = false;
      tocarVideo(video);
    } else {
      v.midia.replaceChildren(cria('img', { src: x.url, alt: x.legenda || `Foto ${atual.i + 1} de ${m.titulo}` }));
      v.som.hidden = true;
      decorridoFoto = 0;
      inicioFoto = performance.now();
    }
    // Pré-carrega a próxima foto.
    const prox = m.midias[atual.i + 1];
    if (prox && prox.tipo === 'foto') new Image().src = prox.url;

    vistos = marcarVisto(localStorage, vistos, m, atual.i, lista.map((y) => y.id));
    atualizarBotoes();
    quadro = requestAnimationFrame(animar);
  }

  function tocarVideo(video) {
    const p = video.play();
    if (p && p.catch) {
      p.catch(() => {
        // O navegador bloqueou o som: toca mudo e deixa a pessoa ativar.
        if (video.muted) return;
        semSom = true;
        video.muted = true;
        atualizarBotoes();
        video.play().catch(() => {});
      });
    }
  }

  function animar(agora) {
    const v = visor;
    if (!v || !v.dialogo.open) return;
    const m = lista[atual.m], x = m.midias[atual.i];
    let fracao;
    if (x.tipo === 'video') {
      const video = v.midia.querySelector('video');
      fracao = video && video.duration ? video.currentTime / video.duration : 0;
    } else {
      const decorrido = decorridoFoto + (pausado ? 0 : agora - inicioFoto);
      fracao = decorrido / TEMPO_FOTO;
      if (fracao >= 1) { ir(1); return; }
    }
    const barra = v.barras.children[atual.i];
    if (barra) barra.firstChild.style.width = Math.min(100, fracao * 100) + '%';
    quadro = requestAnimationFrame(animar);
  }

  function pausar(sim) {
    if (pausado === sim) return;
    const x = lista[atual.m].midias[atual.i];
    pausado = sim;
    if (x.tipo === 'video') {
      const video = visor.midia.querySelector('video');
      if (video) sim ? video.pause() : tocarVideo(video);
    } else if (sim) {
      decorridoFoto += performance.now() - inicioFoto;
    } else {
      inicioFoto = performance.now();
    }
    atualizarBotoes();
  }

  const alternarPausa = () => pausar(!pausado);

  function alternarSom() {
    semSom = !semSom;
    const video = visor.midia.querySelector('video');
    if (video) {
      video.muted = semSom;
      if (!pausado) video.play().catch(() => {});
    }
    atualizarBotoes();
  }

  function atualizarBotoes() {
    const v = visor;
    v.pausa.replaceChildren(icone(pausado ? ICONES.tocar : ICONES.pausar));
    v.pausa.setAttribute('aria-label', pausado ? 'Continuar' : 'Pausar');
    v.som.replaceChildren(icone(semSom ? ICONES.mudo : ICONES.som));
    v.som.setAttribute('aria-label', semSom ? 'Ativar som' : 'Tirar o som');
  }

  async function compartilharAtual() {
    const m = lista[atual.m];
    const url = location.origin + '/?momento=' + encodeURIComponent(m.id);
    try {
      if (navigator.share) {
        await navigator.share({ title: m.titulo, url });
        return;
      }
      await navigator.clipboard.writeText(url);
      visor.aviso.textContent = 'Link copiado.';
    } catch (e) {
      if (e && e.name === 'AbortError') return;
      visor.aviso.textContent = 'Copie o link: ' + url;
    }
  }

  const api = { montar, lerVistos, marcarVisto, foiVisto, indiceInicial, rotuloData, CHAVE_VISTOS };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else window.MomentosInicio = api;
})();
