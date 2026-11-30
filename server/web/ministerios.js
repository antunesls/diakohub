'use strict';
// Painel › Ministérios: tabela de todos os ministérios (com busca e filtro) e uma gaveta à direita
// para criar, editar, excluir e mudar quem participa. Quem participa decide quem vê as atas do
// ministério (server/lib/ministerios.dart).

const MN_CORES = ['#1f5f5b', '#b5562f', '#9a7a22', '#5e7a3a', '#7a4a7a', '#2f4f7a', '#b0475f', '#5a6470'];

let ministeriosLista = [];
let ministeriosMembros = null;
let ministerioAberto = null; // id na gaveta, 'novo' ou null

const mnChave = (s) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').trim().toLowerCase().replace(/\s+/g, ' ');
const mnQtd = (n, um, varios) => `${n} ${n === 1 ? um : varios}`;

async function carregarMinisterios() {
  try {
    const r = await api('GET', '/api/ministerios');
    ministeriosLista = r.ministerios;
    desenharListaMinisterios();
    desenharSemCadastro(r.semCadastro || []);
    if (ministerioAberto && ministerioAberto !== 'novo') {
      if (ministeriosLista.some((m) => m.id === ministerioAberto)) await abrirMinisterio(ministerioAberto);
      else fecharGavetaMinisterio();
    }
  } catch (e) { mensagem($('ministerios-resultado'), e.message, false); }
}

function ministeriosFiltrados() {
  const k = mnChave($('mn-busca').value);
  const filtro = $('mn-filtro').value;
  return ministeriosLista.filter((m) =>
    (!k || mnChave(m.nome).includes(k) || mnChave(m.descricao).includes(k)) &&
    (filtro === 'fixos' ? m.fixo : filtro === 'outros' ? !m.fixo : filtro === 'semlider' ? !m.lider && !m.liderMinisterio : filtro === 'vazios' ? !m.pessoas : true));
}

function desenharListaMinisterios() {
  const itens = ministeriosFiltrados();
  const traco = () => el('span', { class: 'dica' }, '—');
  $('mn-linhas').replaceChildren(...itens.map((m) => el('tr', {},
    el('td', {}, el('div', { class: 'mn-nome' },
      el('span', { class: 'mn-ponto', style: m.cor ? `background:${m.cor}` : null }),
      el('div', {}, el('strong', {}, m.nome, m.fixo ? el('span', { class: 'mn-tag' }, 'fixo') : null),
        el('small', { title: m.descricao || null }, m.descricao || 'Sem descrição'),
        m.lidera && m.lidera.length ? el('small', {}, 'Lidera: ' + m.lidera.join(', ')) : null))),
    el('td', {}, celulaLideranca(m)),
    el('td', { class: 'n' }, String(m.pessoas)),
    el('td', { class: 'n' }, String(m.atas)),
    el('td', { class: 'n' }, String(m.bens)),
    el('td', {}, m.reuniao || traco()),
    el('td', { style: 'text-align:right' }, botao('Editar', () => abrirMinisterio(m.id), 'secundario pequeno')))),
  ...(itens.length ? [] : [el('tr', {}, el('td', { colspan: '7', class: 'mn-vazio' },
    ministeriosLista.length ? 'Nenhum ministério com essa busca ou filtro.' : 'Nenhum ministério ainda.'))]));
}

const mnPrimeiros = (pessoas) => {
  const n = pessoas.map((p) => String(p.nome).split(' ')[0]);
  return n.length <= 1 ? n.join('') : n.slice(0, -1).join(', ') + ' e ' + n[n.length - 1];
};

/** Liderança na tabela: uma pessoa, ou o grupo (outro ministério) com os primeiros nomes. */
function celulaLideranca(m) {
  if (m.liderMinisterio) {
    return el('div', { style: 'display:flex;flex-direction:column' },
      el('strong', {}, '→ ' + m.liderMinisterioNome),
      el('small', { class: 'dica', style: 'font-size:12.5px' }, (m.liderGrupo || []).length ? mnPrimeiros(m.liderGrupo) : 'Grupo sem pessoas'));
  }
  return m.liderNome || el('span', { class: 'dica' }, 'Sem liderança');
}

/** Nomes escritos nos cadastros de membros que ainda não são ministérios (importação, cadastro pelo link). */
function desenharSemCadastro(lista) {
  const caixa = $('ministerios-sem-cadastro');
  caixa.hidden = !lista.length;
  caixa.replaceChildren(
    el('h3', { style: 'font-size:15px;margin:18px 0 6px' }, 'Nos cadastros, mas sem ministério criado'),
    el('p', { class: 'dica', style: 'margin:0 0 8px' }, 'Essas pessoas não entram nas atas de nenhum ministério até o nome virar um ministério.'),
    ...lista.map((s) => el('div', { style: 'display:flex;align-items:center;gap:8px;margin-bottom:6px' },
      el('span', { style: 'flex:1' }, `${s.nome} (${mnQtd(s.pessoas, 'pessoa', 'pessoas')})`),
      botao('Criar ministério', async () => {
        try {
          await api('POST', '/api/ministerios', { nome: s.nome });
          mensagem($('ministerios-resultado'), `Ministério ${s.nome} criado com as pessoas que já o tinham no cadastro.`);
          await carregarMinisterios();
        } catch (e) { mensagem($('ministerios-resultado'), e.message, false); }
      }))));
}

function fecharGavetaMinisterio() {
  ministerioAberto = null;
  const g = $('mn-gaveta');
  if (g.open) g.close();
}

function mostrarGaveta(titulo, cor, ...conteudo) {
  $('mn-gaveta-titulo').replaceChildren(...[cor ? el('span', { class: 'mn-ponto', style: `background:${cor};width:14px;height:14px` }) : null, titulo].filter(Boolean));
  $('mn-gaveta-corpo').replaceChildren(...conteudo.filter(Boolean));
  const g = $('mn-gaveta');
  if (!g.open) g.showModal();
}

/** Formulário de dados do ministério; [m] null = novo. */
function formMinisterio(m) {
  const novo = !m;
  let cor = m ? m.cor || '' : MN_CORES[ministeriosLista.length % MN_CORES.length];
  const saida = el('p', { role: 'status' });
  const nome = el('input', { type: 'text', id: 'mn-f-nome', maxlength: '60', required: true, value: m ? m.nome : '', disabled: m && m.fixo, placeholder: 'ex.: Intercessão' });
  const descricao = el('textarea', { id: 'mn-f-descricao', maxlength: '300', rows: '3', placeholder: 'Para que serve, quem procurar…' });
  descricao.value = m ? m.descricao || '' : '';
  const reuniao = el('input', { type: 'text', id: 'mn-f-reuniao', maxlength: '60', value: m ? m.reuniao || '' : '', placeholder: 'ex.: Quinta, 20h' });
  const grupos = ministeriosLista.filter((x) => !m || (x.id !== m.id && x.liderMinisterio !== m.id));
  const atualLider = m ? (m.liderMinisterio ? 'm:' + m.liderMinisterio : m.lider ? 'p:' + m.lider : '') : '';
  const lider = el('select', { id: 'mn-f-lider' },
    el('option', { value: '' }, 'Sem liderança'),
    el('optgroup', { label: novo ? 'Uma pessoa (adicione pessoas depois de criar)' : 'Uma pessoa do ministério', id: 'mn-f-lider-pessoas' }),
    el('optgroup', { label: 'Um grupo (outro ministério)' },
      ...grupos.map((g) => el('option', { value: 'm:' + g.id, selected: atualLider === 'm:' + g.id }, g.nome))));
  const quadroGrupo = el('div');
  function desenharQuadroGrupo() {
    const g = lider.value.startsWith('m:') ? ministeriosLista.find((x) => x.id === lider.value.slice(2)) : null;
    quadroGrupo.replaceChildren(...(g ? [el('div', { style: 'background:var(--neutro);border-radius:12px;padding:12px 14px;display:flex;flex-direction:column;gap:8px' },
      el('strong', {}, `${g.nome} · ${mnQtd(g.pessoas, 'pessoa', 'pessoas')}`),
      el('p', { class: 'dica', style: 'margin:0' }, 'O grupo é um ministério à parte, com pessoas e atas próprias. Mude quem faz parte dele na gaveta do grupo.'),
      m && m.liderMinisterio === g.id && (m.liderGrupo || []).length
        ? el('div', { class: 'mn-sugestoes', style: 'margin:0' }, ...m.liderGrupo.map((p) => el('span', { class: 'mn-lider', style: 'font-size:13px;padding:3px 10px' }, p.nome)))
        : null,
      botao('Abrir ' + g.nome, () => abrirMinisterio(g.id), 'secundario pequeno'))] : []));
  }
  lider.addEventListener('change', desenharQuadroGrupo);
  const cores = el('div', { class: 'mn-cores', role: 'radiogroup', 'aria-label': 'Cor' },
    ...['', ...MN_CORES].map((c) => el('button', {
      type: 'button', role: 'radio', class: 'mn-cor' + (c ? '' : ' sem'), 'aria-checked': String(c === cor),
      'aria-label': c ? 'Cor ' + (MN_CORES.indexOf(c) + 1) : 'Sem cor', style: c ? `background:${c}` : null,
      onclick: (e) => { cor = c; for (const b of cores.children) b.setAttribute('aria-checked', String(b === e.currentTarget)); },
    }, c ? '' : '∅')));

  const acoes = el('div', { class: 'mn-acoes' });
  function desenharAcoes(confirmando) {
    if (confirmando) {
      acoes.replaceChildren(el('div', { class: 'mn-confirma' },
        el('strong', {}, `Excluir ${m.nome}?`),
        el('p', { class: 'dica', style: 'margin:0' }, `${mnQtd(m.pessoas, 'pessoa deixa', 'pessoas deixam')} de ter esse ministério no cadastro. Ministério com atas, bens ou encontros não pode ser excluído.`),
        el('div', { class: 'mn-acoes' },
          botao('Excluir ministério', async () => {
            try {
              await api('DELETE', `/api/ministerios/${encodeURIComponent(m.id)}`);
              fecharGavetaMinisterio();
              mensagem($('ministerios-resultado'), `Ministério ${m.nome} excluído.`);
              await carregarMinisterios();
            } catch (e) { desenharAcoes(false); mensagem(saida, e.message, false); }
          }, 'perigo pequeno'),
          botao('Cancelar', () => desenharAcoes(false), 'secundario pequeno'))));
      return;
    }
    acoes.replaceChildren(...[
      el('button', { class: 'botao' }, novo ? 'Criar e adicionar pessoas' : 'Salvar'),
      botao('Cancelar', fecharGavetaMinisterio, 'secundario'),
      !novo && !m.fixo ? el('span', { style: 'flex:1' }) : null,
      !novo && !m.fixo ? botao('Excluir', () => desenharAcoes(true), 'perigo') : null,
    ].filter(Boolean));
  }
  desenharAcoes(false);

  const form = el('form', { class: 'mn-form', onsubmit: async (e) => {
    e.preventDefault();
    const dados = { descricao: descricao.value.trim(), reuniao: reuniao.value.trim(), cor };
    if (!m || !m.fixo) dados.nome = nome.value.trim();
    dados.lider = lider.value.startsWith('p:') ? lider.value.slice(2) : '';
    dados.liderMinisterio = lider.value.startsWith('m:') ? lider.value.slice(2) : '';
    try {
      if (novo) {
        const criado = await api('POST', '/api/ministerios', dados);
        ministerioAberto = criado.id;
        mensagem($('ministerios-resultado'), `Ministério ${criado.nome} criado.`);
        await carregarMinisterios();
      } else {
        await api('PUT', `/api/ministerios/${encodeURIComponent(m.id)}`, dados);
        mensagem($('ministerios-resultado'), m.nome !== (dados.nome ?? m.nome)
          ? `Salvo. O nome novo foi levado às pessoas e às atas.` : `${m.nome}: salvo.`);
        fecharGavetaMinisterio();
        await carregarMinisterios();
      }
    } catch (err) { mensagem(saida, err.message, false); }
  } },
  el('div', { class: 'campo' }, el('label', { for: 'mn-f-nome' }, 'Nome'), nome,
    m && m.fixo ? el('span', { class: 'dica' }, 'Ministério fixo: as atas formais deste tipo pertencem a ele. Não pode ser renomeado nem excluído.') : null),
  el('div', { class: 'campo' }, el('label', { for: 'mn-f-descricao' }, 'Descrição'), descricao),
  el('div', { class: 'mn-dupla' },
    el('div', { class: 'campo' }, el('label', { for: 'mn-f-lider' }, 'Liderado por'), lider),
    el('div', { class: 'campo' }, el('label', { for: 'mn-f-reuniao' }, 'Reuniões'), reuniao)),
  quadroGrupo,
  el('div', { class: 'campo' }, el('span', { class: 'dica', style: 'font-weight:600' }, 'Cor na lista'), cores),
  saida, acoes);
  desenharQuadroGrupo();
  return { form, lider };
}

function editorPessoasMinisterio(m, pessoas) {
  const saida = el('p', { role: 'status' });
  const dentro = new Set(pessoas.map((p) => p.id));
  const sugestoes = el('div', { class: 'mn-sugestoes' });
  async function vincular(ids, entrar) {
    try {
      await api('POST', `/api/ministerios/${encodeURIComponent(m.id)}/pessoas${entrar ? '' : '/remover'}`, { membros: ids });
      await carregarMinisterios();
      const campo = $('mn-busca-pessoa');
      if (campo && entrar) campo.focus();
    } catch (e) { mensagem(saida, e.message, false); }
  }
  const busca = el('input', { type: 'search', id: 'mn-busca-pessoa', placeholder: 'Digite um nome…', autocomplete: 'off', oninput: () => {
    const k = mnChave(busca.value);
    if (!k) { sugestoes.replaceChildren(); return; }
    const fora = ministeriosMembros.filter((p) => !dentro.has(p.id) && mnChave(p.nome).includes(k)).slice(0, 8);
    sugestoes.replaceChildren(...(fora.length
      ? fora.map((p) => el('button', { type: 'button', class: 'mn-sug', onclick: () => vincular([p.id], true) }, '+ ' + p.nome))
      : [el('span', { class: 'dica' }, 'Ninguém com esse nome fora do ministério.')]));
  } });
  const lideranca = new Set(m.liderMinisterio ? (m.liderGrupo || []).map((p) => p.id) : m.lider ? [m.lider] : []);
  const ordem = [...pessoas].sort((a, b) => (lideranca.has(b.id) ? 1 : 0) - (lideranca.has(a.id) ? 1 : 0));
  return el('div', {},
    el('h3', { style: 'font-size:16px;margin:0 0 8px' }, mnQtd(pessoas.length, 'pessoa', 'pessoas')),
    el('div', { class: 'campo', style: 'margin-bottom:10px' }, el('label', { for: 'mn-busca-pessoa' }, 'Adicionar pessoa'), busca, sugestoes),
    saida,
    pessoas.length
      ? el('ul', { class: 'mn-pessoas' }, ...ordem.map((p) => el('li', {},
        el('span', {}, p.nome),
        lideranca.has(p.id) ? el('span', { class: 'mn-lider' }, m.liderMinisterio ? m.liderMinisterioNome : 'Líder') : null,
        botao('Remover', () => vincular([p.id], false), 'secundario pequeno'))))
      : el('p', { class: 'dica' }, 'Ninguém ainda. Sem pessoas, só quem vê todos os ministérios vê as atas dele.'));
}

async function abrirMinisterio(id) {
  const m = ministeriosLista.find((x) => x.id === id);
  if (!m) return;
  ministerioAberto = id;
  let pessoas;
  try {
    [pessoas, ministeriosMembros] = await Promise.all([
      api('GET', `/api/ministerios/${encodeURIComponent(id)}/pessoas`),
      ministeriosMembros ? Promise.resolve(ministeriosMembros) : api('GET', '/api/ministerios/membros'),
    ]);
  } catch (e) { mensagem($('ministerios-resultado'), e.message, false); return; }
  const { form, lider } = formMinisterio(m);
  lider.querySelector('#mn-f-lider-pessoas').append(...pessoas.map((p) =>
    el('option', { value: 'p:' + p.id, selected: !m.liderMinisterio && p.id === m.lider }, p.nome)));
  const busca = document.activeElement && document.activeElement.id === 'mn-busca-pessoa';
  mostrarGaveta(m.nome, m.cor, form, editorPessoasMinisterio(m, pessoas));
  if (busca) $('mn-busca-pessoa').focus();
}

function novoMinisterio() {
  ministerioAberto = 'novo';
  mostrarGaveta('Novo ministério', null, formMinisterio(null).form);
  $('mn-f-nome').focus();
}

carregar.ministerios = carregarMinisterios;

$('mn-novo').addEventListener('click', novoMinisterio);
$('mn-busca').addEventListener('input', desenharListaMinisterios);
$('mn-filtro').addEventListener('change', desenharListaMinisterios);
$('mn-fechar').addEventListener('click', fecharGavetaMinisterio);
$('mn-gaveta').addEventListener('close', () => { ministerioAberto = null; });
$('mn-gaveta').addEventListener('click', (e) => { if (e.target === e.currentTarget) fecharGavetaMinisterio(); });
