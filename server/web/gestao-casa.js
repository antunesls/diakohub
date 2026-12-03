'use strict';

let dadosCasa = { tarefas: [], rotinas: [] };
let responsaveisCasa = [];
let casaSessao = 0;
const casaSessaoValida = (sessao) => !!token && sessao === casaSessao;
const nomesTipoCasa = { pendencia: 'Pendência', compra: 'Compra planejada', preventiva: 'Manutenção preventiva' };
const nomesEstadoCasa = { aberta: 'A fazer', emAndamento: 'Em andamento', concluida: 'Concluída', cancelada: 'Cancelada' };
const dataCasa = (valor) => valor ? new Date(`${valor}T12:00:00`).toLocaleDateString('pt-BR') : 'Sem data';

function atualizarBadgeCasa(dados) {
  const badge = $('badge-casa');
  if (!badge) return;
  const semana = diaIso(new Date(new Date().getFullYear(), new Date().getMonth(), new Date().getDate() + 7));
  const proximas = dados.tarefas.filter((t) =>
    !['concluida', 'cancelada'].includes(t.estado) && t.prazo <= semana).length;
  badge.textContent = proximas;
  badge.hidden = proximas === 0;
  badge.title = 'Tarefas atrasadas ou com prazo nos próximos 7 dias';
}

function atualizarResumoCasa(dados) {
  atualizarBadgeCasa(dados);
  const hoje = diaIso(new Date());
  const semana = diaIso(new Date(new Date().getFullYear(), new Date().getMonth(), new Date().getDate() + 7));
  const pendentes = dados.tarefas.filter((t) => !['concluida', 'cancelada'].includes(t.estado));
  const atrasadas = pendentes.filter((t) => t.prazo < hoje);
  const proximas = pendentes.filter((t) => t.prazo >= hoje && t.prazo <= semana);
  indicador('ind-casa', atrasadas.length,
    atrasadas.length ? `${atrasadas.length === 1 ? 'venceu' : 'venceram'} · ${proximas.length} nos próximos 7 dias` : `${proximas.length} vencem nos próximos 7 dias`,
    atrasadas.length > 0 ? 'atencao' : false);
  // Linhas da área Casa e patrimônio: a primeira atrasada (ou próxima) aparece pelo nome.
  const primeira = (lista) => lista.length ? ` · ${lista[0].titulo}` : '';
  linhaArea('la-casa-atrasadas', atrasadas.length + primeira(atrasadas), atrasadas.length ? 'aviso' : '');
  linhaArea('la-casa-semana', proximas.length + primeira(proximas));
}

async function carregarCasa() {
  const sessao = casaSessao;
  try {
    const [dados, responsaveis] = await Promise.all([
      api('GET', '/api/casa'), api('GET', '/api/casa/responsaveis'),
    ]);
    if (!casaSessaoValida(sessao)) return;
    dadosCasa = dados; responsaveisCasa = responsaveis;
    atualizarBadgeCasa(dadosCasa);
    if (abaAtual === 'gestaoCasa') atualizarResumoCasa(dadosCasa);
    renderCasa();
  } catch (e) { if (casaSessaoValida(sessao)) mensagem($('casa-resultado'), e.message, false); }
}

const casaAtiva = (t) => t.estado === 'aberta' || t.estado === 'emAndamento';
const isoCasa = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
const diasCasa = (iso, n) => { const d = new Date(`${iso}T12:00:00`); d.setDate(d.getDate() + n); return isoCasa(d); };
const diffCasa = (iso, hoje) => Math.round((new Date(`${iso}T12:00:00`) - new Date(`${hoje}T12:00:00`)) / 86400000);
const semanaCasa = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'];
const curtaCasa = (iso) => `${semanaCasa[new Date(`${iso}T12:00:00`).getDay()]} ${iso.slice(8, 10)}/${iso.slice(5, 7)}`;
const reaisCasa = (v) => Number(v).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
const unidadesCasa = { dia: ['dia', 'dias'], semana: ['semana', 'semanas'], mes: ['mês', 'meses'], ano: ['ano', 'anos'] };
const descricaoTipoCasa = {
  pendencia: 'Algo quebrado ou por resolver uma vez',
  compra: 'Material ou equipamento a comprar',
  preventiva: 'Revisão periódica de um bem ou do prédio',
};

function repeticaoCasa(intervalo, unidade) {
  if (intervalo === 1) return unidade === 'semana' ? 'toda semana' : `todo ${unidadesCasa[unidade][0]}`;
  return `a cada ${intervalo} ${unidadesCasa[unidade][1]}`;
}

// Mesma regra do servidor (GestaoCasa._somar), só para a prévia de datas.
function somarCasa(iso, quantidade, unidade) {
  if (unidade === 'dia') return diasCasa(iso, quantidade);
  if (unidade === 'semana') return diasCasa(iso, quantidade * 7);
  const base = new Date(`${iso}T12:00:00`);
  const meses = base.getFullYear() * 12 + base.getMonth() + quantidade * (unidade === 'ano' ? 12 : 1);
  const ano = Math.floor(meses / 12), mes = meses % 12;
  const ultimo = new Date(ano, mes + 1, 0).getDate();
  return isoCasa(new Date(ano, mes, Math.min(base.getDate(), ultimo), 12));
}

function prazoCasa(t, hoje) {
  if (t.estado === 'concluida') return { texto: `Feita ${t.concluidaEm ? curtaCasa(t.concluidaEm) : ''}`, classe: '' };
  if (t.estado === 'cancelada') return { texto: 'Cancelada', classe: '' };
  const n = diffCasa(t.prazo, hoje);
  if (n < 0) return { texto: `${-n} dia${n === -1 ? '' : 's'} atrasada`, classe: 'atrasado' };
  if (n === 0) return { texto: 'Hoje', classe: 'hoje' };
  if (n === 1) return { texto: 'Amanhã', classe: '' };
  return { texto: curtaCasa(t.prazo), classe: '' };
}

function linhaCasa(t, hoje, previa = false) {
  const prazo = prazoCasa(t, hoje);
  const rotina = t.rotinaId ? dadosCasa.rotinas.find((r) => r.id === t.rotinaId) : null;
  const check = previa ? el('span', { class: 'cg-check', 'aria-hidden': 'true' })
    : casaAtiva(t) ? el('button', { type: 'button', class: 'cg-check', title: 'Marcar como feita',
      'aria-label': `Concluir: ${t.titulo}`, onclick: () => abrirConclusaoCasa(t) }, '✓')
    : el('span', { class: `cg-check ${t.estado === 'concluida' ? 'feito' : 'cancelado'}`, 'aria-hidden': 'true' }, t.estado === 'concluida' ? '✓' : '–');
  return el('div', { class: 'cg-linha' }, check,
    el('div', { style: 'min-width:0' }, el('div', { class: 'cg-titulo' }, t.titulo),
      el('div', { class: 'cg-info' },
        el('span', { class: `cg-prazo ${prazo.classe}` }, prazo.texto),
        el('span', { class: `cg-tag ${t.tipo}` }, nomesTipoCasa[t.tipo]),
        t.prioridade === 'alta' && casaAtiva(t) ? el('span', { class: 'cg-tag alta' }, 'Urgente') : null,
        t.estado === 'emAndamento' ? el('span', { class: 'cg-tag andamento' }, 'Em andamento') : null,
        rotina || t.repeticao ? el('span', { class: 'cg-tag' }, `↻ ${t.repeticao || repeticaoCasa(rotina.intervalo, rotina.unidade)}`) : null,
        el('span', {}, [t.local, t.estado === 'concluida' ? t.executor : t.responsavel, t.bemCodigo].filter(Boolean).join(' · ')))),
    previa ? el('span') : botao('Ficha', () => abrirTarefaCasa(t), 'secundario pequeno'));
}

function renderCasa() {
  const hoje = diaIso(new Date());
  const ativas = dadosCasa.tarefas.filter(casaAtiva);
  const atrasadas = ativas.filter((t) => t.prazo < hoje).length;
  const proximas = ativas.filter((t) => t.prazo >= hoje && diffCasa(t.prazo, hoje) <= 7).length;
  $('casa-resumo').replaceChildren(
    el('span', { class: atrasadas ? 'atrasado' : '' }, `${atrasadas} atrasada${atrasadas === 1 ? '' : 's'}`),
    el('span', {}, `${proximas} vence${proximas === 1 ? '' : 'm'} nos próximos 7 dias`),
    el('span', {}, `${ativas.length} a fazer`));
  $('casa-faixa').replaceChildren(...Array.from({ length: 14 }, (_, i) => {
    const dia = diasCasa(hoje, i);
    const doDia = ativas.filter((t) => t.prazo === dia);
    return el('div', { class: `cg-dia${i === 0 ? ' hoje' : ''}`, title: doDia.map((t) => t.titulo).join('\n') || 'Nada vence neste dia' },
      semanaCasa[new Date(`${dia}T12:00:00`).getDay()], el('b', {}, dia.slice(8, 10)),
      el('i', {}, ...doDia.slice(0, 3).map((t) => el('span', { class: t.tipo }))));
  }));
  const texto = $('casa-busca').value.trim().toLocaleLowerCase('pt-BR');
  const tipo = $('casa-tipo').value;
  const estado = $('casa-estado').value;
  const lista = dadosCasa.tarefas.filter((t) =>
    (!tipo || t.tipo === tipo) &&
    (!estado || (estado === 'abertas' ? casaAtiva(t) : t.estado === estado)) &&
    (!texto || [t.titulo, t.local, t.responsavel, t.bemCodigo, t.bemNome].some((v) => (v || '').toLocaleLowerCase('pt-BR').includes(texto))));
  let grupos;
  if (estado === 'abertas') {
    lista.sort((a, b) => a.prazo.localeCompare(b.prazo) || a.titulo.localeCompare(b.titulo, 'pt-BR'));
    const fimSemana = 7 - new Date(`${hoje}T12:00:00`).getDay();
    grupos = [
      ['Atrasadas', 'atrasado', (n) => n < 0],
      ['Hoje e amanhã', '', (n) => n >= 0 && n <= 1],
      ['Até domingo', '', (n) => n > 1 && n <= fimSemana],
      ['Próximas semanas', '', (n) => n > Math.max(1, fimSemana) && n <= 31],
      ['Mais tarde', '', (n) => n > 31],
    ].map(([nome, classe, regra]) => [nome, classe, lista.filter((t) => regra(diffCasa(t.prazo, hoje)))]);
  } else {
    lista.sort((a, b) => (b.concluidaEm || b.prazo).localeCompare(a.concluidaEm || a.prazo));
    grupos = [[estado === 'concluida' ? 'Concluídas' : estado === 'cancelada' ? 'Canceladas' : 'Todas as tarefas', '', lista]];
  }
  grupos = grupos.filter((g) => g[2].length);
  $('casa-lista').replaceChildren(...(grupos.length ? grupos.map(([nome, classe, itens]) =>
    el('section', { class: `cg-grupo ${classe}` }, el('h3', {}, `${nome} · ${itens.length}`), ...itens.map((t) => linhaCasa(t, hoje))))
    : [el('p', { class: 'cg-vazio' }, estado === 'abertas' && !texto && !tipo
      ? 'Nada pendente. Anote acima o que precisa ser feito.' : 'Nenhuma tarefa neste filtro.')]));
  $('casa-rotinas').replaceChildren(...(dadosCasa.rotinas.length ? dadosCasa.rotinas.map((r) => {
    const proxima = dadosCasa.tarefas.find((t) => t.rotinaId === r.id && casaAtiva(t));
    return el('div', { class: 'cg-item' },
      el('div', {}, r.titulo, el('small', {}, `${r.ativa ? repeticaoCasa(r.intervalo, r.unidade) : 'Pausada'}${proxima ? ` · próxima ${curtaCasa(proxima.prazo)}` : ''}`)),
      botao('Editar', () => abrirFormularioCasa(r, true), 'secundario pequeno'));
  }) : [el('p', { class: 'dica' }, 'Nenhuma compra ou preventiva que se repete. Escolha "Repete?" ao criar uma tarefa.')]));
  const feitas = dadosCasa.tarefas.filter((t) => t.estado === 'concluida')
    .sort((a, b) => (b.concluidaEm || '').localeCompare(a.concluidaEm || '')).slice(0, 5);
  $('casa-feitas').replaceChildren(...(feitas.length ? feitas.map((t) => el('div', { class: 'cg-item' },
    el('div', {}, t.titulo, el('small', {}, `${curtaCasa(t.concluidaEm)} · ${t.executor}${t.valor != null ? ` · ${reaisCasa(t.valor)}` : ''}`)),
    botao('Ficha', () => abrirTarefaCasa(t), 'secundario pequeno')))
    : [el('p', { class: 'dica' }, 'Nenhuma conclusão registrada ainda.')]));
}

for (const id of ['casa-busca', 'casa-tipo', 'casa-estado']) $(id).addEventListener('input', renderCasa);
$('casa-nova-tarefa').addEventListener('click', () => abrirNovaCasa(''));
$('casa-rapido').addEventListener('submit', (e) => {
  e.preventDefault();
  const texto = $('casa-rapido-texto').value.trim();
  abrirNovaCasa(texto);
});

function dialogoCasa() {
  const dlg = el('dialog', { class: 'cg-dialogo gestao-casa-dialogo' });
  document.body.append(dlg);
  dlg.addEventListener('close', () => dlg.remove(), { once: true });
  return dlg;
}

function cabecalhoCasa(titulo, sub, dlg) {
  return el('div', { class: 'cg-cab' },
    el('div', { style: 'min-width:0' }, el('h2', {}, titulo), sub ? el('p', { class: 'dica' }, sub) : null),
    botao('✕', () => dlg.close(), 'secundario pequeno'));
}

function chipsCasa(opcoes, atual, aoEscolher) {
  const box = el('div', { class: 'cg-chips' });
  const desenhar = () => box.replaceChildren(...opcoes.map(([valor, rotulo, extra]) =>
    el('button', { type: 'button', class: 'cg-chip', 'aria-pressed': String(atual() === valor),
      onclick: () => { aoEscolher(valor); desenhar(); } }, rotulo, extra ? el('small', {}, extra) : null)));
  desenhar();
  return box;
}

function campoLivreCasa(rotulo, nome, valor, props = {}) {
  const input = el(props.tipo === 'textarea' ? 'textarea' : 'input', { name: nome, maxlength: props.max || 160,
    type: props.tipo === 'textarea' ? null : props.tipo || 'text', list: props.lista, placeholder: props.dica,
    inputmode: props.inputmode, required: props.obrigatorio, autocomplete: 'off' });
  input.value = valor ?? '';
  return el('label', {}, rotulo, input);
}

function adivinharCasa(texto) {
  const baixo = texto.toLocaleLowerCase('pt-BR');
  const tipo = /\b(compr|repor|adquir|encomend)/.test(baixo) ? 'compra'
    : /\b(limp|revis|manuten|recarg|dedetiz|troca[r]? (o |do )?filtro)/.test(baixo) ? 'preventiva' : 'pendencia';
  const locais = [...new Set(dadosCasa.tarefas.map((t) => t.local).filter(Boolean))];
  const local = locais.find((l) => baixo.includes(l.toLocaleLowerCase('pt-BR'))) || '';
  return { tipo, local };
}

async function abrirNovaCasa(texto) {
  const sessao = casaSessao;
  let bens;
  try { bens = await api('GET', '/api/casa/bens'); }
  catch (e) { if (casaSessaoValida(sessao)) mensagem($('casa-resultado'), e.message, false); return; }
  if (!casaSessaoValida(sessao)) return;
  const hoje = diaIso(new Date());
  const palpite = adivinharCasa(texto);
  const v = { tipo: palpite.tipo, titulo: texto ? texto[0].toLocaleUpperCase('pt-BR') + texto.slice(1) : '',
    local: palpite.local, bemId: '', quantidade: '', valorEstimado: '', prazo: diasCasa(hoje, 3), responsavel: '',
    prioridade: 'normal', detalhes: '', repete: null, regraData: 'execucao' };
  let passo = 1;
  const dlg = dialogoCasa();
  const nomesPasso = ['O quê', 'Quando e quem', 'Repete?'];
  const locais = [...new Set(dadosCasa.tarefas.map((t) => t.local).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'pt-BR'));

  function guardar(form) {
    for (const campo of form.querySelectorAll('input[name], select[name], textarea[name]')) v[campo.name] = campo.value.trim();
  }

  function desenhar() {
    const corpo = el('div', { class: 'cg-corpo' });
    const form = el('form', { novalidate: true });
    const erro = el('p', { class: 'cg-erro', role: 'alert' });
    const redesenhar = () => { guardar(form); desenhar(); };
    if (passo === 1) {
      const bem = el('select', { name: 'bemId' }, el('option', { value: '' }, 'Sem vínculo com o Patrimônio'),
        ...bens.map((b) => el('option', { value: b.id }, `${b.codigo} · ${b.nome}`)));
      bem.value = v.bemId;
      bem.addEventListener('change', () => {
        const escolhido = bens.find((b) => b.id === bem.value);
        const local = form.querySelector('input[name=local]');
        if (escolhido && !local.value.trim()) local.value = (escolhido.localAtual || '').slice(0, 100);
      });
      corpo.append(
        el('div', { class: 'cg-tipos' }, ...Object.entries(nomesTipoCasa).map(([k, nome]) =>
          el('button', { type: 'button', class: 'cg-tipo', 'aria-pressed': String(v.tipo === k),
            onclick: () => { v.tipo = k; if (k === 'pendencia') v.repete = null; redesenhar(); } },
            k === 'compra' ? 'Compra' : k === 'preventiva' ? 'Preventiva' : nome, el('small', {}, descricaoTipoCasa[k])))),
        campoLivreCasa('O que precisa ser feito?', 'titulo', v.titulo, { obrigatorio: true,
          dica: { pendencia: 'Ex.: consertar a porta do banheiro feminino', compra: 'Ex.: café e açúcar para o café comunitário', preventiva: 'Ex.: limpeza do ar-condicionado do templo' }[v.tipo] }),
        el('div', { class: 'cg-duas' },
          campoLivreCasa('Onde', 'local', v.local, { max: 100, lista: 'casa-locais', dica: 'Templo, cozinha, salão...' }),
          el('label', {}, 'Bem do Patrimônio (opcional)', bem)),
        v.tipo === 'compra' ? el('div', { class: 'cg-duas' },
          campoLivreCasa('Quantidade', 'quantidade', v.quantidade, { max: 100, dica: 'Ex.: 4 fardos' }),
          campoLivreCasa('Valor estimado (R$)', 'valorEstimado', v.valorEstimado, { tipo: 'number', inputmode: 'decimal', dica: '0,00' })) : '',
        el('datalist', { id: 'casa-locais' }, ...locais.map((l) => el('option', { value: l }))));
    }
    if (passo === 2) {
      const sexta = diasCasa(hoje, ((5 - new Date(`${hoje}T12:00:00`).getDay() + 7) % 7) || 7);
      const fimMes = isoCasa(new Date(Number(hoje.slice(0, 4)), Number(hoje.slice(5, 7)), 0, 12));
      const data = el('input', { type: 'date', name: 'prazo', 'aria-label': 'Escolher data' });
      data.value = v.prazo;
      const atalhos = chipsCasa([[hoje, 'Hoje'], [sexta, 'Até sexta'], [diasCasa(hoje, 7), 'Próxima semana'], [fimMes, 'Fim do mês']]
        .map(([d, r]) => [d, r, `${d.slice(8, 10)}/${d.slice(5, 7)}`]), () => v.prazo, (d) => { v.prazo = d; data.value = d; });
      data.addEventListener('input', () => { v.prazo = data.value; guardar(form); desenhar(); });
      atalhos.append(data);
      const pessoas = el('datalist', { id: 'casa-responsaveis' }, ...responsaveisCasa.map((nome) => el('option', { value: nome })));
      corpo.append(
        el('div', {}, el('span', { class: 'cg-rotulo' }, 'Até quando?'), atalhos),
        campoLivreCasa('Quem cuida? (usuário, voluntário ou prestador)', 'responsavel', v.responsavel, { max: 100, lista: 'casa-responsaveis', dica: 'Pessoa, equipe ou empresa' }),
        el('div', {}, el('span', { class: 'cg-rotulo' }, 'Prioridade'),
          chipsCasa([['baixa', 'Pode esperar'], ['normal', 'Normal'], ['alta', 'Urgente']], () => v.prioridade, (p) => { v.prioridade = p; })),
        campoLivreCasa('Detalhes (opcional)', 'detalhes', v.detalhes, { tipo: 'textarea', max: 2000, dica: 'Medidas, fornecedor, onde está a peça...' }),
        pessoas);
    }
    if (passo === 3) {
      const previa = el('div');
      const atualizar = () => {
        const datas = [];
        if (v.repete) { let d = v.prazo; for (let i = 0; i < 4; i++) { datas.push(d); d = somarCasa(d, v.repete[0], v.repete[1]); } }
        previa.replaceChildren(el('div', { class: 'cg-previa' },
          el('span', { class: 'dica' }, 'Vai aparecer assim na agenda'),
          linhaCasa({ ...v, estado: 'aberta', titulo: v.titulo || 'Sem descrição', bemCodigo: bens.find((b) => b.id === v.bemId)?.codigo,
            repeticao: v.repete ? repeticaoCasa(v.repete[0], v.repete[1]) : '' }, hoje, true),
          v.repete ? el('p', { class: 'dica', style: 'margin:8px 0 0' }, v.regraData === 'execucao'
            ? 'Datas previstas, se cada uma for feita no prazo:' : 'Próximas datas:') : null,
          v.repete ? el('div', { class: 'cg-datas' }, ...datas.map((d) => el('span', {}, dataCasa(d)))) : null));
      };
      if (v.tipo === 'pendencia') {
        corpo.append(el('p', { class: 'dica' }, 'Pendências acontecem uma vez. Se for algo que se repete, volte e escolha Compra ou Preventiva.'));
      } else {
        const igual = (a, b) => (!a && !b) || (a && b && a[0] === b[0] && a[1] === b[1]);
        const opcoes = [[null, 'Não repete'], [[1, 'semana'], 'Toda semana'], [[1, 'mes'], 'Todo mês'], [[3, 'mes'], 'A cada 3 meses'],
          [[6, 'mes'], 'A cada 6 meses'], [[1, 'ano'], 'Todo ano']];
        const box = el('div', { class: 'cg-chips' });
        const regra = el('div');
        const desenharRepete = () => {
          box.replaceChildren(...opcoes.map(([valor, rotulo]) => el('button', { type: 'button', class: 'cg-chip',
            'aria-pressed': String(igual(v.repete, valor)), onclick: () => { v.repete = valor; desenharRepete(); } }, rotulo)));
          regra.replaceChildren(...(v.repete ? [el('span', { class: 'cg-rotulo' }, 'A próxima conta a partir'),
            chipsCasa([['execucao', 'de quando esta for feita'], ['calendario', 'da data programada']], () => v.regraData,
              (r) => { v.regraData = r; atualizar(); })] : []));
          atualizar();
        };
        corpo.append(el('div', {}, el('span', { class: 'cg-rotulo' }, 'Isso se repete?'), box), regra);
        desenharRepete();
      }
      corpo.append(previa);
      atualizar();
    }
    corpo.append(erro);
    const criarJa = passo < 3 ? el('button', { type: 'button', class: 'botao secundario' }, 'Criar já') : null;
    const principal = el('button', { type: 'submit', class: 'botao' }, passo < 3 ? 'Continuar →' : 'Criar tarefa');
    form.append(
      cabecalhoCasa('Nova tarefa', null, dlg),
      el('div', { class: 'cg-passos' }, ...[1, 2, 3].map((i) => el('span', { class: i <= passo ? 'on' : '' }))),
      el('div', { class: 'cg-passo-rotulo' }, `Passo ${passo} de 3 · ${nomesPasso[passo - 1]}`),
      corpo,
      el('div', { class: 'cg-pe' },
        passo > 1 ? botao('← Voltar', () => { guardar(form); passo--; desenhar(); }, 'secundario')
          : botao('Cancelar', () => dlg.close(), 'secundario'),
        el('div', {}, criarJa, principal)));

    const validar = () => {
      if (!v.titulo) { passo = 1; desenhar(); dlg.querySelector('[role=alert]').textContent = 'Descreva o que precisa ser feito.'; return false; }
      if (!v.prazo) { passo = 2; desenhar(); dlg.querySelector('[role=alert]').textContent = 'Escolha até quando.'; return false; }
      return true;
    };
    const criar = async () => {
      if (!validar() || !casaSessaoValida(sessao) || principal.disabled) return;
      principal.disabled = true; if (criarJa) criarJa.disabled = true;
      const corpoApi = { tipo: v.tipo, titulo: v.titulo, local: v.local, bemId: v.bemId, prazo: v.prazo,
        prioridade: v.prioridade, responsavel: v.responsavel, detalhes: v.detalhes,
        quantidade: v.tipo === 'compra' ? v.quantidade : '' };
      if (v.tipo === 'compra' && v.valorEstimado) corpoApi.valorEstimado = Number(v.valorEstimado);
      const rotina = v.repete && v.tipo !== 'pendencia';
      if (rotina) Object.assign(corpoApi, { intervalo: v.repete[0], unidade: v.repete[1], regraData: v.regraData });
      try {
        await api('POST', rotina ? '/api/casa/rotinas' : '/api/casa/tarefas', corpoApi);
        dlg.close();
        $('casa-rapido-texto').value = '';
        mensagem($('casa-resultado'), rotina ? `Tarefa criada; ela se repete ${repeticaoCasa(v.repete[0], v.repete[1])}.` : 'Tarefa criada.');
        await carregarCasa();
      } catch (ex) {
        erro.textContent = ex.message;
        principal.disabled = false; if (criarJa) criarJa.disabled = false;
      }
    };
    if (criarJa) criarJa.addEventListener('click', () => { guardar(form); v.repete = null; criar(); });
    form.addEventListener('submit', (e) => {
      e.preventDefault(); guardar(form);
      if (passo === 1 && !v.titulo) { erro.textContent = 'Descreva o que precisa ser feito.'; return; }
      if (passo < 3) { passo++; desenhar(); } else criar();
    });
    dlg.replaceChildren(form);
    const foco = form.querySelector('input[name=titulo], input[name=responsavel]');
    if (foco) foco.focus();
  }
  desenhar();
  dlg.showModal();
}

function janelaCasa(titulo) {
  const dlg = el('dialog', { class: 'dialogo-largo casa-dialogo gestao-casa-dialogo' });
  const corpo = el('div', { class: 'dialogo-coluna' }, el('h2', {}, titulo));
  dlg.append(corpo); document.body.append(dlg);
  dlg.addEventListener('close', () => dlg.remove(), {once: true});
  dlg.showModal();
  return { dlg, corpo };
}

function campoCasa(rotulo, chave, valor = '', {tipo = 'text', opcoes, obrigatorio = false, largo = false} = {}) {
  const input = opcoes ? document.createElement('select') : document.createElement(tipo === 'textarea' ? 'textarea' : 'input');
  if (opcoes) for (const [id, texto] of opcoes) input.append(el('option', { value: id }, texto));
  else if (tipo !== 'textarea') input.type = tipo;
  input.name = chave; input.value = valor ?? ''; input.required = obrigatorio;
  if (tipo === 'number') input.min = '0';
  if (tipo === 'textarea') input.maxLength = 2000;
  const label = el('label', { class: largo ? 'largo' : '' }, rotulo, input);
  return { label, input };
}

async function abrirFormularioCasa(atual, rotina) {
  const sessao = casaSessao;
  let bens;
  try { bens = await api('GET', '/api/casa/bens'); }
  catch (e) { if (casaSessaoValida(sessao)) mensagem($('casa-resultado'), e.message, false); return; }
  if (!casaSessaoValida(sessao)) return;
  const { dlg, corpo } = janelaCasa(atual ? `Editar ${rotina ? 'rotina' : 'tarefa'}` : rotina ? 'Programar rotina' : 'Nova tarefa');
  const form = el('form', { class: 'casa-form' });
  const campos = {};
  const adicionar = (rotulo, chave, opcoes = {}) => {
    const { label, input } = campoCasa(rotulo, chave, atual?.[chave] ?? '', opcoes);
    campos[chave] = input; form.append(label);
  };
  adicionar('Tipo', 'tipo', {opcoes: rotina
    ? [['compra', 'Compra planejada'], ['preventiva', 'Manutenção preventiva']]
    : Object.entries(nomesTipoCasa)});
  if (atual) campos.tipo.value = atual.tipo;
  adicionar('O que precisa ser feito?', 'titulo', {obrigatorio: true, largo: true});
  adicionar('Local', 'local');
  const opcoesBens = [['', 'Sem vínculo com o Patrimônio'], ...bens.map((b) => [b.id, `${b.codigo} · ${b.nome}`])];
  if (atual?.bemId && !bens.some((b) => b.id === atual.bemId)) {
    opcoesBens.push([atual.bemId, `${atual.bemCodigo} · ${atual.bemNome} (vínculo atual)`]);
  }
  adicionar('Bem do Patrimônio (opcional)', 'bemId', {opcoes: opcoesBens, largo: true});
  campos.bemId.addEventListener('change', () => {
    const bem = bens.find((b) => b.id === campos.bemId.value);
    if (bem && !campos.local.value.trim()) campos.local.value = (bem.localAtual || '').slice(0, 100);
  });
  form.append(el('p', { class: 'dica largo' }, 'A seleção mostra apenas bens das áreas que você pode consultar no Patrimônio.'));
  adicionar('Prazo', 'prazo', {tipo: 'date', obrigatorio: true});
  adicionar('Prioridade', 'prioridade', {opcoes: [['normal','Normal'],['alta','Alta'],['baixa','Baixa']]});
  if (atual) campos.prioridade.value = atual.prioridade;
  adicionar('Responsável (usuário, voluntário ou prestador)', 'responsavel', {largo: true});
  const sugestoes = el('datalist', { id: 'casa-responsaveis' });
  sugestoes.replaceChildren(...responsaveisCasa.map((nome) => el('option', { value: nome })));
  campos.responsavel.setAttribute('list', 'casa-responsaveis');
  form.append(sugestoes);
  adicionar('Quantidade a comprar', 'quantidade');
  adicionar('Valor estimado (R$)', 'valorEstimado', {tipo: 'number'});
  campos.valorEstimado.step = '0.01';
  adicionar('Detalhes', 'detalhes', {tipo: 'textarea', largo: true});
  if (rotina) {
    adicionar('A cada', 'intervalo', {tipo: 'number', obrigatorio: true});
    if (!atual) campos.intervalo.value = '1';
    campos.intervalo.min = '1'; campos.intervalo.max = '120';
    adicionar('Período', 'unidade', {opcoes: [['mes','Mês'],['semana','Semana'],['dia','Dia'],['ano','Ano']]});
    adicionar('Próxima data a partir de', 'regraData', {opcoes: [['calendario','Data programada'],['execucao','Data da execução']]});
    if (atual) { campos.unidade.value = atual.unidade; campos.regraData.value = atual.regraData; }
    if (atual) adicionar('Rotina', 'ativa', {opcoes: [['true','Ativa'],['false','Pausada']]});
    if (atual) campos.ativa.value = String(atual.ativa);
  } else if (atual && atual.estado !== 'concluida') {
    adicionar('Situação', 'estado', {opcoes: [['aberta','A fazer'],['emAndamento','Em andamento'],['cancelada','Cancelada']]});
    campos.estado.value = atual.estado;
  }
  const erro = el('p', { class: 'largo', role: 'alert' }); form.append(erro);
  const acoes = el('div', { class: 'dialogo-acoes largo' });
  const salvar = el('button', { class: 'botao', type: 'submit' }, 'Salvar');
  acoes.append(botao('Cancelar', () => dlg.close(), 'secundario'), salvar);
  form.append(acoes); corpo.append(form);
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    if (!casaSessaoValida(sessao) || salvar.disabled) return;
    salvar.disabled = true;
    const valores = Object.fromEntries(Object.entries(campos).map(([k, v]) => [k, v.value.trim()]));
    if (valores.valorEstimado) valores.valorEstimado = Number(valores.valorEstimado);
    else delete valores.valorEstimado;
    if (rotina) { valores.intervalo = Number(valores.intervalo); if ('ativa' in valores) valores.ativa = valores.ativa === 'true'; }
    // Campos de edição controlados pelo servidor, nunca por valores de rotina no navegador.
    const endereco = rotina ? `/api/casa/rotinas${atual ? `/${atual.id}` : ''}` : `/api/casa/tarefas${atual ? `/${atual.id}` : ''}`;
    try {
      await api(atual ? 'PUT' : 'POST', endereco, valores);
      dlg.close(); await carregarCasa();
    } catch (ex) { erro.textContent = ex.message; }
    finally { salvar.disabled = false; }
  });
}

function abrirConclusaoCasa(tarefa) {
  const sessao = casaSessao;
  const dlg = dialogoCasa();
  const rotina = tarefa.rotinaId ? dadosCasa.rotinas.find((r) => r.id === tarefa.rotinaId && r.ativa) : null;
  const campos = {
    data: el('input', { type: 'date', name: 'data', required: true }),
    executor: el('input', { type: 'text', name: 'executor', required: true, maxlength: 100, list: 'casa-executores', autocomplete: 'off' }),
    valor: el('input', { type: 'number', name: 'valor', min: '0', step: '0.01', inputmode: 'decimal', placeholder: '0,00' }),
    observacao: el('textarea', { name: 'observacao', maxlength: 2000, placeholder: 'Ex.: trocada a vedação; nota fiscal na secretaria' }),
  };
  campos.data.value = diaIso(new Date());
  campos.executor.value = tarefa.responsavel || '';
  if (tarefa.tipo === 'compra' && tarefa.valorEstimado != null) campos.valor.value = String(tarefa.valorEstimado);
  const erro = el('p', { class: 'cg-erro', role: 'alert' });
  const salvar = el('button', { type: 'submit', class: 'botao' }, '✓ Registrar conclusão');
  const form = el('form', {},
    cabecalhoCasa('Marcar como feita', tarefa.titulo, dlg),
    el('div', { class: 'cg-corpo' },
      el('div', { class: 'cg-duas' }, el('label', {}, 'Feita em', campos.data), el('label', {}, 'Quem fez?', campos.executor)),
      el('div', { class: 'cg-duas' }, el('label', {}, tarefa.tipo === 'compra' ? 'Quanto custou (R$)' : 'Gasto, se houve (R$)', campos.valor), el('span')),
      el('label', {}, 'O que foi feito?', campos.observacao),
      rotina ? el('div', { class: 'cg-previa' }, el('strong', {}, `↻ Rotina ${repeticaoCasa(rotina.intervalo, rotina.unidade)}`),
        el('p', { class: 'dica', style: 'margin:4px 0 0' }, 'A próxima tarefa entra na agenda assim que você concluir esta.')) : null,
      el('datalist', { id: 'casa-executores' }, ...responsaveisCasa.map((nome) => el('option', { value: nome }))),
      erro),
    el('div', { class: 'cg-pe' }, botao('Voltar', () => dlg.close(), 'secundario'), el('div', {}, salvar)));
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    if (!casaSessaoValida(sessao) || salvar.disabled) return;
    const dados = Object.fromEntries(Object.entries(campos).map(([k, c]) => [k, c.value.trim()]));
    if (!dados.data || !dados.executor) { erro.textContent = 'Informe a data e quem fez.'; return; }
    if (dados.valor) dados.valor = Number(dados.valor); else delete dados.valor;
    salvar.disabled = true;
    try {
      await api('POST', `/api/casa/tarefas/${tarefa.id}/concluir`, dados);
      dlg.close();
      mensagem($('casa-resultado'), rotina ? 'Concluída. A próxima já está na agenda.' : 'Concluída.');
      await carregarCasa();
    } catch (ex) { erro.textContent = ex.message; salvar.disabled = false; }
  });
  dlg.append(form);
  dlg.showModal();
  campos.executor.focus();
}

function abrirTarefaCasa(tarefa) {
  const sessao = casaSessao;
  const dlg = dialogoCasa();
  const hoje = diaIso(new Date());
  const rotina = tarefa.rotinaId ? dadosCasa.rotinas.find((r) => r.id === tarefa.rotinaId) : null;
  const erro = el('p', { class: 'cg-erro', role: 'alert' });
  const par = (rotulo, valor) => valor ? [el('dt', {}, rotulo), el('dd', {}, valor)] : null;
  const prazo = prazoCasa(tarefa, hoje);
  const corpo = el('div', { class: 'cg-corpo' },
    el('dl', { class: 'cg-dados' },
      par('Prazo', `${dataCasa(tarefa.prazo)}${casaAtiva(tarefa) ? ` (${prazo.texto.toLocaleLowerCase('pt-BR')})` : ''}`),
      par('Situação', nomesEstadoCasa[tarefa.estado]),
      par('Prioridade', { alta: 'Urgente', normal: 'Normal', baixa: 'Pode esperar' }[tarefa.prioridade]),
      par('Responsável', tarefa.responsavel || 'Ninguém definido'),
      par('Quantidade', tarefa.quantidade),
      par('Estimado', tarefa.valorEstimado != null ? reaisCasa(tarefa.valorEstimado) : ''),
      par('Bem', tarefa.bemId ? `${tarefa.bemCodigo} · ${tarefa.bemNome}` : ''),
      par('Repete', rotina ? `${repeticaoCasa(rotina.intervalo, rotina.unidade)}${rotina.ativa ? '' : ' (pausada)'}` : ''),
      tarefa.estado === 'concluida' ? par('Conclusão', `${dataCasa(tarefa.concluidaEm)} por ${tarefa.executor}${tarefa.valor != null ? ` · ${reaisCasa(tarefa.valor)}` : ''}`) : null,
      par('Observação', tarefa.observacao)),
    tarefa.detalhes ? el('p', { style: 'margin:0;white-space:pre-line' }, tarefa.detalhes) : null,
    tarefa.bemId && pode('patrimonio') ? el('a', { class: 'botao secundario pequeno', style: 'align-self:flex-start',
      href: `/painel?aba=patrimonio&bem=${encodeURIComponent(tarefa.bemId)}` }, 'Ver bem no Patrimônio') : null);

  const anexos = el('div', { class: 'cg-chips' });
  function mostrarAnexos() {
    anexos.replaceChildren(...((tarefa.anexos || []).map((nome) => el('span', { class: 'cg-chips' },
      botao(nome.endsWith('.pdf') ? 'Abrir comprovante' : 'Abrir foto', async () => {
        try { const url = await urlAutenticada(`/api/casa/anexos/${nome}`); window.open(url, '_blank', 'noopener'); }
        catch (e) { erro.textContent = e.message; }
      }, 'secundario pequeno'),
      botao('Remover', async () => {
        if (!confirm('Remover este anexo?')) return;
        try { await api('DELETE', `/api/casa/tarefas/${tarefa.id}/anexos/${nome}`);
          tarefa.anexos = tarefa.anexos.filter((n) => n !== nome); mostrarAnexos(); await carregarCasa();
        } catch (e) { erro.textContent = e.message; }
      }, 'secundario pequeno')))));
    if (!(tarefa.anexos || []).length) anexos.append(el('span', { class: 'dica' }, 'Nenhum anexo.'));
  }
  mostrarAnexos();
  const arquivo = el('input', { type: 'file', accept: 'image/jpeg,image/png,application/pdf' });
  arquivo.addEventListener('change', async () => {
    const f = arquivo.files[0]; if (!f) return;
    if (f.size > 15 * 1024 * 1024) { erro.textContent = 'Arquivo maior que 15 MB.'; return; }
    try {
      const resposta = await api('POST', `/api/casa/tarefas/${tarefa.id}/anexos`, f, { bruto: true, tipo: f.type });
      tarefa.anexos = [...(tarefa.anexos || []), resposta.nome]; mostrarAnexos(); await carregarCasa();
    } catch (e) { erro.textContent = e.message; }
    arquivo.value = '';
  });
  corpo.append(
    el('p', { class: 'cg-secao' }, 'Fotos e comprovantes'), anexos,
    el('label', {}, 'Adicionar foto ou PDF (até 15 MB)', arquivo),
    el('p', { class: 'cg-secao' }, 'Acompanhamento'),
    el('ul', { class: 'cg-historico' }, ...(tarefa.historico || []).slice().reverse().map((h) => el('li', {},
      el('strong', {}, { criada: 'Criada', editada: 'Atualizada', concluida: 'Concluída' }[h.acao] || h.acao),
      ` · ${new Date(h.em).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' })}`,
      el('small', {}, `por ${h.por}${h.executor ? ` · executada por ${h.executor}` : ''}`)))),
    erro);

  const comecei = tarefa.estado === 'aberta' ? botao('Comecei', async () => {
    if (!casaSessaoValida(sessao)) return;
    try {
      await api('PUT', `/api/casa/tarefas/${tarefa.id}`, { estado: 'emAndamento' });
      dlg.close(); mensagem($('casa-resultado'), 'Marcada como em andamento.'); await carregarCasa();
    } catch (e) { erro.textContent = e.message; }
  }, 'secundario') : null;
  dlg.append(el('div', { class: 'cg-coluna' },
    cabecalhoCasa(tarefa.titulo, `${nomesTipoCasa[tarefa.tipo]} · ${tarefa.local || 'Local não informado'}`, dlg),
    corpo,
    el('div', { class: 'cg-pe' },
      el('div', {}, botao('Fechar', () => dlg.close(), 'secundario'),
        tarefa.estado !== 'concluida' ? botao('Editar', () => { dlg.close(); abrirFormularioCasa(tarefa, false); }, 'secundario') : null),
      casaAtiva(tarefa) ? el('div', {}, comecei, botao('✓ Concluir', () => { dlg.close(); abrirConclusaoCasa(tarefa); }, '')) : null)));
  dlg.showModal();
}

document.addEventListener('sessao-encerrada', () => {
  casaSessao++;
  document.querySelectorAll('dialog.gestao-casa-dialogo').forEach((d) => d.close());
  dadosCasa = { tarefas: [], rotinas: [] };
  responsaveisCasa = [];
  for (const id of ['casa-lista', 'casa-rotinas', 'casa-feitas', 'casa-faixa', 'casa-resumo', 'casa-resultado']) $(id)?.replaceChildren();
});
