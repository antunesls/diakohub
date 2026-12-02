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
  function fechar() {
    geracao++;
    const antiga = janela;
    if (antiga) { antiga.close(); antiga.remove(); if (janela === antiga) janela = null; }
  }
  function abrir({ chamar, modo = 'minhas', podeSugerir = false, ativo = () => true }) {
    if (!ativo()) return;
    fechar();
    const versao = geracao, foco = document.activeElement;
    const dlg = janela = el('dialog', { className: 'tela-cheia', 'aria-labelledby': 'sug-louvor-cabecalho' });
    const valido = () => geracao === versao && janela === dlg && ativo();
    let leitura = 0;
    const titulo = el('h2', { id: 'sug-louvor-cabecalho' }), corpo = el('div', { className: 'culto-corpo' });
    dlg.append(el('div', { className: 'topo-tela' }, botao('Fechar', fechar), titulo), corpo);
    dlg.addEventListener('close', () => {
      if (janela !== dlg) return;
      geracao++; janela = null; dlg.remove(); foco?.focus();
    });
    document.body.append(dlg); dlg.showModal();
    async function minhas(aviso = '') {
      const rodada = ++leitura;
      titulo.textContent = 'Minhas sugestões';
      const carregando = el('p', { role: 'status' }, 'Carregando suas sugestões…');
      const acoes = el('div', { className: 'acoes' }, podeSugerir ? botao('Sugerir louvor', formulario) : null,
        botao('Atualizar status', () => minhas()));
      corpo.replaceChildren(...[acoes, aviso ? el('p', { role: 'status' }, aviso) : null, carregando].filter(Boolean));
      try {
        const lista = await chamar('/api/minha-escala/sugestoes');
        if (!valido() || rodada !== leitura) return;
        carregando.remove();
        if (!lista.length) { corpo.append(el('p', {}, 'Você ainda não enviou sugestões de louvor.')); return; }
        for (const m of lista) {
          const video = videoYoutube(m.referencia);
          corpo.append(el('article', { className: 'cartao' }, el('h3', {}, m.titulo), el('p', {}, m.cantor),
            el('span', { className: 'chip' + (m.situacao === 'Em análise' ? ' elaboracao' : '') }, m.situacao),
            el('p', { className: 'dica' }, 'Enviada em ', new Date(m.enviadaEm).toLocaleString('pt-BR')),
            m.justificativa ? el('p', { className: 'obs-escala' }, el('strong', {}, 'Resposta da comissão'), m.justificativa) : null,
            video ? el('a', { href: 'https://www.youtube.com/watch?v=' + encodeURIComponent(video), target: '_blank', rel: 'noopener noreferrer' }, 'Ver vídeo no YouTube ↗') : null));
        }
      } catch (err) {
        if (!valido() || rodada !== leitura) return;
        carregando.textContent = err.message;
        corpo.append(botao('Tentar novamente', () => minhas()));
      }
    }
    function formulario() {
      if (!valido() || !podeSugerir) return;
      leitura++;
      titulo.textContent = 'Sugerir louvor';
      const form = el('form', { noValidate: true }), campos = {};
      const campo = (chave, rotulo, limite, obrigatorio = false, linhas = 0) => {
        const input = el(linhas ? 'textarea' : 'input', { id: 'sug-louvor-' + chave, maxLength: limite, required: obrigatorio });
        if (linhas) input.rows = linhas;
        campos[chave] = input;
        return el('div', { className: 'campo' }, el('label', { htmlFor: input.id }, rotulo + (obrigatorio ? ' *' : ' (opcional)')), input);
      };
      const erro = el('p', { className: 'erro', role: 'alert' });
      const enviar = el('button', { type: 'submit', className: 'botao' }, 'Enviar sugestão');
      let enviando = false;
      form.append(el('p', { className: 'dica' }, 'Sua sugestão ficará Em análise. Somente depois da aprovação poderá entrar nas escalas. Campos com * são obrigatórios.'),
        campo('titulo', 'Nome da música', 120, true), campo('cantor', 'Cantor / intérprete', 120, true),
        campo('referencia', 'Link do vídeo no YouTube', 500, true), campo('compositor', 'Compositor(es)', 400),
        campo('tomOriginal', 'Tom original', 120), campo('observacoes', 'Observações / motivo da sugestão', 4000, false, 3),
        erro, el('div', { className: 'acoes' }, enviar, botao('Minhas sugestões', () => { if (!enviando) minhas(); })));
      campos.referencia.inputMode = 'url'; campos.referencia.placeholder = 'https://youtu.be/…';
      form.addEventListener('submit', async (evento) => {
        evento.preventDefault();
        if (enviando || !valido()) return;
        const dados = Object.fromEntries(Object.entries(campos).map(([c, input]) => [c, input.value.trim()]));
        if (!dados.titulo || !dados.cantor) { erro.textContent = 'Informe o nome da música e o intérprete.'; return; }
        const link = /^https:\/\//i.test(dados.referencia) ? dados.referencia : 'https://' + dados.referencia;
        const video = videoYoutube(link);
        if (!video) { erro.textContent = 'Informe um link válido de vídeo do YouTube.'; return; }
        dados.referencia = 'https://www.youtube.com/watch?v=' + encodeURIComponent(video);
        enviando = enviar.disabled = true; erro.textContent = '';
        try {
          await chamar('/api/minha-escala/sugestoes', dados);
          if (valido()) await minhas('Sugestão recebida! Acompanhe o status abaixo.');
        } catch (err) {
          if (valido()) { erro.textContent = err.message; enviando = enviar.disabled = false; }
        }
      });
      corpo.replaceChildren(form); campos.titulo.focus();
    }
    if (modo === 'nova' && podeSugerir) formulario(); else minhas();
  }
  return { abrir, fechar };
})();
