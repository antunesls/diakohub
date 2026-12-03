// Sugestões do integrante: não consulta o repertório interno nem dados de outras pessoas.
globalThis.SugestoesLouvor = (() => {
  let janela = null, geracao = 0;
  const el = (tag, props = {}, ...filhos) => {
    const no = document.createElement(tag);
    for (const [chave, valor] of Object.entries(props)) {
      if (chave.startsWith('on')) no.addEventListener(chave.slice(2), valor);
      else if (chave.startsWith('aria-')) no.setAttribute(chave, valor);
      else no[chave] = valor;
    }
    no.append(...filhos.flat(Infinity).filter((v) => v !== null && v !== undefined && v !== false));
    return no;
  };
  const botao = (texto, acao) => el('button', { type: 'button', className: 'botao secundario pequeno', onclick: acao }, texto);
  const icone = (caminho) => {
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    for (const [chave, valor] of Object.entries({ width: '20', height: '20', viewBox: '0 0 24 24', fill: 'none',
      stroke: 'currentColor', 'stroke-width': '2', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(chave, valor);
    const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    path.setAttribute('d', caminho); svg.append(path);
    return svg;
  };
  function fechar() {
    geracao++;
    const antiga = janela;
    if (antiga) { antiga.close(); antiga.remove(); if (janela === antiga) janela = null; }
  }
  function abrir({ chamar, modo = 'minhas', podeSugerir = false, ativo = () => true }) {
    if (!ativo()) return;
    fechar();
    const versao = geracao, foco = document.activeElement;
    const dlg = janela = el('dialog', { className: 'tela-cheia sugestoes-louvor', 'aria-labelledby': 'sug-louvor-cabecalho' });
    const valido = () => geracao === versao && janela === dlg && ativo();
    let leitura = 0, etapa = 0, enviando = false;
    let campos = {}, rascunho = {}, listaAtual = [], filtro = 'Todas', busca = '', atualizado = '';
    const capturar = () => { for (const [chave, input] of Object.entries(campos)) rascunho[chave] = input.value; };
    const titulo = el('h2', { id: 'sug-louvor-cabecalho' }), corpo = el('div', { className: 'culto-corpo' });
    const acao = el('div', { className: 'sug-topo-acao' });
    const acoesTopo = el('div', { className: 'sug-topo-acoes' }, acao,
      el('button', { type: 'button', className: 'sug-fechar', 'aria-label': 'Fechar', onclick: fechar }, icone('M6 6l12 12M18 6L6 18')));
    const topo = el('div', { className: 'topo-tela' }, titulo, acoesTopo);
    const rodape = el('div', { className: 'sug-nova-rodape', hidden: true });
    const acaoTopo = (no) => {
      acao.replaceChildren(...(no ? [no] : []));
      titulo.className = ''; topo.replaceChildren(titulo, acoesTopo);
      rodape.hidden = true; rodape.replaceChildren();
    };
    const sugerir = (classe = '') => el('button', { type: 'button', className: 'botao' + (classe ? ' ' + classe : ''), onclick: formulario }, 'Sugerir louvor');
    const topoMinhas = () => {
      titulo.textContent = 'Minhas sugestões';
      acaoTopo(podeSugerir ? sugerir('sug-nova-topo') : null);
      if (podeSugerir) { rodape.append(sugerir()); rodape.hidden = false; }
    };
    dlg.append(topo, corpo, rodape);
    dlg.addEventListener('close', () => {
      if (janela !== dlg) return;
      geracao++; janela = null; dlg.remove(); foco?.focus();
    });
    document.body.append(dlg); dlg.showModal();
    async function minhas(aviso = '') {
      const rodada = ++leitura;
      topoMinhas();
      const carregando = el('p', { role: 'status' }, 'Carregando suas sugestões…');
      capturar(); campos = {};
      const estado = el('div', { className: 'sug-historico' }, aviso ? el('p', { className: 'sug-sucesso', role: 'status' }, aviso) : null, carregando);
      corpo.replaceChildren(estado);
      try {
        const lista = await chamar('/api/minha-escala/sugestoes');
        if (!valido() || rodada !== leitura) return;
        carregando.remove();
        atualizado = new Date().toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
        listaAtual = lista; historico(aviso);
      } catch (err) {
        if (!valido() || rodada !== leitura) return;
        carregando.textContent = err.message;
        estado.append(botao('Tentar novamente', () => minhas()));
      }
    }
    const classeSituacao = (m) => m.situacao === 'Aprovada' ? 'aprovada' : m.situacao === 'Não aprovada' ? 'recusada' : 'analise';
    const situacao = (m) => el('span', { className: 'sug-status ' + classeSituacao(m) }, m.situacao);
    function historico(aviso = '') {
      topoMinhas();
      const resultados = el('div', { className: 'sug-resultados' });
      const pesquisa = el('input', { id: 'sug-louvor-busca', type: 'search', value: busca, placeholder: 'Buscar por música ou intérprete', oninput: () => { busca = pesquisa.value; filtrar(); } });
      const filtros = el('div', { className: 'sug-filtros', role: 'group', 'aria-label': 'Filtrar sugestões' });
      const contagens = { Todas: listaAtual.length };
      for (const m of listaAtual) contagens[m.situacao] = (contagens[m.situacao] || 0) + 1;
      const botoes = [];
      for (const [valor, texto] of [['Todas', 'Todas'], ['Em análise', 'Em análise'], ['Aprovada', 'Aprovadas'], ['Não aprovada', 'Não aprovadas']]) {
        const b = botao([texto, ' ', el('b', { className: 'sug-qtd' }, String(contagens[valor] || 0))], () => { filtro = valor; filtrar(); });
        botoes.push([b, valor]); filtros.append(b);
      }
      function filtrar() {
        for (const [b, valor] of botoes) b.setAttribute('aria-pressed', String(filtro === valor));
        const termo = busca.trim().toLocaleLowerCase('pt-BR');
        const lista = listaAtual.filter(m => (filtro === 'Todas' || m.situacao === filtro) && (m.titulo + ' ' + m.cantor).toLocaleLowerCase('pt-BR').includes(termo));
        resultados.replaceChildren();
        for (const m of lista) {
          const abrirDetalhe = el('button', { type: 'button', className: 'sug-abrir', 'aria-label': m.titulo + ' — ' + m.cantor, onclick: () => detalhe(m) },
            el('strong', {}, m.titulo), el('span', { className: 'sug-sub' }, m.cantor, el('span', { className: 'sug-data' }, ' · enviada em ' + new Date(m.enviadaEm).toLocaleDateString('pt-BR'))));
          resultados.append(el('article', { className: 'sug-item' }, abrirDetalhe, situacao(m), icone('M9 6l6 6-6 6')));
        }
        if (!listaAtual.length) resultados.append(el('p', { role: 'status' }, 'Você ainda não enviou sugestões de louvor.'),
          podeSugerir ? sugerir('sug-nova-vazio') : null);
        else if (!lista.length) resultados.append(el('p', { role: 'status' }, 'Nenhuma sugestão encontrada. Tente outro nome ou altere o filtro.'));
      }
      const atualizar = botao('Atualizar', () => minhas()); atualizar.className = 'sug-link';
      corpo.replaceChildren(el('div', { className: 'sug-historico' },
        aviso ? el('p', { className: 'sug-sucesso', role: 'status' }, aviso) : null,
        el('label', { htmlFor: pesquisa.id, className: 'so-leitor' }, 'Buscar suas sugestões'), pesquisa,
        el('div', { className: 'sug-filtros-linha' }, filtros,
          el('div', { className: 'sug-atualizacao' }, el('span', {}, 'Atualizado às ' + atualizado), atualizar)), resultados,
        el('p', { className: 'dica' }, 'Aqui aparecem apenas as suas sugestões.')));
      filtrar();
    }
    function detalhe(m) {
      acaoTopo(null); titulo.textContent = 'Detalhe da sugestão'; titulo.className = 'so-leitor';
      const voltar = el('button', { type: 'button', className: 'sug-link', 'aria-label': 'Voltar à lista', onclick: () => historico() }, '‹ Minhas sugestões');
      topo.replaceChildren(voltar, titulo, acoesTopo);
      const video = videoYoutube(m.referencia);
      const cabecalho = el('h3', { tabIndex: -1 }, m.titulo);
      const data = (valor) => new Date(valor).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
      const ficha = el('dl', { className: 'sug-ficha' });
      for (const [rotulo, valor] of [['Compositor(es)', m.compositor], ['Tom original', m.tomOriginal],
        ['Vídeo', video ? el('a', { href: 'https://www.youtube.com/watch?v=' + encodeURIComponent(video), target: '_blank', rel: 'noopener noreferrer' }, 'Abrir no YouTube ↗') : null]]) {
        if (valor) ficha.append(el('div', {}, el('dt', {}, rotulo), el('dd', {}, valor)));
      }
      corpo.replaceChildren(el('section', { className: 'sug-detalhe' },
        el('div', { className: 'sug-detalhe-cabeca' }, el('div', {}, cabecalho, el('p', {}, m.cantor)), situacao(m)),
        el('ol', { className: 'sug-passos ' + classeSituacao(m) },
          el('li', { className: 'concluida' }, el('strong', {}, 'Enviada'), el('span', {}, data(m.enviadaEm))),
          el('li', { className: 'concluida' }, el('strong', {}, 'Com a comissão'), el('span', {}, 'Em análise')),
          el('li', { className: m.situacao === 'Em análise' ? '' : 'concluida' }, el('strong', {}, m.situacao === 'Em análise' ? 'Aguardando' : m.situacao),
            el('span', {}, m.situacao === 'Em análise' ? 'A análise será feita pela comissão.' : m.avaliadaEm ? data(m.avaliadaEm) : 'Análise concluída'))),
        m.justificativa ? el('div', { className: 'sug-resposta ' + classeSituacao(m) }, el('strong', {}, 'Resposta da comissão'), el('p', {}, m.justificativa)) :
          el('p', { className: 'sug-nota' }, m.situacao === 'Em análise' ? 'Ainda não há uma resposta. A comissão vai avaliar a música antes de incluí-la no repertório.' : 'Acompanhe a situação da sugestão por aqui.'),
        ficha.children.length ? ficha : null,
        m.observacoes ? el('div', { className: 'sug-observacoes' }, el('span', { className: 'dica' }, 'Sua observação'), el('p', {}, m.observacoes)) : null));
      cabecalho.focus();
    }
    function formulario() {
      if (!valido() || !podeSugerir || enviando) return;
      capturar(); campos = {};
      leitura++;
      titulo.textContent = 'Sugerir louvor';
      const form = el('form', { noValidate: true, className: 'sug-wizard-corpo' });
      const campo = (chave, rotulo, limite, obrigatorio = false, linhas = 0) => {
        const input = el(linhas ? 'textarea' : 'input', { id: 'sug-louvor-' + chave, type: 'text', value: rascunho[chave] || '', maxLength: limite, required: obrigatorio });
        if (linhas) input.rows = linhas;
        campos[chave] = input;
        return el('div', { className: 'campo' }, el('label', { htmlFor: input.id }, rotulo + (obrigatorio ? ' *' : ' (opcional)')), input);
      };
      const erro = el('p', { id: 'sug-louvor-erro', className: 'erro', role: 'alert', hidden: true });
      const mostrarErro = (msg) => { erro.textContent = msg; erro.hidden = !msg; };
      const avisoVideo = el('p', { className: 'dica', role: 'status' });
      const enviar = el('button', { type: 'submit', className: 'botao' }, etapa === 2 ? 'Enviar sugestão' : 'Continuar');
      const etapas = ['A música', 'Seu contexto', 'Conferir e enviar'];
      const passos = el('ol');
      etapas.forEach((texto, i) => passos.append(el('li', { className: i === etapa ? 'atual' : i < etapa ? 'concluida' : '', ...(i === etapa ? { 'aria-current': 'step' } : {}) }, el('span', {}, i < etapa ? '✓' : String(i + 1)), texto)));
      const lateral = el('aside', { className: 'sug-wizard-lateral', 'aria-label': 'Etapas da sugestão' }, el('span', { className: 'sug-simbolo', 'aria-hidden': 'true' }, '♫'),
        el('h3', {}, 'Uma nova voz no repertório.'), el('p', {}, 'Uma sugestão bem apresentada ajuda a comissão a conhecer a sua ideia.'), passos,
        el('small', {}, 'A análise é feita pela comissão.'));
      const heading = el('h3', { tabIndex: -1 }, ['Vamos conhecer a música', 'Conte um pouco mais', 'Tudo certo para enviar?'][etapa]);
      const historicoBotao = botao('Minhas sugestões', () => { if (!enviando) minhas(); });
      historicoBotao.className = 'sug-link'; acaoTopo(historicoBotao);
      form.append(el('div', { className: 'sug-wizard-topo' }, el('span', { className: 'sug-etapa' }, `Etapa ${etapa + 1} de 3`),
        el('div', { className: 'sug-progresso', 'aria-hidden': 'true' }, el('span', { style: `width: ${[33, 66, 100][etapa]}%` }))), heading,
        el('p', { className: 'dica' }, ['Cole o link do vídeo: o nome e o intérprete são preenchidos sozinhos. Os três campos são obrigatórios.', 'Estas informações são opcionais. Pode continuar sem preencher, se preferir.', 'Confira os dados antes de enviar para análise.'][etapa]));
      if (etapa === 0) {
        form.append(campo('referencia', 'Link do vídeo no YouTube', 500, true), avisoVideo,
          el('div', { className: 'sug-par' }, campo('titulo', 'Nome da música', 120, true), campo('cantor', 'Cantor / intérprete', 120, true)));
        campos.referencia.inputMode = 'url'; campos.referencia.placeholder = 'https://youtu.be/…';
        // Mesmo comportamento da ficha do repertório: o link preenche o que ainda está vazio.
        let videoLido = videoYoutube(/^https:\/\//i.test(rascunho.referencia || '') ? rascunho.referencia : 'https://' + (rascunho.referencia || ''));
        async function buscarVideo() {
          if (enviando || !valido()) return;
          const link = campos.referencia.value.trim();
          const id = videoYoutube(/^https:\/\//i.test(link) ? link : 'https://' + link);
          if (!id || id === videoLido) return;
          videoLido = id;
          if (campos.titulo.value.trim() && campos.cantor.value.trim()) return;
          avisoVideo.textContent = 'Buscando dados do vídeo…';
          avisoVideo.className = 'dica';
          try {
            const info = await chamar('/api/minha-escala/sugestoes/youtube?link=' + encodeURIComponent(link));
            if (!valido() || etapa !== 0 || campos.referencia.value.trim() !== link) return;
            let preencheu = false;
            for (const chave of ['titulo', 'cantor']) {
              if (info?.[chave] && !campos[chave].value.trim()) { campos[chave].value = info[chave]; preencheu = true; }
            }
            avisoVideo.textContent = preencheu
              ? `Preenchido pelo vídeo “${info.tituloVideo}”${info.canal ? ` (canal ${info.canal})` : ''}. Confira antes de enviar.`
              : '';
            avisoVideo.className = preencheu ? 'sug-ok' : 'dica';
          } catch (_) {
            if (valido() && etapa === 0) avisoVideo.textContent = 'Não deu para ler o vídeo. Preencha o nome e o intérprete à mão.';
          }
        }
        campos.referencia.addEventListener('input', buscarVideo);
        campos.referencia.addEventListener('change', buscarVideo);
      } else if (etapa === 1) {
        form.append(campo('compositor', 'Compositor(es)', 400), campo('tomOriginal', 'Tom original', 120), campo('observacoes', 'Observações / motivo da sugestão', 4000, false, 3));
      } else {
        const resumo = el('div', { className: 'sug-revisao' }, el('h4', {}, rascunho.titulo), el('p', {}, rascunho.cantor));
        for (const [chave, rotulo] of [['referencia', 'Vídeo do YouTube'], ['compositor', 'Compositor(es)'], ['tomOriginal', 'Tom original'], ['observacoes', 'Observações']]) {
          resumo.append(el('div', {}, el('strong', {}, rotulo), el('p', {}, rascunho[chave] || 'Não informado')));
        }
        form.append(resumo, el('p', { className: 'sug-nota' }, 'Sua sugestão ficará Em análise. Somente depois da aprovação poderá entrar nas escalas.'));
      }
      const voltar = etapa ? botao('Voltar', () => { if (!enviando) { capturar(); etapa--; formulario(); } }) : null;
      form.append(erro, el('div', { className: 'sug-wizard-acoes' }, voltar, enviar));
      function validar(dados) {
        let chave = '';
        const link = /^https:\/\//i.test(dados.referencia) ? dados.referencia : 'https://' + dados.referencia;
        const video = videoYoutube(link);
        if (!video) { chave = 'referencia'; mostrarErro('Informe um link válido de vídeo do YouTube.'); }
        else {
          dados.referencia = 'https://www.youtube.com/watch?v=' + encodeURIComponent(video);
          if (!dados.titulo || !dados.cantor) {
            chave = !dados.titulo ? 'titulo' : 'cantor';
            mostrarErro('Informe o nome da música e o intérprete.');
          }
        }
        if (!chave) return true;
        campos[chave]?.setAttribute('aria-invalid', 'true'); campos[chave]?.setAttribute('aria-describedby', erro.id); campos[chave]?.focus();
        return false;
      }
      async function avancar(evento) {
        evento.preventDefault();
        if (enviando || !valido()) return;
        mostrarErro('');
        capturar();
        const dados = Object.fromEntries(['titulo', 'cantor', 'referencia', 'compositor', 'tomOriginal', 'observacoes'].map(c => [c, (rascunho[c] || '').trim()]));
        if (etapa !== 1 && !validar(dados)) return;
        if (etapa < 2) { etapa++; formulario(); return; }
        enviando = enviar.disabled = true;
        enviar.textContent = 'Enviando…'; historicoBotao.disabled = true; if (voltar) voltar.disabled = true;
        try {
          await chamar('/api/minha-escala/sugestoes', dados);
          if (valido()) { campos = {}; rascunho = {}; etapa = 0; enviando = false; await minhas('Sugestão recebida! Acompanhe o status abaixo.'); }
        } catch (err) {
          if (valido()) { mostrarErro(err.message); enviando = enviar.disabled = false; enviar.textContent = 'Enviar sugestão'; historicoBotao.disabled = false; if (voltar) voltar.disabled = false; }
        }
      }
      form.addEventListener('submit', avancar);
      // O submit nativo também atende Enter; o botão não recebe um segundo handler.
      corpo.replaceChildren(el('div', { className: 'sug-wizard' }, lateral, form)); heading.focus();
    }
    if (modo === 'nova' && podeSugerir) formulario(); else minhas();
  }
  return { abrir, fechar };
})();
