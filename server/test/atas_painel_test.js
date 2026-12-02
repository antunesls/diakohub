const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ler = (arquivo) => fs.readFileSync(path.join(__dirname, '../web', arquivo), 'utf8');
const menu = require('../web/menu-lateral.js');

test('Atas têm seção no painel, menu protegido e link de ajuda', () => {
  const html = ler('painel.html');
  assert.match(html, /data-painel="atas"/);
  assert.match(html, /href="\/ajuda\/atas"/);
  for (const id of ['atas-nova', 'atas-busca', 'atas-tipo', 'atas-status', 'atas-ano', 'atas-lista', 'atas-pendentes', 'atas-resultado']) {
    assert.match(html, new RegExp(`id="${id}"`), id);
  }
  const operacao = menu.gruposPermitidos(['atas']).flatMap((g) => g.itens);
  assert.deepEqual(operacao.map((i) => i.id), ['atas']);
  assert.equal(operacao[0].badge, 'badge-atas');
  assert.ok(!menu.gruposPermitidos(['painel']).flatMap((g) => g.itens).some((i) => i.id === 'atas'));
});

test('atas.js carrega antes de painel.js, que registra carregarAtas no mapa carregar', () => {
  const html = ler('painel.html');
  const scripts = [...html.matchAll(/<script src="\/([^"?]+)\?v=\d+"><\/script>/g)].map((m) => m[1]);
  assert.ok(scripts.indexOf('atas.js') >= 0 && scripts.indexOf('atas.js') < scripts.indexOf('painel.js'));
  assert.match(ler('painel.js'), /atas: carregarAtas,/);
  const script = ler('atas.js');
  assert.match(script, /async function carregarAtas\(/);
  for (const rota of ['/api/atas', '/api/atas/encaminhamentos', '/api/atas/pessoas', '/finalizar', '/reabrir',
    '/aprovar', '/retificar', '/pdf', '/email', '/anexos']) {
    assert.ok(script.includes(rota), rota);
  }
});

test('página de ajuda explica numeração, aprovação, sigilo e e-mail', () => {
  const ajuda = ler('ajuda-atas.html');
  for (const ancora of ['tipos', 'fluxo', 'retificacao', 'encaminhamentos', 'sigilo', 'pdf', 'acesso']) {
    assert.match(ajuda, new RegExp(`id="${ancora}"`), ancora);
  }
});

test('passo a passo da ata: situação de cada passo e o passo que abre sozinho', () => {
  const js = ler('atas.js');
  const vm = require('node:vm');
  const corte = (ini, fim) => js.slice(js.indexOf(ini), js.indexOf(fim));
  const trecho = [
    corte('const tiposAtaFormais', 'const statusAta'),
    corte('const dataAta', 'function tituloAta'),
    corte('const PASSOS_ATA', 'let ataAtual'),
  ].join('\n');
  const ctx = {};
  vm.runInNewContext(`${trecho}; this.situacao = situacaoPassosAta; this.sugerido = passoSugeridoAta; this.passos = PASSOS_ATA;`, ctx);
  const st = (a) => { const s = ctx.situacao(a); return ctx.passos.map((p) => s[p.id].st).join(' '); };
  const sug = (a) => ctx.sugerido(a, ctx.situacao(a));

  assert.equal(ctx.passos.length, 8);
  assert.equal(sug({ tipo: 'conselho' }), 'reuniao', 'ata nova começa pela reunião');
  const rascunho = { id: 'a1', tipo: 'conselho', status: 'rascunho', data: '2026-11-10', presidente: 'Pr. Paulo', secretario: 'Ana' };
  assert.equal(st(rascunho), 'feito falta falta opcional falta espera espera espera');
  assert.equal(sug(rascunho), 'presenca');
  const escrita = { ...rascunho, presentes: [{ nome: 'Ana' }], ausentes: [{ nome: 'Bruno' }], pauta: [{ titulo: 'Orçamento', deliberacao: 'Aprovado' }] };
  assert.equal(sug(escrita), 'finalizar');
  assert.equal(ctx.situacao(escrita).presenca.resumo, '1 presente · 1 ausente');
  assert.equal(ctx.situacao({ ...escrita, pauta: [{ titulo: 'x' }] }).pauta.st, 'anda', 'assunto sem decisão');

  const finalizada = { ...escrita, status: 'finalizada', numero: 3, ano: 2026 };
  assert.equal(sug(finalizada), 'aprovacao');
  assert.equal(ctx.situacao(finalizada).finalizar.resumo, 'nº 3/2026');
  const aprovada = { ...finalizada, status: 'aprovada', aprovadaEm: '2026-12-01' };
  assert.equal(sug(aprovada), 'assinaturas');
  assert.equal(sug({ ...aprovada, anexos: ['x.pdf'] }), 'enviar');

  // Reunião de ministério: não passa por aprovação; enviada e encaminhamentos cumpridos fecham tudo.
  const ministerio = { ...escrita, tipo: 'ministerio', titulo: 'Planejamento', status: 'finalizada', anexos: ['f.jpg'],
    encaminhamentos: [{ descricao: 'x', concluido: true }], historico: [{ acao: 'enviada por e-mail' }] };
  assert.equal(st(ministerio), 'feito feito feito feito feito na feito feito');
  assert.equal(st({ ...ministerio, historico: [] }).split(' ')[7], 'anda');
});
