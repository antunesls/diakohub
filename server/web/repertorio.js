// Repertório do louvor: planilha enxuta (tom, 1ª nota e BPM editáveis na linha, botões à vista), ficha em
// página para cadastrar e editar o resto, e "Completar cadastro" (uma música por vez).
let repertorioMusicas = [];
let linkMusicaRepLido = false;
const rep = { tela: 'lista', aberta: null, busca: '', status: 'OK', sugestoes: '', falta: '', ordem: null, fila: [], pos: 0, tocando: null };

// videoYoutube vem de musica-youtube.js (carregado antes no painel): id do vídeo ou null.
/** Link colado sem "https://" (youtube.com/watch?v=…) também vale. */
const comHttpsRep = (texto) => { const t = String(texto || '').trim(); return !t || /^[a-z]+:\/\//i.test(t) ? t : 'https://' + t; };
/** Player oficial em modo de privacidade: só carrega quando alguém clica para ouvir. */
const playerYoutube = (id, titulo) => el('iframe', {
  class: 'rep-yt-iframe', src: `https://www.youtube-nocookie.com/embed/${encodeURIComponent(id)}?autoplay=1&rel=0`, title: 'Vídeo: ' + titulo,
  allow: 'autoplay; encrypted-media; picture-in-picture; fullscreen', allowfullscreen: true, referrerpolicy: 'strict-origin-when-cross-origin',
});
const enderecoVideoRep = (id) => 'https://www.youtube.com/watch?v=' + encodeURIComponent(id);
const nomeNotaRep = (n) => String(n || '').replace('#', '♯');
const nomeTomRep = (t) => t ? (TONS_REPERTORIO.find(([v]) => v === t)?.[1] || t) : 'Não definido';
const ehLink = (url) => /^https?:\/\//i.test(String(url || ''));
const usoRep = (m) => (typeof usoRepertorio === 'object' && usoRepertorio?.[m.id]) || null;
const dataUsoRep = (iso) => iso ? `${iso.slice(8, 10)}/${iso.slice(5, 7)}/${iso.slice(2, 4)}` : '';

// Lacunas que o cadastro mostra (contadas só entre as músicas OK, que vão para a escala).
const FALTAS_REP = {
  video: ['sem vídeo', (m) => !videoYoutube(m.referencia)],
  tom: ['sem tom', (m) => !tomDaMusica(m)],
  nota: ['sem 1ª nota', (m) => !m.primeiraNota],
  bpm: ['sem BPM', (m) => numeroBpm(m.bpm) == null],
};
const ORDENS_REP = {
  titulo: (m) => normalizarBusca(m.titulo), video: (m) => (videoYoutube(m.referencia) ? 0 : 1), tom: (m) => tomDaMusica(m) || '~',
  nota: (m) => m.primeiraNota || '~', bpm: (m) => numeroBpm(m.bpm) ?? 9999, ultima: (m) => usoRep(m)?.ultima || '', vezes: (m) => usoRep(m)?.vezes || 0,
};

async function carregarRepertorio() {
  try {
    const [musicas, uso] = await Promise.all([api('GET', '/api/repertorio'), api('GET', '/api/repertorio/uso').catch(() => ({}))]);
    repertorioMusicas = musicas;
    if (typeof usoRepertorio === 'object') usoRepertorio = uso;
    if (!linkMusicaRepLido && globalThis.location?.search) {
      linkMusicaRepLido = true;
      const id = new URLSearchParams(location.search).get('musica');
      if (pode('escalaLouvor') && musicas.some((m) => m.id === id)) {
        rep.aberta = id; rep.tela = 'ficha'; desenharRepertorio(); return;
      }
    }
    // Atualização vinda de fora não descarta uma ficha aberta nem um campo em edição na planilha.
    if (rep.tela !== 'lista' || document.activeElement?.closest?.('#repertorio-tabela')) return;
    desenharRepertorio();
  } catch (err) {
    mensagem($('repertorio-resultado') || $('repertorio-tela'), err.message, false);
  }
}
carregar.repertorio = carregarRepertorio;

function desenharRepertorio() {
  if (rep.tela === 'artistas') return cadastroArtistasRepertorio();
  if (rep.tela === 'ficha') return fichaRepertorio();
  if (rep.tela === 'completar') return completarRepertorio();
  listaRepertorio();
}

/** Grava só os campos mudados e devolve a música como o servidor guardou. */
async function salvarCampoRepertorio(m, corpo) {
  const salva = await api('PUT', '/api/repertorio/' + encodeURIComponent(m.id), corpo);
  Object.assign(m, salva);
  return m;
}

// ---------- Lista (planilha) ----------

function listaRepertorio() {
  const editar = pode('escalaLouvor');
  const ok = repertorioMusicas.filter((m) => statusParaFiltro(m) === 'OK');
  const pendentes = () => ok.filter((m) => FALTAS_REP.video[1](m) || FALTAS_REP.tom[1](m) || FALTAS_REP.nota[1](m));
  const chips = el('div', { class: 'rep-chips', role: 'group', 'aria-label': 'Filtrar' });
  const contagem = el('p', { id: 'repertorio-contagem', class: 'dica', role: 'status' });
  const cabeca = el('thead'), corpo = el('tbody');
  const status = el('p', { id: 'repertorio-resultado', role: 'status' });

  /** Situação, sugestões enviadas e lacunas entre as músicas OK, com contagem. */
  function desenharChips() {
    campoSugestoes.hidden = rep.status !== 'sugestoes';
    const chip = (texto, n, ativo, onclick, falta = false) => el('button', {
      type: 'button', class: falta ? 'rep-chip-falta' : null, 'aria-pressed': String(ativo), onclick,
    }, texto, ' ', el('span', { class: 'rep-n' }, String(n)));
    const situacao = (v, texto) => chip(texto, repertorioMusicas.filter((m) => !v || statusParaFiltro(m) === v).length,
      !rep.falta && rep.status === v, () => { rep.status = v; rep.falta = ''; desenharChips(); desenharLinhas(); });
    chips.replaceChildren(
      situacao('OK', 'OK'),
      ...Object.entries(FALTAS_REP).map(([k, [texto, falta]]) => chip(comMaiusculaRep(texto), ok.filter(falta).length, rep.falta === k,
        () => { rep.falta = rep.falta === k ? '' : k; rep.status = 'OK'; desenharChips(); desenharLinhas(); }, true)),
      ...(editar ? [chip('Sugestões enviadas', repertorioMusicas.filter((m) => m.sugestao).length, rep.status === 'sugestoes',
        () => { rep.status = 'sugestoes'; rep.falta = ''; desenharChips(); desenharLinhas(); })] : []),
      situacao('Em análise', 'Em análise'), situacao('Inativo', 'Inativas'), situacao('', 'Todas'));
  }
  function visiveis() {
    const sugestoes = rep.status === 'sugestoes';
    let lista = buscarRepertorio(repertorioMusicas, { busca: rep.busca, status: sugestoes ? '' : rep.status });
    if (sugestoes) {
      lista = lista.filter((m) => m.sugestao && (!rep.sugestoes ||
        (rep.sugestoes === 'pendentes') === (m.sugestao.situacao === 'Em análise')));
      return lista.sort((a, b) => Number(b.sugestao.situacao === 'Em análise') - Number(a.sugestao.situacao === 'Em análise') ||
        Date.parse(a.sugestao.enviadaEm) - Date.parse(b.sugestao.enviadaEm) || a.titulo.localeCompare(b.titulo, 'pt-BR'));
    }
    if (rep.falta) lista = lista.filter(FALTAS_REP[rep.falta][1]);
    if (rep.ordem) {
      const [chave, sentido] = rep.ordem, valor = ORDENS_REP[chave];
      lista = [...lista].sort((a, b) => {
        const x = valor(a), y = valor(b);
        const c = typeof x === 'number' ? x - y : String(x).localeCompare(String(y), 'pt-BR');
        return c * sentido || a.titulo.localeCompare(b.titulo, 'pt-BR');
      });
    }
    return lista;
  }
  function desenharLinhas() {
    const colunas = [['titulo', 'Música'], ['tom', 'Tom · 1ª nota'], ['bpm', 'BPM', 'num'], ['ultima', 'Última vez'], [null, '']]
      .map(([k, t, classe]) => [rep.status === 'sugestoes' ? null : k, t, classe]);
    cabeca.replaceChildren(el('tr', {}, ...colunas.map(([k, t, classe]) => el('th', { class: classe, scope: 'col', 'aria-sort': k && rep.ordem?.[0] === k ? (rep.ordem[1] > 0 ? 'ascending' : 'descending') : null },
      k ? el('button', { type: 'button', onclick: () => {
        rep.ordem = [k, rep.ordem?.[0] === k ? -rep.ordem[1] : (k === 'ultima' ? -1 : 1)];
        desenharLinhas();
      } }, t, rep.ordem?.[0] === k ? (rep.ordem[1] > 0 ? ' ▲' : ' ▼') : '') : t))));
    const lista = visiveis();
    contagem.textContent = `${lista.length} ${lista.length === 1 ? 'música' : 'músicas'} de ${repertorioMusicas.length}.`;
    corpo.replaceChildren(...(lista.length ? lista.map((m) => linhaRepertorio(m, editar, { status, aoMudar: desenharChips }))
      : [el('tr', {}, el('td', { colspan: colunas.length, class: 'rep-vazio' }, rep.status === 'sugestoes' ? 'Nenhuma sugestão encontrada.' : rep.falta ? 'Tudo completo neste filtro.' : 'Nenhuma música encontrada.'))]));
  }

  const filtroSugestoes = el('select', { id: 'repertorio-filtro-sugestoes' },
    new Option('Todas', ''), new Option('Pendentes', 'pendentes'), new Option('Avaliadas', 'avaliadas'));
  filtroSugestoes.value = rep.sugestoes;
  filtroSugestoes.addEventListener('change', () => { rep.sugestoes = filtroSugestoes.value; desenharLinhas(); });
  const campoSugestoes = el('div', { class: 'campo' }, el('label', { for: 'repertorio-filtro-sugestoes' }, 'Situação das sugestões'), filtroSugestoes,
    el('p', { class: 'dica' }, 'Pendentes primeiro; da mais antiga para a mais nova, pela data de envio.'));
  const busca = el('input', { id: 'repertorio-busca', type: 'search', placeholder: 'Título, cantor ou compositor; aceita pequenos erros', autocomplete: 'off', 'aria-label': 'Buscar música' });
  busca.value = rep.busca;
  busca.addEventListener('input', () => { rep.busca = busca.value; desenharLinhas(); });
  const qtdPendentes = pendentes().length;
  $('repertorio-tela').replaceChildren(
    el('div', { class: 'barra' }, el('h1', {}, 'Repertório'), el('span', { class: 'espaco' }),
      botao('Exportar CSV', () => {
        const lista = visiveis();
        exportarCsvRepertorio(lista);
        mensagem(status, `${lista.length} ${lista.length === 1 ? 'música exportada' : 'músicas exportadas'} (as que estão na lista, com o filtro atual).`);
      }),
      ...(editar ? [
        botao('Cantores e compositores', () => { rep.tela = 'artistas'; desenharRepertorio(); }),
        botao('Importar CSV', abrirImportacaoRepertorio),
        botao(`Completar cadastro (${qtdPendentes})`, () => { rep.fila = pendentes(); rep.pos = 0; if (rep.fila.length) { rep.tela = 'completar'; desenharRepertorio(); } }),
        botao('+ Música', () => { rep.aberta = null; rep.tela = 'ficha'; desenharRepertorio(); }, 'pequeno'),
      ] : [])),
    el('p', { class: 'dica' }, editar ? 'Toque no tom para mudar tom, 1ª nota e BPM na própria linha; grava na hora. O resto fica em Editar. Só músicas OK podem ser escolhidas na escala.'
      : 'Só músicas OK podem ser escolhidas na escala.'),
    el('div', { class: 'rep-filtros' }, busca, contagem),
    chips,
    campoSugestoes,
    status,
    el('div', { class: 'rep-tabela-rolagem' }, el('table', { id: 'repertorio-tabela', class: 'rep-tabela' }, cabeca, corpo)),
    el('div', { id: 'repertorio-player' }));
  desenharChips(); desenharLinhas(); desenharPlayerRepertorio();
}

const comMaiusculaRep = (t) => t.charAt(0).toUpperCase() + t.slice(1);

/**
 * Linha da planilha: vídeo e título; tom e 1ª nota como texto (quem edita toca e muda ali mesmo, junto com
 * o BPM); última vez na escala; e os botões Histórico de tons e Editar sempre à vista.
 */
function linhaRepertorio(m, editar, { status, aoMudar }) {
  const uso = usoRep(m);
  const situacao = statusParaFiltro(m);
  const tdTom = el('td', { class: 'rep-tecnico' }), tdBpm = el('td', { class: 'num rep-bpm' });
  let editando = false;
  const piscar = (td) => { td.classList.add('rep-salvo'); setTimeout(() => td.classList.remove('rep-salvo'), 800); };
  async function gravar(td, corpo) {
    try {
      await salvarCampoRepertorio(m, corpo);
      piscar(td); aoMudar();
    } catch (err) { mensagem(status, `${m.titulo}: ${err.message}`, false); desenhar(); }
  }
  function desenhar() {
    const tom = tomDaMusica(m);
    const resumo = [
      tom ? el('span', { class: 'rep-tom' }, tom) : el('span', { class: 'rep-falta-tag' }, 'sem tom'),
      m.primeiraNota ? el('span', { class: 'rep-nota' }, '1ª ' + nomeNotaRep(m.primeiraNota)) : el('span', { class: 'rep-falta-tag' }, 'sem 1ª nota'),
    ];
    tdBpm.replaceChildren(numeroBpm(m.bpm) != null ? String(m.bpm).trim() : el('span', { class: 'rep-apagado' }, '—'));
    if (!editar) { tdTom.replaceChildren(...resumo); return; }
    if (!editando) {
      tdTom.replaceChildren(el('button', { type: 'button', class: 'rep-editavel', 'aria-label': `Mudar tom, 1ª nota e BPM de ${m.titulo}`,
        onclick: () => { editando = true; desenhar(); tdTom.querySelector?.('select')?.focus(); } }, ...resumo));
      return;
    }
    const selTom = el('select', { 'aria-label': 'Tom Diakonia de ' + m.titulo }, ...TONS_REPERTORIO.map(([v, d]) => new Option(d, v)));
    selTom.value = tom;
    selTom.addEventListener('change', () => gravar(tdTom, { tomSelecionado: selTom.value }));
    const selNota = el('select', { 'aria-label': 'Primeira nota de ' + m.titulo }, new Option('1ª nota —', ''), ...NOTAS_REPERTORIO.map(([v]) => new Option('1ª ' + nomeNotaRep(v), v)));
    selNota.value = m.primeiraNota || '';
    selNota.addEventListener('change', () => gravar(tdTom, { primeiraNota: selNota.value }));
    const bpm = el('input', { inputmode: 'numeric', maxlength: 40, 'aria-label': 'BPM de ' + m.titulo, placeholder: 'BPM' });
    bpm.value = m.bpm || '';
    bpm.addEventListener('change', () => gravar(tdBpm, { bpm: bpm.value.trim() }));
    tdTom.replaceChildren(el('span', { class: 'rep-editor' }, selTom, selNota,
      el('button', { type: 'button', class: 'botao pequeno', onclick: () => { editando = false; desenhar(); } }, 'Pronto')));
    tdBpm.replaceChildren(bpm);
  }
  desenhar();
  return el('tr', { class: rep.tocando === m.id ? 'rep-tocando' : null, 'data-rep': m.id },
    el('td', { class: 'rep-musica' }, el('div', { class: 'rep-musica-in' },
      videoRepertorio(m, editar, { status, aoMudar }),
      el('div', {}, el('strong', {}, m.titulo), ...(situacao !== 'OK' ? [' ', el('span', { class: 'etiqueta' + (situacao === 'Inativo' ? '' : ' conflito') }, situacao)] : []),
        el('small', {}, m.cantor),
        m.sugestao ? el('small', {}, `Enviada por ${m.sugestao.nome} em ${new Date(m.sugestao.enviadaEm).toLocaleString('pt-BR')} · ${m.sugestao.situacao}`) : null))),
    tdTom, tdBpm,
    el('td', { class: 'rep-ultima' }, uso?.ultima ? [dataUsoRep(uso.ultima), el('small', {}, `${uso.vezes || 0}× em 12 meses`)] : el('span', { class: 'rep-apagado' }, 'nunca')),
    el('td', { class: 'rep-acoes' },
      botao('Histórico de tons', () => abrirHistoricoTonsRepertorio(m)),
      editar ? botao('Editar', () => { rep.aberta = m.id; rep.tela = 'ficha'; desenharRepertorio(); }) : null));
}

async function abrirHistoricoTonsRepertorio(m) {
  const dlg = $('dlg-historico-tons'), origem = document.activeElement;
  const corpo = $('historico-tons-conteudo');
  $('historico-tons-titulo').textContent = 'Histórico de tons · ' + m.titulo;
  $('historico-tons-cantor').textContent = m.cantor;
  // Cada abertura tem sua própria identidade, inclusive ao fechar durante a consulta.
  const consulta = {};
  dlg.consultaTons = consulta;
  dlg.onclose = () => { dlg.consultaTons = null; origem?.focus(); };
  $('historico-tons-fechar').onclick = () => dlg.close();
  dlg.showModal();
  async function carregar() {
    corpo.replaceChildren(el('p', { role: 'status' }, 'Carregando histórico…'));
    try {
      const registros = await api('GET', '/api/repertorio/' + encodeURIComponent(m.id) + '/historico');
      if (dlg.consultaTons !== consulta) return;
      const pessoas = new Map();
      for (const r of registros) for (const p of r.ministros) pessoas.set(p.id, p.nome);
      const filtro = el('select', { id: 'historico-tons-ministro' }, new Option('Todos', ''),
        ...[...pessoas].sort((a, b) => a[1].localeCompare(b[1], 'pt-BR')).map(([id, nome]) => new Option(nome, id)));
      const lista = el('div', { class: 'rep-tabela-rolagem' });
      function desenhar() {
        const linhas = registros.filter((r) => !filtro.value || r.ministros.some((p) => p.id === filtro.value));
        lista.replaceChildren(linhas.length ? el('table', { class: 'rep-tabela' },
          el('thead', {}, el('tr', {}, ...['Data', 'Culto', 'Ministro(s)', 'Tom'].map((t) => el('th', { scope: 'col' }, t)))),
          el('tbody', {}, ...linhas.map((r) => el('tr', {},
            el('td', {}, r.data.split('-').reverse().join('/') + ' · ' + r.hora),
            el('td', {}, r.nome), el('td', {}, r.ministros.map((p) => p.nome).join(', ') || 'Não informado'),
            el('td', {}, nomeTomRep(r.tom))))))
          : el('p', { role: 'status' }, 'Nenhum uso registrado nas escalas até hoje.'));
      }
      filtro.addEventListener('change', desenhar);
      corpo.replaceChildren(el('div', { class: 'campo' }, el('label', { for: 'historico-tons-ministro' }, 'Ministro'), filtro), lista);
      desenhar();
    } catch (err) {
      if (dlg.consultaTons !== consulta) return;
      corpo.replaceChildren(el('p', { role: 'alert' }, err.message), botao('Tentar novamente', carregar));
    }
  }
  await carregar();
}

/** "▶ Ouvir" quando há YouTube; senão, colar o link ali mesmo (grava assim que reconhece o vídeo). */
/** Vídeo ao lado do título: "Ouvir" (▶ vermelho) quando há YouTube; quem edita cola o link pelo "+ YouTube". */
function videoRepertorio(m, editar, { status, aoMudar }) {
  const caixa = el('span', { class: 'rep-video' });
  function desenhar(colando = false) {
    const id = videoYoutube(m.referencia);
    if (id) {
      caixa.replaceChildren(el('button', { type: 'button', class: 'rep-yt-play', 'aria-label': 'Ouvir ' + m.titulo, title: 'Ouvir a versão de referência', onclick: () => tocarRepertorio(m) },
        el('span', { class: 'rep-tri', 'aria-hidden': 'true' }), el('span', { class: 'rep-yt-texto' }, 'Ouvir')));
      return;
    }
    const outro = ehLink(m.referencia) ? [el('a', { class: 'rep-outro', href: m.referencia, target: '_blank', rel: 'noopener noreferrer', title: m.referencia }, 'outro link')] : [];
    if (!editar) { caixa.replaceChildren(...outro); return; }
    if (!colando) {
      caixa.replaceChildren(...outro, el('button', { type: 'button', class: 'rep-yt-colar', title: 'Colar o link do YouTube', onclick: () => desenhar(true) }, '+ YouTube'));
      return;
    }
    const campo = el('input', { class: 'rep-yt-campo', placeholder: 'Cole o link do YouTube', 'aria-label': 'Link do YouTube de ' + m.titulo });
    let gravando = false;
    campo.addEventListener('keydown', (e) => { if (e.key === 'Escape') desenhar(); });
    campo.addEventListener('blur', () => setTimeout(() => { if (!gravando && caixa.contains(campo)) desenhar(); }, 200));
    campo.addEventListener('input', async () => {
      if (gravando || !videoYoutube(comHttpsRep(campo.value))) return;
      gravando = true;
      try {
        await salvarCampoRepertorio(m, { referencia: comHttpsRep(campo.value) });
        desenhar(); aoMudar();
      } catch (err) { gravando = false; mensagem(status, `${m.titulo}: ${err.message}`, false); }
    });
    caixa.replaceChildren(campo);
    campo.focus();
  }
  desenhar();
  return caixa;
}

function tocarRepertorio(m) {
  rep.tocando = rep.tocando === m.id ? null : m.id;
  desenharPlayerRepertorio();
  for (const tr of document.querySelectorAll('#repertorio-tabela tr.rep-tocando')) tr.classList.remove('rep-tocando');
  if (rep.tocando) for (const tr of document.querySelectorAll('#repertorio-tabela tr[data-rep]')) if (tr.dataset.rep === m.id) tr.classList.add('rep-tocando');
}

/** Player fixo no rodapé da lista: ouvir e acertar tom e nota na mesma tela. */
function desenharPlayerRepertorio() {
  const alvo = $('repertorio-player');
  if (!alvo) return;
  const m = repertorioMusicas.find((x) => x.id === rep.tocando);
  const id = m && videoYoutube(m.referencia);
  if (!id) { rep.tocando = null; alvo.replaceChildren(); return; }
  alvo.replaceChildren(el('div', { class: 'rep-player', role: 'region', 'aria-label': 'Vídeo em reprodução' },
    playerYoutube(id, m.titulo),
    el('div', { class: 'rep-player-texto' }, el('strong', {}, m.titulo),
      el('span', {}, `${m.cantor} · versão de referência · tom Diakonia ${tomDaMusica(m) ? nomeTomRep(tomDaMusica(m)) : 'não definido'}`)),
    el('a', { class: 'botao secundario pequeno', href: enderecoVideoRep(id), target: '_blank', rel: 'noopener noreferrer' }, 'Abrir no YouTube'),
    el('button', { type: 'button', class: 'rep-player-fechar', 'aria-label': 'Fechar vídeo', onclick: () => tocarRepertorio(m) }, '×')));
}

// ---------- Vídeo na ficha e no Completar ----------

/** Capa neutra com play (o player só carrega no clique); sem link, espaço para colar. */
function cartaoVideoRepertorio(d, aoMudar, { compacto = false } = {}) {
  const caixa = el('div');
  function desenhar() {
    const id = videoYoutube(d.referencia);
    if (id) {
      const capa = el('button', { type: 'button', class: 'rep-yt-capa', 'aria-label': 'Tocar a versão de referência' },
        el('span', { class: 'rep-yt-capa-play', 'aria-hidden': 'true' }, el('span', { class: 'rep-tri' })),
        el('span', { class: 'rep-yt-capa-legenda' }, d.titulo ? `${d.titulo} · ${d.cantor || ''}` : 'Versão de referência'));
      const tela = el('div', { class: 'rep-yt-tela' }, capa);
      capa.addEventListener('click', () => tela.replaceChildren(playerYoutube(id, d.titulo || 'versão de referência')));
      caixa.replaceChildren(el('div', { class: 'rep-yt-card' + (compacto ? ' compacto' : '') }, tela,
        el('div', { class: 'rep-yt-acoes' }, el('span', { class: 'rep-yt-selo' }, el('span', { class: 'rep-tri', 'aria-hidden': 'true' }), 'YouTube'),
          compacto ? null : el('code', {}, 'youtu.be/' + id), el('span', { class: 'espaco' }),
          el('a', { class: 'botao secundario pequeno', href: enderecoVideoRep(id), target: '_blank', rel: 'noopener noreferrer' }, 'Abrir no YouTube'),
          aoMudar ? botao('Trocar', () => { d.referencia = ''; desenhar(); aoMudar(); }) : null)));
      return;
    }
    if (!aoMudar) { caixa.replaceChildren(el('p', { class: 'dica' }, 'Sem vídeo da versão.')); return; }
    const campo = el('input', { placeholder: 'Cole aqui o link do YouTube (youtube.com/watch… ou youtu.be/…)', maxlength: 500, 'aria-label': 'Link do YouTube da versão de referência' });
    campo.value = d.referencia || '';
    const aviso = el('span', { class: 'dica' });
    const avisar = () => { aviso.textContent = d.referencia && !videoYoutube(d.referencia) ? 'Esse link não é do YouTube; ele fica guardado como referência.' : ''; };
    campo.addEventListener('input', () => { const t = comHttpsRep(campo.value); d.referencia = videoYoutube(t) ? t : campo.value.trim(); avisar(); if (videoYoutube(d.referencia)) { desenhar(); aoMudar(); } });
    avisar();
    caixa.replaceChildren(el('div', { class: 'rep-yt-vazio' + (compacto ? ' compacto' : '') },
      el('span', { class: 'rep-yt-icone grande', 'aria-hidden': 'true' }), el('strong', {}, 'Sem vídeo da versão'),
      el('span', { class: 'dica' }, 'A banda ensaia pela versão de referência. Cole o link do YouTube:'), campo, aviso));
  }
  desenhar();
  return caixa;
}

// ---------- Ficha em página ----------

/** Caixa "Destacar" da observação para a banda: negrito e vermelho na Minha Escala, no convidado e no ensaio. */
function caixaDestaqueObservacao(marcado, aoMudar) {
  const caixa = el('input', { type: 'checkbox', id: 'rep-observacoesDestaque' });
  caixa.checked = marcado;
  caixa.addEventListener('change', () => aoMudar(caixa.checked));
  return el('label', { class: 'marcar rep-largo rep-destaque-obs', for: 'rep-observacoesDestaque' }, caixa,
    el('span', {}, 'Destacar a observação em negrito e vermelho', el('br'),
      el('span', { class: 'dica' }, 'Na Minha Escala, no link do convidado e no modo ensaio.')));
}

const camposRepertorio = ['titulo', 'cantor', 'compositor', 'ano', 'bpm', 'tomOriginal', 'tomDiakonia',
  'referencia', 'solicitadoPor', 'observacoes', 'observacoesInternas'];

const urlSeguraArtistaRep = (url) => {
  try { const u = new URL(url); return u.protocol === 'https:' && !u.username && !u.password ? u.href : ''; } catch (_) { return ''; }
};

const iniciaisArtistaRep = (nome) => {
  const partes = String(nome || '').trim().split(/\s+/).filter(Boolean);
  return (((partes[0] || '?')[0] || '?') + (partes.length > 1 ? partes[partes.length - 1][0] : '')).toUpperCase();
};

const hostCurtoArtistaRep = (url) => {
  try { const u = new URL(url); return u.hostname.replace(/^www\./, '') + (u.pathname.length > 1 ? u.pathname : ''); } catch (_) { return url; }
};

function musicasDoArtistaRep(id) {
  const comoCantor = repertorioMusicas.filter((m) => (m.cantorIds || []).includes(id));
  const comoComp = repertorioMusicas.filter((m) => (m.compositorIds || []).includes(id));
  const unicas = new Set([...comoCantor.map((m) => m.id), ...comoComp.map((m) => m.id)]);
  return { comoCantor, comoComp, total: unicas.size };
}

function papeisArtistaRep(id) {
  const { comoCantor, comoComp } = musicasDoArtistaRep(id);
  return { cantor: comoCantor.length > 0, comp: comoComp.length > 0 };
}

function avatarArtistaRep(artista, papeis, { grande = false } = {}) {
  const foto = artista?.foto ? urlSeguraArtistaRep(artista.foto) : '';
  const classe = 'rep-art-avatar' + (grande ? ' grande' : '') + (!papeis.cantor && papeis.comp ? ' comp-only' : '');
  return el('span', { class: classe, 'aria-hidden': 'true' },
    foto ? el('img', { src: foto, alt: '', loading: 'lazy', referrerpolicy: 'no-referrer' }) : iniciaisArtistaRep(artista?.nome || '?'));
}

function badgesPapeisArtistaRep(papeis) {
  const lista = [];
  if (papeis.cantor) lista.push(el('span', { class: 'rep-art-tag cantor' }, 'Intérprete'));
  if (papeis.comp) lista.push(el('span', { class: 'rep-art-tag compositor' }, 'Compositor'));
  if (!lista.length) lista.push(el('span', { class: 'rep-art-tag neutro' }, 'Sem vínculo'));
  return lista;
}

function formularioArtistaRep(artista, { dica, textoCancelar = 'Cancelar edição do artista', focar = 'nome', aoSalvar, aoCancelar }) {
  const controles = {};
  const campo = (chave, rotulo, maximo, linhas = 0) => {
    const input = el(linhas ? 'textarea' : 'input', { id: 'rep-artista-' + chave, maxlength: maximo, rows: linhas || null });
    input.value = chave === 'links' ? (artista?.links || []).join('\n') : artista?.[chave] || '';
    controles[chave] = input;
    return el('div', { class: 'campo' + (linhas ? ' rep-largo' : '') }, el('label', { for: 'rep-artista-' + chave }, rotulo), input);
  };
  const aviso = el('p', { class: 'erro', role: 'alert' });
  const salvar = el('button', { type: 'button', class: 'botao pequeno' }, 'Salvar artista');
  salvar.addEventListener('click', async () => {
    const corpo = Object.fromEntries(Object.entries(controles).map(([chave, input]) => [chave, input.value.trim()]));
    corpo.links = corpo.links.split('\n').map((v) => v.trim()).filter(Boolean);
    if (!corpo.nome) { mensagem(aviso, 'Informe o nome do artista.', false); return; }
    salvar.disabled = true;
    try {
      const salvo = await api(artista ? 'PUT' : 'POST', '/api/repertorio/artistas' + (artista ? '/' + encodeURIComponent(artista.id) : ''), corpo);
      await aoSalvar(salvo);
    } catch (err) { mensagem(aviso, err.message, false); salvar.disabled = false; }
  });
  const caixa = el('div', {},
    el('h3', {}, artista ? 'Editar perfil de ' + artista.nome : 'Novo artista'),
    el('p', { class: 'dica' }, dica),
    el('div', { class: 'rep-grade' },
      campo('nome', 'Nome artístico / nome do grupo', 120),
      campo('nomeCompleto', 'Nome completo', 200),
      campo('origem', 'Origem (cidade / país)', 200),
      campo('foto', 'Foto (link HTTPS)', 500),
      campo('biografia', 'Biografia', 10000, 5),
      campo('links', 'Links oficiais (um HTTPS por linha, até 10)', 5010, 3)),
    aviso,
    el('div', { class: 'barra' }, salvar, botao(textoCancelar, aoCancelar)));
  controles[focar]?.focus();
  return caixa;
}

/** Perfis compartilhados na ficha da música; os vínculos só são gravados quando a música é salva. */
function artistasDaMusica(d) {
  const caixa = el('section', { class: 'rep-bloco rep-interna' });
  const lista = el('div'), editor = el('div'), erro = el('p', { class: 'erro', role: 'alert' });
  const busca = el('input', { id: 'rep-artistas-busca', type: 'search', class: 'rep-art-busca', placeholder: 'Buscar por nome ou origem' });
  let artistas = [], carregando = true;
  const funcoes = [['cantorIds', 'Intérpretes', 'Novo intérprete'], ['compositorIds', 'Compositores', 'Novo compositor']];

  function editar(artista, funcao) {
    editor.replaceChildren(formularioArtistaRep(artista, {
      dica: 'Salvar artista atualiza o cadastro compartilhado imediatamente, mesmo se cancelar a música. Os vínculos dependem de Salvar a música.',
      aoSalvar: (salvo) => {
        artistas = [...artistas.filter((a) => a.id !== salvo.id), salvo];
        if (!artista && funcao && !d[funcao].includes(salvo.id)) d[funcao].push(salvo.id);
        editor.replaceChildren(); desenhar();
      },
      aoCancelar: () => editor.replaceChildren(),
    }));
  }

  function desenhar() {
    const filtro = normalizarBusca(busca.value || '');
    if (filtro) {
      const encontrados = artistas.filter((a) => normalizarBusca(a.nome + ' ' + (a.nomeCompleto || '') + ' ' + (a.origem || '')).includes(filtro))
        .sort((a, b) => Number(d.compositorIds.includes(b.id)) + Number(d.cantorIds.includes(b.id)) -
          Number(d.compositorIds.includes(a.id)) - Number(d.cantorIds.includes(a.id)) || a.nome.localeCompare(b.nome, 'pt-BR'));
      lista.replaceChildren(el('div', { class: 'rep-art-resultados', role: 'region', 'aria-label': 'Resultados da busca de artistas' },
        el('p', { class: 'dica', role: 'status' }, encontrados.length ? 'Ligue os papéis desta pessoa:' : 'Nenhum artista encontrado. Cadastre um novo artista.'),
        ...encontrados.map((a) => resultadoArtista(a)),
        el('div', { class: 'barra' }, botao('Cadastrar artista', () => editar(null, null)))));
      return;
    }
    lista.replaceChildren(el('div', { class: 'rep-art-elenco' }, ...funcoes.map(([chave, titulo, cadastrar]) => {
      const ids = d[chave];
      return el('section', { class: 'rep-art-grupo' },
        el('h3', {}, titulo, el('span', { class: 'rep-art-contagem' }, String(ids.length))),
        ...ids.map((id) => linhaElenco(artistas.find((a) => a.id === id), chave, id)),
        !ids.length ? el('p', { class: 'dica' }, 'Nenhum artista vinculado nesta função.') : null,
        el('div', { class: 'barra' }, botao(cadastrar, () => editar(null, chave))));
    })));
  }

  /** Compacto no elenco: a biografia inteira só aparece ao abrir o perfil. */
  function linhaElenco(artista, chave, id) {
    const nome = artista?.nome || 'Artista não encontrado';
    return el('div', { class: 'rep-art-linha' },
      el('span', { class: 'rep-art-inicial', 'aria-hidden': 'true' }, iniciaisArtistaRep(nome)),
      el('button', { type: 'button', class: 'rep-art-nome', onclick: () => { if (artista) editar(artista, chave); } },
        el('strong', {}, nome),
        el('small', {}, artista?.origem || artista?.nomeCompleto || 'Ver perfil e biografia')),
      el('button', { type: 'button', class: 'rep-art-remover', 'aria-label': `Remover ${nome} de ${chave === 'cantorIds' ? 'intérpretes' : 'compositores'}`,
        onclick: () => { d[chave] = d[chave].filter((v) => v !== id); desenhar(); } }, '×'));
  }

  function resultadoArtista(a) {
    return el('div', { class: 'rep-art-resultado' },
      el('span', { class: 'rep-art-inicial', 'aria-hidden': 'true' }, iniciaisArtistaRep(a.nome)),
      el('button', { type: 'button', class: 'rep-art-nome', onclick: () => editar(a, null) },
        el('strong', {}, a.nome),
        el('small', {}, a.origem || a.nomeCompleto || 'Perfil sem biografia')),
      el('div', { class: 'rep-art-papeis' },
        papelDe(a, 'cantorIds', 'Intérprete'),
        papelDe(a, 'compositorIds', 'Compositor')));
  }

  function papelDe(a, chave, rotulo) {
    const ativo = d[chave].includes(a.id);
    return el('button', { type: 'button', class: 'rep-art-papel ' + (chave === 'cantorIds' ? 'cantor' : 'compositor'),
      'aria-pressed': String(ativo), 'aria-label': `${a.nome} como ${rotulo.toLowerCase()}`,
      onclick: () => {
        d[chave] = ativo ? d[chave].filter((v) => v !== a.id) : [...d[chave], a.id];
        desenhar();
      } }, ativo ? '✓ ' + rotulo : rotulo);
  }
  async function carregar() {
    carregando = true;
    try {
      artistas = await api('GET', '/api/repertorio/artistas');
      erro.textContent = ''; carregando = false; desenhar();
    } catch (err) {
      mensagem(erro, err.message, false);
      lista.replaceChildren(botao('Tentar carregar artistas novamente', carregar));
    }
  }
  busca.addEventListener('input', () => { if (!carregando) desenhar(); });
  caixa.append(el('h2', {}, 'Artistas e biografias · interno'),
    el('p', { class: 'dica' }, 'Ligue cada pessoa ao papel que ela exerce nesta música. A biografia fica no perfil do artista e vale para todas as músicas.'),
    el('label', { for: 'rep-artistas-busca' }, 'Buscar artista'), busca, erro, lista, editor);
  lista.append(el('p', { role: 'status', class: 'dica' }, 'Carregando artistas…'));
  carregar();
  return caixa;
}

function cadastroArtistasRepertorio() {
  if (!pode('escalaLouvor')) { rep.tela = 'lista'; return listaRepertorio(); }
  const voltar = () => { rep.tela = 'lista'; desenharRepertorio(); };
  let artistas = [], carregando = true, filtro = 'todos', selecionadoId = null, modo = 'ver', detalheMobileAberto = false;
  const status = el('p', { class: 'dica rep-art-status', role: 'status' });
  const erro = el('p', { class: 'erro', role: 'alert' });
  const busca = el('input', { id: 'rep-artistas-busca', type: 'search', placeholder: 'Buscar por nome ou origem', autocomplete: 'off' });
  const chips = el('div', { class: 'rep-chips rep-art-md-chips', role: 'group', 'aria-label': 'Filtrar artistas' });
  const itensLista = el('div', { class: 'rep-art-md-itens', role: 'listbox', 'aria-label': 'Artistas cadastrados' });
  const colunaDetalhe = el('div', { class: 'rep-art-md-detalhe' });
  const grade = el('div', { class: 'rep-art-md' },
    el('section', { class: 'rep-art-md-lista', 'aria-label': 'Lista de artistas' },
      el('div', { class: 'rep-art-md-topo' },
        el('label', { for: 'rep-artistas-busca', class: 'rep-so-leitor' }, 'Buscar artista'),
        busca, chips),
      itensLista),
    colunaDetalhe);

  function atualizarClasseMobile() {
    if (detalheMobileAberto) grade.classList.add('mobile-detalhe');
    else grade.classList.remove('mobile-detalhe');
  }

  function filtrados() {
    const q = normalizarBusca(busca.value || '');
    return artistas.filter((a) => {
      if (q && !normalizarBusca(a.nome + ' ' + (a.nomeCompleto || '') + ' ' + (a.origem || '')).includes(q)) return false;
      const p = papeisArtistaRep(a.id);
      const { total } = musicasDoArtistaRep(a.id);
      if (filtro === 'cantor') return p.cantor;
      if (filtro === 'compositor') return p.comp;
      if (filtro === 'sem-bio') return !String(a.biografia || '').trim();
      if (filtro === 'sem-musicas') return total === 0;
      return true;
    }).sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR'));
  }

  function desenharChips() {
    const cont = { todos: artistas.length, cantor: 0, compositor: 0, semBio: 0, semMusicas: 0 };
    for (const a of artistas) {
      const p = papeisArtistaRep(a.id);
      const { total } = musicasDoArtistaRep(a.id);
      if (p.cantor) cont.cantor++;
      if (p.comp) cont.compositor++;
      if (!String(a.biografia || '').trim()) cont.semBio++;
      if (total === 0) cont.semMusicas++;
    }
    const chip = (chave, texto, n, falta = false) => el('button', {
      type: 'button', class: falta ? 'rep-chip-falta' : null, 'aria-pressed': String(filtro === chave),
      onclick: () => { filtro = chave; if (modo !== 'novo') modo = 'ver'; desenhar(); },
    }, texto, ' ', el('span', { class: 'rep-n' }, String(n)));
    chips.replaceChildren(
      chip('todos', 'Todos', cont.todos),
      chip('cantor', 'Intérpretes', cont.cantor),
      chip('compositor', 'Compositores', cont.compositor),
      chip('sem-bio', 'Sem bio', cont.semBio, true),
      chip('sem-musicas', 'Sem músicas', cont.semMusicas));
  }

  function blocoMusicasArtista(id) {
    const { comoCantor, comoComp, total } = musicasDoArtistaRep(id);
    const grupo = (titulo, lista, classe) => !lista.length ? null : el('div', { class: 'rep-art-vinc-grupo' },
      el('div', { class: 'rep-art-vinc-cab' },
        el('span', { class: 'rep-art-tag ' + classe }, titulo),
        el('span', { class: 'dica' }, `${lista.length} ${lista.length === 1 ? 'música' : 'músicas'}`)),
      el('div', { class: 'rep-art-vinc-lista' }, ...lista.map((m) => {
        const tom = tomDaMusica(m);
        return el('div', { class: 'rep-art-musica' },
          el('div', { class: 'rep-art-musica-info' },
            el('strong', {}, m.titulo),
            el('small', {}, `Na escala: ${m.cantor}`)),
          tom ? el('span', { class: 'rep-tom' }, tom) : null,
          botao('Abrir música', () => { rep.aberta = m.id; rep.tela = 'ficha'; desenharRepertorio(); }));
      })));
    return el('section', { class: 'rep-bloco' },
      el('h2', {}, `Participação no repertório (${total})`),
      total
        ? el('div', { class: 'rep-art-vinc-wrap' },
            grupo('Como intérprete', comoCantor, 'cantor'),
            grupo('Como compositor', comoComp, 'compositor'))
        : el('p', { class: 'dica' }, 'Nenhuma música vinculada ainda. Para vincular, abra a ficha de uma música no Repertório.'));
  }

  async function excluirArtista(artista) {
    const { total } = musicasDoArtistaRep(artista.id);
    const aviso = total
      ? `Excluir o perfil de ${artista.nome}? Os vínculos sairão de ${total} música(s), mas o nome cantado na escala será preservado.`
      : `Excluir o perfil de ${artista.nome}?`;
    if (!confirm(aviso)) return;
    try {
      await api('DELETE', '/api/repertorio/artistas/' + encodeURIComponent(artista.id));
      artistas = artistas.filter((a) => a.id !== artista.id);
      for (const m of repertorioMusicas) {
        if (Array.isArray(m.cantorIds)) m.cantorIds = m.cantorIds.filter((v) => v !== artista.id);
        if (Array.isArray(m.compositorIds)) m.compositorIds = m.compositorIds.filter((v) => v !== artista.id);
      }
      erro.textContent = '';
      selecionadoId = null;
      modo = 'ver';
      detalheMobileAberto = false;
      mensagem(status, `Perfil de ${artista.nome} excluído.`);
      desenhar();
    } catch (err) { mensagem(erro, err.message, false); }
  }

  function desenharDetalhe(listaVisivel) {
    atualizarClasseMobile();
    const voltarListaBtn = el('button', {
      type: 'button', class: 'rep-voltar rep-art-md-voltar',
      onclick: () => { modo = 'ver'; detalheMobileAberto = false; atualizarClasseMobile(); },
    }, '‹ Lista');
    const ativo = artistas.find((a) => a.id === selecionadoId) || null;

    if (modo === 'novo' || (modo === 'editar' && ativo)) {
      const editando = modo === 'editar' ? ativo : null;
      const focar = modo === 'editar' && rep._focarBioArtista ? 'biografia' : 'nome';
      rep._focarBioArtista = false;
      colunaDetalhe.replaceChildren(
        el('section', { class: 'rep-bloco' },
          el('div', { class: 'rep-art-md-mobile-topo' }, voltarListaBtn),
          formularioArtistaRep(editando, {
            dica: 'O perfil é compartilhado por todas as músicas vinculadas. Cadastrar ou editar aqui não altera vínculos automaticamente.',
            focar,
            aoSalvar: (salvo) => {
              artistas = [...artistas.filter((a) => a.id !== salvo.id), salvo];
              selecionadoId = salvo.id;
              modo = 'ver';
              erro.textContent = '';
              mensagem(status, `${salvo.nome} salvo.`);
              desenhar();
            },
            aoCancelar: () => {
              modo = 'ver';
              if (!editando && !selecionadoId) detalheMobileAberto = false;
              desenharDetalhe(listaVisivel);
            },
          })));
      return;
    }

    if (!ativo) {
      colunaDetalhe.replaceChildren(el('section', { class: 'rep-bloco' },
        el('p', { class: 'dica' }, artistas.length
          ? (listaVisivel.length ? 'Selecione um artista na lista ao lado.' : 'Nenhum artista encontrado neste filtro.')
          : 'Nenhum artista cadastrado. Comece em Novo artista.')));
      return;
    }

    const papeis = papeisArtistaRep(ativo.id);
    const linksValidos = (ativo.links || []).filter(urlSeguraArtistaRep);
    const temBio = !!String(ativo.biografia || '').trim();
    const { total } = musicasDoArtistaRep(ativo.id);

    colunaDetalhe.replaceChildren(
      el('section', { class: 'rep-bloco' },
        el('div', { class: 'rep-art-md-mobile-topo' }, voltarListaBtn),
        el('div', { class: 'rep-art-md-hero' },
          avatarArtistaRep(ativo, papeis, { grande: true }),
          el('div', { class: 'rep-art-md-hero-info' },
            el('h2', {}, ativo.nome),
            el('p', { class: 'dica' }, [ativo.nomeCompleto, ativo.origem].filter(Boolean).join(' · ') || 'Nome completo e origem não preenchidos'),
            el('div', { class: 'rep-art-md-badges' },
              ...badgesPapeisArtistaRep(papeis),
              temBio ? el('span', { class: 'rep-art-ok-tag' }, 'biografia preenchida') : el('span', { class: 'rep-falta-tag' }, 'biografia pendente'))),
          botao('Editar perfil', () => { modo = 'editar'; detalheMobileAberto = true; desenharDetalhe(listaVisivel); }, 'pequeno')),
        el('div', { class: 'rep-art-md-secao' },
          el('h3', {}, 'Biografia'),
          temBio
            ? el('p', { class: 'rep-artista-bio' }, ativo.biografia)
            : el('div', { class: 'rep-art-bio-vazia' },
                el('span', {}, 'Este perfil ainda não tem biografia cadastrada.'),
                botao('Preencher agora', () => { rep._focarBioArtista = true; modo = 'editar'; detalheMobileAberto = true; desenharDetalhe(listaVisivel); }))),
        el('div', { class: 'rep-art-md-secao' },
          el('h3', {}, 'Links oficiais'),
          linksValidos.length
            ? el('div', { class: 'rep-art-links' }, ...linksValidos.map((url) =>
                el('a', { href: url, target: '_blank', rel: 'noopener noreferrer', class: 'rep-art-link-pill' }, '↗ ' + hostCurtoArtistaRep(url))))
            : el('p', { class: 'dica' }, 'Nenhum link oficial cadastrado.'))),
      blocoMusicasArtista(ativo.id),
      pode('admin') ? el('section', { class: 'rep-bloco rep-perigo' },
        el('h2', {}, 'Administração'),
        el('p', { class: 'dica' }, total
          ? `Excluir remove o perfil e os vínculos de ${total} música(s), preservando o nome cantado na escala.`
          : 'Excluir remove este perfil do cadastro interno.'),
        botao('Excluir perfil', () => excluirArtista(ativo), 'perigo')) : null);
  }

  function desenhar() {
    desenharChips();
    const listaVisivel = filtrados();
    if (modo === 'ver' && (!selecionadoId || !listaVisivel.some((a) => a.id === selecionadoId))) {
      selecionadoId = listaVisivel[0]?.id || null;
    }
    itensLista.replaceChildren(...(listaVisivel.length
      ? listaVisivel.map((a) => {
          const papeis = papeisArtistaRep(a.id);
          const { total } = musicasDoArtistaRep(a.id);
          const semBio = !String(a.biografia || '').trim();
          const selecionado = modo !== 'novo' && a.id === selecionadoId;
          return el('button', {
            type: 'button',
            class: 'rep-art-md-item' + (selecionado ? ' ativo' : ''),
            role: 'option',
            'aria-selected': String(selecionado),
            onclick: () => { selecionadoId = a.id; modo = 'ver'; detalheMobileAberto = true; desenhar(); },
          },
            avatarArtistaRep(a, papeis),
            el('span', { class: 'rep-art-md-item-info' },
              el('span', { class: 'rep-art-md-item-topo' },
                el('strong', {}, a.nome),
                el('span', { class: 'dica' }, `${total} mús.`)),
              el('small', {}, a.origem || a.nomeCompleto || 'Origem não informada'),
              el('span', { class: 'rep-art-md-item-meta' },
                ...badgesPapeisArtistaRep(papeis),
                semBio ? el('span', { class: 'rep-falta-tag' }, 'sem bio') : null)));
        })
      : [el('p', { class: 'dica rep-art-md-vazio' }, busca.value.trim() || filtro !== 'todos'
          ? 'Nenhum artista encontrado neste filtro.'
          : 'Nenhum artista cadastrado. Comece em Novo artista.')]));
    desenharDetalhe(listaVisivel);
  }

  async function carregar() {
    carregando = true;
    erro.textContent = '';
    itensLista.replaceChildren(el('p', { role: 'status', class: 'dica rep-art-md-vazio' }, 'Carregando artistas…'));
    try {
      artistas = await api('GET', '/api/repertorio/artistas');
      carregando = false;
      desenhar();
    } catch (err) {
      carregando = false;
      mensagem(erro, err.message, false);
      itensLista.replaceChildren();
      colunaDetalhe.replaceChildren(el('section', { class: 'rep-bloco' },
        el('p', { class: 'dica' }, 'Não foi possível carregar os artistas.'),
        botao('Tentar carregar artistas novamente', carregar)));
    }
  }

  busca.addEventListener('input', () => { if (!carregando) desenhar(); });
  $('repertorio-tela').replaceChildren(
    el('div', { class: 'barra' },
      botao('‹ Repertório', voltar),
      el('h1', {}, 'Cantores e compositores'),
      el('span', { class: 'espaco' }),
      botao('Novo artista', () => { modo = 'novo'; detalheMobileAberto = true; desenhar(); }, 'pequeno')),
    el('p', { class: 'dica' }, 'Perfis compartilhados e internos do louvor. Clique em um nome para ler a biografia e ver em quais músicas ele participa.'),
    status,
    erro,
    grade);
  carregar();
  globalThis.scrollTo?.(0, 0);
}

function fichaRepertorio() {
  const m = rep.aberta ? repertorioMusicas.find((x) => x.id === rep.aberta) : null;
  if (rep.aberta && !m) { rep.tela = 'lista'; return desenharRepertorio(); }
  const d = Object.fromEntries(camposRepertorio.map((c) => [c, m?.[c] || '']));
  d.cantorIds = [...(m?.cantorIds || [])];
  d.compositorIds = [...(m?.compositorIds || [])];
  d.justificativaSugestao = m?.sugestao?.justificativa || '';
  d.tomSelecionado = m ? tomDaMusica(m) : '';
  d.primeiraNota = m?.primeiraNota || '';
  d.observacoesDestaque = !!m?.observacoesDestaque;
  d.status = m ? statusParaFiltro(m) : 'OK';
  const erro = el('p', { class: 'erro', role: 'alert' });
  const previa = el('div'), aviso = el('div'), dicaYoutube = el('p', { class: 'dica rep-largo', role: 'status' });
  const controles = {};
  let videoLido = videoYoutube(d.referencia); // a música aberta já tem o vídeo: não sugere de novo

  function atualizarPrevia() {
    previa.replaceChildren(el('div', { class: 'rep-previa' }, el('div', { class: 'rep-previa-cab' }, 'Como aparece no seletor da escala'),
      d.status === 'OK'
        ? el('div', { class: 'rep-previa-linha' },
          el('strong', {}, d.titulo || 'Título', videoYoutube(d.referencia) ? el('span', { class: 'rep-yt-icone mini', title: 'Tem vídeo' }) : null),
          d.tomSelecionado ? el('span', { class: 'rep-tom' }, d.tomSelecionado) : el('span', { class: 'dica' }, 'sem tom'),
          el('small', {}, [d.cantor || 'Cantor', numeroBpm(d.bpm) ? numeroBpm(d.bpm) + ' BPM' : ''].filter(Boolean).join(' · ')),
          el('small', {}, d.primeiraNota ? '1ª nota ' + nomeNotaRep(d.primeiraNota) : 'sem 1ª nota'))
        : el('p', { class: 'dica', style: 'margin:0;padding:10px 12px' }, `Não aparece: está "${d.status}". Só músicas OK entram na escala.`)));
  }
  function verificarDuplicada() {
    const titulo = normalizarBusca(d.titulo).trim();
    const achou = titulo.length >= 4 && repertorioMusicas.find((x) => x !== m && normalizarBusca(x.titulo).includes(titulo));
    aviso.replaceChildren(...(achou ? [el('p', { class: 'rep-aviso' }, `Já existe: ${achou.titulo} · ${achou.cantor}. `,
      el('button', { type: 'button', class: 'rep-link', onclick: () => { rep.aberta = achou.id; desenharRepertorio(); } }, 'Abrir'))] : []));
  }
  function campo(chave, rotulo, { largo = false, area = 0, max = 120, dica = '', numerico = false } = {}) {
    const controle = el(area ? 'textarea' : 'input', { id: 'rep-' + chave, maxlength: max, rows: area || null, inputmode: numerico ? 'numeric' : null });
    controle.value = d[chave];
    controles[chave] = controle;
    controle.addEventListener('input', () => { d[chave] = controle.value; atualizarPrevia(); if (chave === 'titulo') verificarDuplicada(); });
    return el('div', { class: 'campo' + (largo ? ' rep-largo' : '') }, el('label', { for: 'rep-' + chave }, rotulo, dica ? el('span', { class: 'dica' }, ' ' + dica) : null), controle);
  }
  /** Link novo do YouTube: preenche título e cantor que estiverem vazios, como sugestão para conferir. */
  async function sugerirDoYoutube() {
    const id = videoYoutube(d.referencia);
    if (!id || id === videoLido) return;
    videoLido = id;
    if (String(d.titulo).trim() && String(d.cantor).trim()) return;
    let info;
    try { info = await api('GET', '/api/repertorio/youtube?link=' + encodeURIComponent(d.referencia)); } catch (_) { return; } // a pessoa preenche à mão
    if (videoYoutube(d.referencia) !== id) return; // trocou o link enquanto o YouTube respondia
    const preenchidos = ['titulo', 'cantor'].filter((c) => info?.[c] && !String(d[c]).trim());
    for (const c of preenchidos) { d[c] = info[c]; controles[c].value = info[c]; }
    if (!preenchidos.length) return;
    dicaYoutube.textContent = `Preenchido pelo vídeo "${info.tituloVideo}"${info.canal ? ` (canal ${info.canal})` : ''}. Confira antes de salvar.`;
    atualizarPrevia(); verificarDuplicada();
  }
  const tom = el('select', { id: 'rep-tomSelecionado' }, ...TONS_REPERTORIO.map(([v, t]) => new Option(t, v)));
  tom.value = d.tomSelecionado;
  tom.addEventListener('change', () => { d.tomSelecionado = tom.value; atualizarPrevia(); });
  const notas = el('div', { class: 'rep-notas', role: 'group', 'aria-label': 'Primeira nota' });
  const desenharNotas = () => notas.replaceChildren(...NOTAS_REPERTORIO.map(([v, t]) => el('button', { type: 'button', title: t, 'aria-pressed': String(d.primeiraNota === v),
    onclick: () => { d.primeiraNota = d.primeiraNota === v ? '' : v; desenharNotas(); atualizarPrevia(); } }, nomeNotaRep(v))));
  desenharNotas();
  const situacoes = [['OK', 'Pronta para a escala'],
    ...(m?.sugestao ? [['Sugestão', 'Enviada por integrante; aguarda avaliação e não aparece na escala']]
      : [['Em análise', 'Pedido em avaliação; não aparece na escala']]),
    ['Inativo', 'Saiu do repertório; o histórico continua']];
  const voltar = () => { rep.tela = 'lista'; desenharRepertorio(); };
  const salvar = el('button', { type: 'button', class: 'botao pequeno' }, 'Salvar');
  salvar.addEventListener('click', async () => {
    const corpo = Object.fromEntries(camposRepertorio.map((c) => [c, String(d[c] || '').trim()]));
    corpo.tomSelecionado = d.tomSelecionado;
    corpo.primeiraNota = d.primeiraNota;
    corpo.observacoesDestaque = d.observacoesDestaque && !!corpo.observacoes;
    corpo.status = d.status;
    corpo.cantorIds = [...d.cantorIds];
    corpo.compositorIds = [...d.compositorIds];
    if (m?.sugestao) corpo.justificativaSugestao = d.justificativaSugestao.trim();
    if (!corpo.titulo || !corpo.cantor) { mensagem(erro, 'Informe o título e o cantor.', false); return; }
    salvar.disabled = true;
    try {
      await api(m ? 'PUT' : 'POST', m ? '/api/repertorio/' + encodeURIComponent(m.id) : '/api/repertorio', corpo);
      rep.tela = 'lista';
      await carregarRepertorio();
      mensagem($('repertorio-resultado'), `${corpo.titulo} salva.`);
    } catch (err) { mensagem(erro, err.message, false); salvar.disabled = false; }
  });
  const uso = m && usoRep(m);
  async function excluirMusica() {
    if (!m) return;
    const rotulo = m.sugestao ? 'sugestão' : 'música';
    if (!confirm(`Excluir a ${rotulo} “${m.titulo}”? Não dá para desfazer.`)) return;
    try {
      await api('DELETE', '/api/repertorio/' + encodeURIComponent(m.id));
      rep.tela = 'lista';
      await carregarRepertorio();
      mensagem($('repertorio-resultado'), `${rotulo === 'sugestão' ? 'Sugestão excluída' : 'Música excluída'}.`);
    } catch (err) { mensagem(erro, err.message, false); }
  }
  $('repertorio-tela').replaceChildren(
    el('div', { class: 'barra' }, el('button', { type: 'button', class: 'rep-voltar', onclick: voltar }, '‹ Repertório'),
      el('h1', {}, m ? m.titulo : 'Nova música'), el('span', { class: 'espaco' }), botao('Cancelar', voltar), salvar),
    erro,
    el('div', { class: 'rep-pagina' },
      el('div', { class: 'rep-form' },
        m?.sugestao ? el('section', { class: 'rep-bloco' }, el('h2', {}, 'Sugestão de louvor'),
          el('p', {}, 'Enviada por ', el('strong', {}, m.sugestao.nome), ' em ', new Date(m.sugestao.enviadaEm).toLocaleString('pt-BR')),
          el('p', {}, 'Situação da sugestão: ', m.sugestao.situacao),
          el('p', { class: 'dica' }, 'Escolha OK e salve para aprovar. Para não aprovar uma sugestão pendente, escolha Inativo e preencha a resposta ao integrante. O status Sugestão mantém o envio pendente.'),
          el('p', { class: 'dica' }, 'A resposta abaixo aparece no acompanhamento e no e-mail da decisão, se o integrante tiver e-mail cadastrado. Obrigatória para não aprovar; opcional para aprovar.'),
          campo('justificativaSugestao', 'Resposta ao integrante · compartilhada após a decisão', { area: 3, max: 2000, largo: true })) : null,
        el('section', { class: 'rep-bloco' }, el('h2', {}, 'Versão de referência'), cartaoVideoRepertorio(d, () => { atualizarPrevia(); sugerirDoYoutube(); })),
        el('section', { class: 'rep-bloco' }, el('h2', {}, '1 · Qual música'),
          el('div', { class: 'rep-grade' }, campo('titulo', 'Título', { largo: true }), el('div', { class: 'rep-largo' }, aviso), dicaYoutube,
            campo('cantor', 'Cantor / intérprete', { dica: '(nome exibido na escala)' }), campo('compositor', 'Compositor', { max: 400 }))),
        pode('escalaLouvor') ? artistasDaMusica(d) : null,
        pode('escalaLouvor') && (m?.biografiaCantor || m?.biografiaCompositor) ?
          el('details', { class: 'rep-bloco rep-interna' }, el('summary', {}, 'Biografias antigas · aguardando revisão'),
            el('p', { class: 'dica' }, 'O nome tem múltiplos artistas ou precisa de confirmação. Estes textos foram preservados; revise e mantenha a biografia no cadastro correto de Cantores e compositores.'),
            m.biografiaCantor ? el('div', {}, el('strong', {}, 'Texto antigo do intérprete'), el('p', { class: 'rep-artista-bio' }, m.biografiaCantor)) : null,
            m.biografiaCompositor ? el('div', {}, el('strong', {}, 'Texto antigo do compositor'), el('p', { class: 'rep-artista-bio' }, m.biografiaCompositor)) : null) : null,
        el('section', { class: 'rep-bloco' }, el('h2', {}, '2 · Como a Diakonia toca'),
          el('div', { class: 'rep-grade3' }, el('div', { class: 'campo' }, el('label', { for: 'rep-tomSelecionado' }, 'Tom Diakonia'), tom),
            campo('bpm', 'BPM', { max: 40, numerico: true }), campo('tomOriginal', 'Tom original', { dica: '(da gravação)' })),
          el('div', { class: 'campo' }, el('span', { class: 'rep-rotulo' }, 'Primeira nota ', el('span', { class: 'dica' }, '(em que a voz entra, no tom Diakonia; acompanha a transposição)')), notas),
          campo('observacoes', 'Observações para a banda', { area: 2, max: 4000, largo: true }),
          caixaDestaqueObservacao(d.observacoesDestaque, (v) => { d.observacoesDestaque = v; })),
        el('details', { class: 'rep-bloco' }, el('summary', {}, '3 · Sobre a música (opcional)'),
          el('div', { class: 'rep-grade' }, campo('ano', 'Ano', { max: 40 }), campo('solicitadoPor', 'Pedida por'),
            campo('tomDiakonia', 'Anotações antigas do tom', { area: 2, max: 500, largo: true, dica: '(preservadas; não mudam o tom)' })))),
      el('aside', { class: 'rep-lado' },
        el('section', { class: 'rep-bloco' }, el('h2', {}, 'Situação'),
          el('div', { class: 'rep-situacoes', role: 'radiogroup', 'aria-label': 'Situação' }, ...situacoes.map(([v, t]) => {
            const radio = el('input', { type: 'radio', name: 'rep-status', value: v });
            radio.checked = d.status === v;
            radio.addEventListener('change', () => { d.status = v; atualizarPrevia(); });
            return el('label', {}, radio, el('span', {}, el('strong', {}, v), el('small', {}, t)));
          }))),
        // Só para quem cuida do repertório; o servidor nem manda para quem só consulta.
        pode('escalaLouvor') ? el('section', { class: 'rep-bloco rep-interna' }, el('h2', {}, '🔒 Observações internas'),
          el('p', { class: 'dica' }, 'Somente para a equipe que cuida do repertório. Não aparece para o integrante nem para a banda e não é enviada por e-mail.'),
          campo('observacoesInternas', 'Observação interna · não compartilhada', { area: 4, max: 4000, largo: true })) : null,
        previa,
        m ? el('section', { class: 'rep-bloco' }, el('h2', {}, 'Na escala'), el('div', { class: 'rep-uso' },
          el('div', {}, el('b', {}, uso?.ultima ? dataUsoRep(uso.ultima) : 'Nunca'), el('span', {}, 'última vez')),
          el('div', {}, el('b', {}, String(uso?.vezes || 0)), el('span', {}, 'vezes em 12 meses')))) : null,
        m && pode('admin') ? el('section', { class: 'rep-bloco rep-perigo' }, el('h2', {}, 'Administração'),
          el('p', { class: 'dica' }, m.sugestao
            ? 'Excluir remove a sugestão e o registro da música. O integrante deixa de vê-la; não dá para desfazer.'
            : 'Excluir remove a música do repertório. Se ela já estiver em um culto, marque como Inativo em vez de excluir.'),
          botao(m.sugestao ? 'Excluir sugestão' : 'Excluir música', excluirMusica, 'perigo')) : null)));
  atualizarPrevia(); verificarDuplicada();
  globalThis.scrollTo?.(0, 0);
}

// ---------- Completar cadastro ----------

function completarRepertorio() {
  const m = rep.fila[rep.pos];
  if (!m) {
    rep.tela = 'lista';
    desenharRepertorio();
    mensagem($('repertorio-resultado'), 'Pronto: todas as músicas da fila foram revisadas.');
    return;
  }
  const d = { tomSelecionado: tomDaMusica(m), primeiraNota: m.primeiraNota || '', referencia: m.referencia || '', titulo: m.titulo, cantor: m.cantor };
  let menor = d.tomSelecionado.endsWith('m');
  const erro = el('p', { class: 'erro', role: 'alert' });
  const tons = el('div', { class: 'rep-notas rep-tons', role: 'group', 'aria-label': 'Tom Diakonia' });
  const notas = el('div', { class: 'rep-notas', role: 'group', 'aria-label': 'Primeira nota' });
  const desenharTons = () => tons.replaceChildren(...NOTAS_REPERTORIO.map(([v]) => {
    const valor = v + (menor ? 'm' : '');
    return el('button', { type: 'button', 'aria-pressed': String(d.tomSelecionado === valor), onclick: () => { d.tomSelecionado = d.tomSelecionado === valor ? '' : valor; desenharTons(); } }, nomeNotaRep(valor));
  }));
  const desenharNotas = () => notas.replaceChildren(...NOTAS_REPERTORIO.map(([v]) => el('button', { type: 'button', 'aria-pressed': String(d.primeiraNota === v),
    onclick: () => { d.primeiraNota = d.primeiraNota === v ? '' : v; desenharNotas(); } }, nomeNotaRep(v))));
  desenharTons(); desenharNotas();
  const menorCaixa = el('input', { type: 'checkbox' });
  menorCaixa.checked = menor;
  menorCaixa.addEventListener('change', () => { menor = menorCaixa.checked; if (d.tomSelecionado) d.tomSelecionado = d.tomSelecionado.replace(/m$/, '') + (menor ? 'm' : ''); desenharTons(); });
  const avancar = () => { rep.pos++; desenharRepertorio(); };
  const salvar = el('button', { type: 'button', class: 'botao' }, rep.pos + 1 < rep.fila.length ? 'Salvar e próxima →' : 'Salvar e terminar');
  salvar.addEventListener('click', async () => {
    const corpo = {};
    if (d.tomSelecionado !== tomDaMusica(m)) corpo.tomSelecionado = d.tomSelecionado;
    if (d.primeiraNota !== (m.primeiraNota || '')) corpo.primeiraNota = d.primeiraNota;
    if (d.referencia !== (m.referencia || '')) corpo.referencia = d.referencia;
    salvar.disabled = true;
    try { if (Object.keys(corpo).length) await salvarCampoRepertorio(m, corpo); avancar(); }
    catch (err) { mensagem(erro, err.message, false); salvar.disabled = false; }
  });
  $('repertorio-tela').replaceChildren(
    el('div', { class: 'barra' }, el('button', { type: 'button', class: 'rep-voltar', onclick: () => { rep.tela = 'lista'; desenharRepertorio(); } }, '‹ Repertório'),
      el('h1', {}, 'Completar cadastro'), el('span', { class: 'dica' }, `${rep.pos + 1} de ${rep.fila.length}`), el('span', { class: 'espaco' }),
      botao('Abrir ficha completa', () => { rep.aberta = m.id; rep.tela = 'ficha'; desenharRepertorio(); })),
    el('div', { class: 'rep-progresso', 'aria-hidden': 'true' }, el('i', { style: `width:${Math.round(rep.pos / rep.fila.length * 100)}%` })),
    el('div', { class: 'rep-completar' },
      el('div', { class: 'rep-completar-campos' },
        el('div', {}, el('div', { class: 'rep-completar-titulo' }, m.titulo), el('p', { class: 'dica' }, `${m.cantor} · tom original ${m.tomOriginal || '—'}`)),
        el('div', {}, el('div', { class: 'rep-rotulo' }, 'Tom Diakonia ', el('label', { class: 'rep-menor' }, menorCaixa, ' menor')), tons),
        el('div', {}, el('div', { class: 'rep-rotulo' }, 'Primeira nota da voz'), notas)),
      el('div', {}, el('div', { class: 'rep-rotulo' }, 'Ouça enquanto preenche'), cartaoVideoRepertorio(d, () => {}, { compacto: true }))),
    erro,
    el('div', { class: 'barra rep-completar-acoes' }, el('span', { class: 'espaco' }), botao('Pular', avancar), salvar));
  globalThis.scrollTo?.(0, 0);
}

// ---------- Exportação de CSV ----------
// Mesmas colunas e separador (vírgula) que a importação lê: dá para editar na planilha e importar de volta.
// As colunas a mais (tom escolhido, 1ª nota, uso nas escalas) são só para consulta; a importação ignora.

const COLUNAS_CSV_REP = [
  ['Louvor', (m) => m.titulo], ['Cantor', (m) => m.cantor], ['Compositor', (m) => m.compositor], ['Ano', (m) => m.ano],
  ['Link Versão', (m) => m.referencia], ['Solicitado por', (m) => m.solicitadoPor], ['Observações', (m) => m.observacoes], ['Observações internas', (m) => m.observacoesInternas],
  ['Status', (m) => m.status || statusParaFiltro(m)], ['Tom Original', (m) => m.tomOriginal], ['Tom Diakonia', (m) => m.tomDiakonia],
  ['Tom escolhido', (m) => (m.tomSelecionado ? nomeTomRep(m.tomSelecionado) : '')], ['1ª nota', (m) => nomeNotaRep(m.primeiraNota)],
  ['Bpm', (m) => m.bpm],
  ['Última vez na escala', (m) => { const u = usoRep(m)?.ultima; return u ? `${u.slice(8, 10)}/${u.slice(5, 7)}/${u.slice(0, 4)}` : ''; }],
  ['Vezes em 12 meses', (m) => String(usoRep(m)?.vezes || 0)],
];

function gerarCsvRepertorio(lista) {
  const celula = (v, coluna) => {
    let t = String(v ?? '');
    // Ano, BPM e contagem de usos são numéricos; texto negativo nas outras colunas não é número.
    const numero = [3, 13, 15].includes(coluna) && /^-?\d+(?:[.,]\d+)?(?:[eE][+-]?\d+)?$/.test(t);
    if (!numero && /^[\s\x00-\x1f\x7f]*[=+\-@\t\r]/.test(t)) t = "'" + t;
    return /[",\r\n]/.test(t) || t !== t.trim() ? `"${t.replace(/"/g, '""')}"` : t;
  };
  const linhas = [COLUNAS_CSV_REP.map(([nome]) => nome), ...lista.map((m) => COLUNAS_CSV_REP.map(([, valor]) => valor(m)))];
  return '﻿' + linhas.map((l) => l.map(celula).join(',')).join('\r\n') + '\r\n';
}

function exportarCsvRepertorio(lista) {
  const hoje = new Date();
  const dia = `${hoje.getFullYear()}-${String(hoje.getMonth() + 1).padStart(2, '0')}-${String(hoje.getDate()).padStart(2, '0')}`;
  const url = URL.createObjectURL(new Blob([gerarCsvRepertorio(lista)], { type: 'text/csv;charset=utf-8' }));
  const a = el('a', { href: url, download: `repertorio-${dia}.csv` });
  document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 30000);
}

// ---------- Importação de CSV ----------

let csvRepertorio = '';
function abrirImportacaoRepertorio() {
  csvRepertorio = '';
  $('repertorio-arquivo').value = '';
  $('repertorio-previa').textContent = 'Selecione um arquivo CSV.';
  $('repertorio-preview-lista').replaceChildren();
  $('repertorio-confirmar').disabled = true;
  $('repertorio-erro').hidden = true;
  $('dlg-importar-repertorio').showModal();
}
$('repertorio-arquivo').addEventListener('change', async (e) => {
  const arquivo = e.target.files[0];
  csvRepertorio = '';
  $('repertorio-confirmar').disabled = true;
  if (!arquivo) return;
  try {
    if (arquivo.size > 2 * 1024 * 1024) throw new Error('CSV grande demais (limite de 2 MB).');
    csvRepertorio = await lerArquivoCsv(arquivo);
    const previa = await api('POST', '/api/repertorio/importar/previa', { csv: csvRepertorio });
    $('repertorio-previa').textContent = `${previa.novas} novas · ${previa.links} já cadastradas ganham o link do vídeo · ` +
      `${previa.repetidas} já cadastradas (não serão alteradas).`;
    $('repertorio-preview-lista').replaceChildren(...previa.musicas.map((m) =>
      el('p', {}, `${m.titulo} — ${m.cantor} · ${m.ativo ? 'Ativa' : 'Inativa'}`)));
    $('repertorio-confirmar').disabled = !previa.novas && !previa.links;
    $('repertorio-erro').hidden = true;
  } catch (err) {
    mensagem($('repertorio-erro'), err.message, false);
    $('repertorio-erro').hidden = false;
  }
});
$('dlg-importar-repertorio').querySelector('form').addEventListener('submit', async (e) => {
  if (e.submitter?.value === 'cancelar') return;
  e.preventDefault();
  $('repertorio-confirmar').disabled = true;
  try {
    const r = await api('POST', '/api/repertorio/importar', { csv: csvRepertorio });
    $('dlg-importar-repertorio').close();
    rep.tela = 'lista';
    await carregarRepertorio();
    mensagem($('repertorio-resultado'), `${r.importadas} músicas importadas; ${r.links} links preenchidos; ${r.repetidas} já cadastradas.`);
  } catch (err) {
    mensagem($('repertorio-erro'), err.message, false);
    $('repertorio-erro').hidden = false;
    $('repertorio-confirmar').disabled = false;
  }
});
