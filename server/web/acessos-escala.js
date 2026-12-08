'use strict';

// Aba "Acessos às escalas": quem serve em cada escala e a situação do acesso de cada pessoa.
// Dados: GET /api/acessos-escala/painel (pessoas + escalas) e GET /api/acessos-escala (contas, para vincular).

let painelAcesso = { escalas: [], pessoas: [] };
let membrosAcesso = [];
let usuariosAcesso = [];
const filtroAcesso = { escala: '', situacao: '', busca: '' };
const marcadosAcesso = new Set();

const SITUACOES_ACESSO = {
  nenhum: ['nao', 'Sem acesso'],
  aguardando: ['aviso', 'Aguardando 1º acesso'],
  ativo: ['ok', 'Com acesso'],
};

const semAcentoAcesso = (s) => (s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();

function preencherPessoas(select, pessoas) {
  select.replaceChildren(new Option('Escolha…', ''), ...pessoas.map((m) => new Option(m.nome, m.id)));
}

function pessoasFiltradasAcesso() {
  const busca = semAcentoAcesso(filtroAcesso.busca.trim());
  return painelAcesso.pessoas.filter((p) =>
    (!filtroAcesso.escala || p.escalas[filtroAcesso.escala]) &&
    (!filtroAcesso.situacao || (filtroAcesso.situacao === 'com' ? p.acesso !== 'nenhum' : p.acesso === filtroAcesso.situacao)) &&
    (!busca || semAcentoAcesso(p.nome).includes(busca)));
}

function quandoAcesso(iso) {
  if (!iso) return '';
  const dias = Math.floor((Date.now() - new Date(iso).getTime()) / 86400000);
  if (dias <= 0) return 'hoje';
  if (dias === 1) return 'ontem';
  return `há ${dias} dias`;
}

function pilulaAcesso(p) {
  const [classe, texto] = SITUACOES_ACESSO[p.acesso];
  const sub = p.acesso === 'ativo' ? (p.ultimoAcesso ? `último acesso ${quandoAcesso(p.ultimoAcesso)}` : 'ainda não entrou')
    : p.acesso === 'aguardando' ? (p.senhaVencida ? 'senha temporária vencida' : 'senha temporária') : '';
  return el('div', {}, el('span', { class: `acx-pill ${classe}` }, p.desativado ? 'Conta desativada' : texto),
    sub ? el('small', { class: 'dica', style: 'display:block' }, sub) : null);
}

function chipsEscalasAcesso(p) {
  return el('div', { class: 'acx-chips' }, painelAcesso.escalas.filter((e) => p.escalas[e.id]).map((e) =>
    el('span', { class: `acx-esc ${e.id}` }, e.nome, p.escalas[e.id].length ? el('small', {}, p.escalas[e.id].join(', ')) : null)));
}

function resumoEscalaAcesso(id) {
  const lista = painelAcesso.pessoas.filter((p) => p.escalas[id]);
  const ativos = lista.filter((p) => p.acesso === 'ativo').length;
  const aguardando = lista.filter((p) => p.acesso === 'aguardando').length;
  return { total: lista.length, ativos, aguardando, faltam: lista.length - ativos - aguardando };
}

function desenharAcessosEscala() {
  const cartoes = $('acx-cartoes');
  cartoes.replaceChildren(...painelAcesso.escalas.map((e) => {
    const r = resumoEscalaAcesso(e.id);
    const pct = (n) => (r.total ? (n * 100) / r.total : 0) + '%';
    return el('button', { type: 'button', class: `acx-cartao ${e.id}`, 'aria-pressed': filtroAcesso.escala === e.id ? 'true' : 'false',
      onclick: () => { filtroAcesso.escala = filtroAcesso.escala === e.id ? '' : e.id; desenharAcessosEscala(); } },
    el('span', { class: 'acx-cartao-topo' }, el('strong', {}, e.nome), el('span', { class: 'acx-num' }, String(r.total))),
    el('span', { class: 'acx-barra', 'aria-hidden': 'true' }, el('i', { class: 'ok', style: `width:${pct(r.ativos)}` }), el('i', { class: 'aviso', style: `width:${pct(r.aguardando)}` })),
    el('small', {}, `${r.ativos} com acesso · ${r.aguardando} aguardando · `, el('b', { class: r.faltam ? 'erro' : '' }, `${r.faltam} sem`)));
  }));

  const lista = pessoasFiltradasAcesso();
  const faltam = lista.filter((p) => p.acesso === 'nenhum');
  for (const id of [...marcadosAcesso]) if (!painelAcesso.pessoas.some((p) => p.id === id && p.acesso === 'nenhum')) marcadosAcesso.delete(id);
  const marcados = lista.filter((p) => marcadosAcesso.has(p.id)).length;
  $('acx-situacao').value = filtroAcesso.situacao;
  $('acx-limpar').hidden = !(filtroAcesso.escala || filtroAcesso.situacao || filtroAcesso.busca);
  $('acx-marcados').textContent = marcados === 1 ? '1 pessoa marcada' : `${marcados} pessoas marcadas`;
  $('acx-faltam-info').textContent = faltam.length ? ` · ${faltam.length} sem acesso nesta lista` : '';
  $('acx-marcar-faltam').disabled = !faltam.length;
  $('acx-criar-lote').disabled = !marcados;
  $('acx-criar-lote').textContent = `Criar acessos (${marcados})`;

  const corpo = $('acx-corpo');
  corpo.replaceChildren(...lista.map((p) => el('tr', {},
    el('td', {}, p.acesso === 'nenhum' ? el('input', { type: 'checkbox', 'aria-label': `Marcar ${p.nome}`, checked: marcadosAcesso.has(p.id) || null,
      onchange: (ev) => { ev.target.checked ? marcadosAcesso.add(p.id) : marcadosAcesso.delete(p.id); desenharAcessosEscala(); } }) : null),
    el('td', {}, el('b', {}, p.nome), p.login ? el('small', { class: 'dica', style: 'display:block' }, p.login) : null),
    el('td', {}, chipsEscalasAcesso(p)),
    el('td', {}, pilulaAcesso(p)),
    el('td', {}, p.perfilNome || (p.acesso !== 'nenhum' ? el('span', { class: 'dica' }, 'Conta própria') : el('span', { class: 'dica' }, '—'))),
    el('td', { class: 'acx-acoes' },
      p.acesso === 'nenhum' ? botao('Criar acesso', () => dialogoCriarAcessos([p.id]), 'pequeno') : null,
      p.soIntegrante ? botao('Nova senha e enviar', () => dialogoNovaSenha(p), 'secundario pequeno') : null))));
  if (!lista.length) corpo.replaceChildren(el('tr', {}, el('td', { colspan: 6, class: 'dica' },
    painelAcesso.pessoas.length ? 'Ninguém neste filtro.' : 'Ninguém serve em escalas ainda. Ponha o ministério na ficha do membro ou escale a pessoa em um culto.')));
}

function janelaAcesso(titulo) {
  const dlg = el('dialog', { class: 'casa-dialogo acx-dialogo' });
  const corpo = el('div', { class: 'dialogo-coluna' }, el('h2', {}, titulo));
  dlg.append(corpo);
  document.body.append(dlg);
  dlg.addEventListener('close', () => dlg.remove(), { once: true });
  dlg.showModal();
  return { dlg, corpo };
}

function linkWhatsAppAcesso(r) {
  return 'https://api.whatsapp.com/send/?' + (r.whatsapp ? 'phone=' + r.whatsapp + '&' : '') + 'text=' + encodeURIComponent(r.mensagemAcesso || '');
}

/** Resultado de acessos criados: um texto pronto por pessoa. */
function mostrarEntregasAcesso(janela, entregas, titulo) {
  const { dlg, corpo } = janela;
  corpo.replaceChildren(el('h2', {}, titulo || (entregas.length === 1 ? 'Acesso criado' : `${entregas.length} acessos criados`)),
    el('p', { class: 'dica' }, 'As senhas só aparecem agora e valem por 7 dias. Envie o texto de cada pessoa; no primeiro acesso ela cria a própria senha.'));
  const status = el('p', { role: 'status' });
  const lista = el('div', { class: 'acx-entregas' });
  for (const { nome, login, r } of entregas) {
    lista.append(el('div', { class: 'acx-entrega' },
      el('div', {}, el('b', {}, nome), el('small', { class: 'dica', style: 'display:block' }, 'usuário ', el('code', {}, login), ' · senha ', el('code', {}, r.senhaTemporaria))),
      el('div', { class: 'acx-acoes' },
        el('a', { class: 'botao pequeno', target: '_blank', rel: 'noopener', href: linkWhatsAppAcesso(r) }, r.whatsapp ? 'WhatsApp' : 'Escolher no WhatsApp'),
        botao('Copiar', async () => {
          try { await navigator.clipboard.writeText(r.mensagemAcesso); mensagem(status, `Texto de ${nome} copiado.`); }
          catch { mensagem(status, 'Não deu para copiar neste navegador.', false); }
        }))));
  }
  corpo.append(lista, status, el('div', { class: 'dialogo-acoes' },
    entregas.length > 1 ? botao('Copiar todos os textos', async () => {
      try {
        await navigator.clipboard.writeText(entregas.map((e) => `${e.nome}\n${e.r.mensagemAcesso}`).join('\n\n———\n\n'));
        mensagem(status, 'Todos os textos copiados, um por pessoa.');
      } catch { mensagem(status, 'Não deu para copiar neste navegador.', false); }
    }) : null,
    botao('Concluir', () => dlg.close(), '')));
}

/** Revisa os logins sugeridos e cria os acessos (um pedido por pessoa; a falha de uma não para as outras). */
function dialogoCriarAcessos(ids) {
  const pessoas = ids.map((id) => painelAcesso.pessoas.find((p) => p.id === id)).filter(Boolean);
  if (!pessoas.length) return;
  const janela = janelaAcesso(pessoas.length === 1 ? `Criar acesso de ${pessoas[0].nome}` : `Criar ${pessoas.length} acessos`);
  const { dlg, corpo } = janela;
  const entradas = new Map();
  const lista = el('div', { class: 'acx-revisao' });
  for (const p of pessoas) {
    const campo = el('input', { value: p.loginSugerido || '', required: true, autocomplete: 'off', 'aria-label': `Usuário de ${p.nome}` });
    entradas.set(p.id, campo);
    lista.append(el('div', { class: 'acx-linha-login' },
      el('div', {}, el('b', {}, p.nome), chipsEscalasAcesso(p)),
      campo,
      p.whatsapp ? el('span', { class: 'acx-pill ok' }, 'WhatsApp ok') : el('span', { class: 'acx-pill aviso' }, 'Sem WhatsApp')));
  }
  const erro = el('p', { role: 'alert', class: 'erro' });
  const criar = el('button', { type: 'button', class: 'botao' }, pessoas.length === 1 ? 'Criar acesso' : `Criar ${pessoas.length} acessos`);
  corpo.append(el('p', { class: 'dica' }, 'Confira o usuário de cada pessoa (nome.sobrenome). Ela recebe uma senha temporária e cria a própria no primeiro acesso.'),
    lista, erro, el('div', { class: 'dialogo-acoes' }, botao('Cancelar', () => dlg.close(), 'secundario'), criar));
  criar.addEventListener('click', async () => {
    criar.disabled = true; erro.textContent = '';
    const feitos = []; const falhas = [];
    for (const p of pessoas) {
      const login = entradas.get(p.id).value.trim();
      try {
        const r = await api('POST', '/api/acessos-escala', { membroId: p.id, nome: p.nome, login });
        feitos.push({ nome: p.nome, login: r.usuario.login, r });
        marcadosAcesso.delete(p.id);
      } catch (err) { falhas.push(`${p.nome}: ${err.message}`); }
    }
    await carregarAcessosEscala();
    if (feitos.length) {
      mostrarEntregasAcesso(janela, feitos);
      if (falhas.length) corpo.querySelector('.acx-entregas').after(el('p', { class: 'erro', role: 'alert' }, 'Não criados: ' + falhas.join(' · ')));
    } else { erro.textContent = falhas.join(' · '); criar.disabled = false; }
  });
}

function dialogoNovaSenha(p) {
  const janela = janelaAcesso(`Nova senha para ${p.nome}?`);
  const { dlg, corpo } = janela;
  const erro = el('p', { role: 'alert', class: 'erro' });
  const gerar = el('button', { type: 'button', class: 'botao' }, 'Gerar senha nova');
  corpo.append(el('p', {}, 'A sessão atual da pessoa será encerrada e o texto com a senha nova aparece para você enviar.'),
    erro, el('div', { class: 'dialogo-acoes' }, botao('Agora não', () => dlg.close(), 'secundario'), gerar));
  gerar.addEventListener('click', async () => {
    gerar.disabled = true;
    try {
      const r = await api('POST', `/api/acessos-escala/${encodeURIComponent(p.usuarioId)}/senha`);
      mostrarEntregasAcesso(janela, [{ nome: p.nome, login: p.login, r }], 'Senha nova gerada');
      await carregarAcessosEscala();
    } catch (err) { erro.textContent = err.message; gerar.disabled = false; }
  });
}

async function carregarAcessosEscala() {
  try {
    [painelAcesso, membrosAcesso, { usuarios: usuariosAcesso }] = await Promise.all([
      api('GET', '/api/acessos-escala/painel'), api('GET', '/api/membros'), api('GET', '/api/acessos-escala'),
    ]);
    const disponiveis = membrosAcesso.filter((m) => !usuariosAcesso.some((u) => u.membroId === m.id));
    preencherPessoas($('acesso-pastor-membro'), disponiveis);
    // O servidor só lista contas da Minha escala (quem consulta a própria escala, sem administrar acessos).
    $('acesso-pastor').replaceChildren(new Option('Escolha…', ''),
      ...usuariosAcesso.filter((u) => (u.perfis || [u.perfil]).join() !== 'integrante' && !u.membroId)
        .map((u) => new Option(`${u.nome} (${u.login}) · ${u.perfilNome || u.perfil}`, u.id)));
    desenharAcessosEscala();
  } catch (err) { mensagem($('acx-resultado'), err.message, false); }
}

carregar.acessos = carregarAcessosEscala;

$('acx-busca').addEventListener('input', (e) => { filtroAcesso.busca = e.target.value; desenharAcessosEscala(); });
$('acx-situacao').addEventListener('change', (e) => { filtroAcesso.situacao = e.target.value; desenharAcessosEscala(); });
$('acx-limpar').addEventListener('click', () => {
  filtroAcesso.escala = filtroAcesso.situacao = filtroAcesso.busca = '';
  $('acx-busca').value = '';
  desenharAcessosEscala();
});
$('acx-marcar-faltam').addEventListener('click', () => {
  for (const p of pessoasFiltradasAcesso()) if (p.acesso === 'nenhum') marcadosAcesso.add(p.id);
  desenharAcessosEscala();
});
$('acx-criar-lote').addEventListener('click', () => dialogoCriarAcessos(pessoasFiltradasAcesso().filter((p) => marcadosAcesso.has(p.id)).map((p) => p.id)));

$('form-vinculo-escala').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('POST', '/api/acessos-escala/vincular', { usuarioId: $('acesso-pastor').value, membroId: $('acesso-pastor-membro').value });
    await carregarAcessosEscala();
    mensagem($('vinculo-resultado'), 'Conta vinculada. A pessoa já pode entrar com a senha atual.');
  } catch (err) { mensagem($('vinculo-resultado'), err.message, false); }
});
