const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  cultosDaImagemEscala, linhaMusicaEscala, montarImagemEscala, quebrarTextoEscala, nomeArquivoImagemEscala,
  colunasImagemEscala, notaExtensaImagemEscala, notaResumoImagemEscala, larguraImagemEscala, primeiroNomeImagemEscala,
  escalaImagemEscala, fatorImagemEscala,
} = require('../web/escala-imagem.js');

const web = (nome) => fs.readFileSync(path.join(__dirname, '../web', nome), 'utf8');

const CULTOS = [
  {
    id: 'domingo', rotulo: 'Domingo, 06/12', horaTexto: '19h', nome: 'Culto de Celebração', ceia: true,
    funcoes: { louvor: ['Ministro', 'Vocal', 'Bateria'], pastoral: [] },
    louvor: { Ministro: [{ id: 'a', nome: 'Ana Paula' }], Vocal: [{ id: 'b', nome: 'Bia' }, { id: 'c', nome: 'Caio' }], Bateria: [] },
    pastoral: {},
    musicas: [
      { titulo: 'Bondade de Deus', tom: 'G', primeiraNota: 'D' },
      { titulo: 'Lugar Secreto', tom: '', primeiraNota: '' },
    ],
    observacoes: { louvor: 'Ensaio sábado às 17h.' },
    observacoesInternas: { louvor: 'Fulano não pode no domingo.' },
  },
  {
    id: 'sem-ninguem', rotulo: 'Quarta, 09/12', horaTexto: '20h', nome: 'Culto de Oração', ceia: false,
    funcoes: { louvor: ['Vocal'], pastoral: ['Pregação'] },
    louvor: { Vocal: [] }, pastoral: { Pregação: [] }, musicas: [],
  },
  {
    id: 'pastoral', rotulo: 'Domingo, 13/12', horaTexto: '19h', nome: 'Culto da Família', ceia: false, tema: 'A casa',
    funcoes: { louvor: [], pastoral: ['Pregação'] },
    louvor: {}, pastoral: { Pregação: [{ id: 'p', nome: 'Pastor João' }] },
    musicas: [{ titulo: 'Não entra no pastoral', tom: 'C' }],
    observacoes: {}, observacoesInternas: { pastoral: 'Assunto reservado.' },
  },
];

test('imagem leva só cultos com pessoas na aba e esconde funções vazias', () => {
  assert.deepEqual(cultosDaImagemEscala(CULTOS, 'louvor').map((c) => c.id), ['domingo']);
  assert.deepEqual(cultosDaImagemEscala(CULTOS, 'pastoral').map((c) => c.id), ['pastoral']);
  assert.deepEqual(cultosDaImagemEscala(CULTOS, 'infantil'), []);
  assert.deepEqual(cultosDaImagemEscala(undefined, 'louvor'), []);

  const blocos = montarImagemEscala({ titulo: 'Escala do louvor', subtitulo: 'Dezembro de 2026', tipo: 'louvor', mes: '2026-12', cultos: CULTOS });
  assert.equal(blocos.rodape, '');
  const comRodape = montarImagemEscala({ titulo: 'Escala do louvor', subtitulo: 'Dezembro de 2026', tipo: 'louvor', mes: '2026-12',
    rodape: 'https://igreja.example/minha-escala', cultos: CULTOS });
  assert.equal(comRodape.rodape, 'https://igreja.example/minha-escala');
  assert.equal(blocos.cultos.length, 1);
  const c = blocos.cultos[0];
  assert.equal(c.data, 'Domingo, 06/12 · 19h');
  assert.equal(c.nome, 'Culto de Celebração');
  assert.equal(c.ceia, true);
  assert.deepEqual(c.funcoes.map((f) => [f.nome, f.pessoas]), [
    ['Ministro', ['Ana']],
    ['Vocal', ['Bia', 'Caio']],
  ]);
  assert.deepEqual(c.musicas, ['Bondade de Deus (G · 1ª nota D)', 'Lugar Secreto']);
  assert.equal(c.observacao, 'Ensaio sábado às 17h.');
  assert.doesNotMatch(JSON.stringify(blocos), /Fulano|reservado/, 'observação interna nunca entra');
});

test('pastoral não leva músicas e o mês vazio não gera imagem', () => {
  const blocos = montarImagemEscala({ titulo: 'Escala pastoral', subtitulo: 'Dezembro de 2026', tipo: 'pastoral', mes: '2026-12', cultos: CULTOS });
  assert.deepEqual(blocos.cultos.map((c) => c.id || c.nome), ['Culto da Família']);
  assert.deepEqual(blocos.cultos[0].musicas, []);
  assert.equal(blocos.cultos[0].tema, 'A casa');

  const vazio = montarImagemEscala({ titulo: 'Escala do infantil', subtitulo: 'Dezembro de 2026', tipo: 'infantil', mes: '2026-12', cultos: CULTOS });
  assert.deepEqual(vazio.cultos, []);
  assert.match(web('escalas.js'), /Nenhuma pessoa escalada nesta aba para gerar a imagem\./);
});

test('textos da imagem: música com tom e 1ª nota, quebra de linha e nome do arquivo', () => {
  assert.equal(linhaMusicaEscala({ titulo: 'Santo', tom: 'G', primeiraNota: 'D' }), 'Santo (G · 1ª nota D)');
  assert.equal(linhaMusicaEscala({ titulo: 'Santo', tom: 'G' }), 'Santo (G)');
  assert.equal(linhaMusicaEscala({ titulo: 'Santo' }), 'Santo');

  const ctx = { measureText: (s) => ({ width: s.length * 10 }) };
  assert.deepEqual(quebrarTextoEscala(ctx, 'um dois tres quatro', 50), ['um', 'dois', 'tres', 'quatro']);
  assert.deepEqual(quebrarTextoEscala(ctx, '', 50), ['']);
  assert.deepEqual(quebrarTextoEscala(ctx, 'um dois', 200), ['um dois']);

  assert.equal(nomeArquivoImagemEscala({ tipo: 'louvor', mes: '2026-12' }), 'escala-louvor-2026-12-retrato.png');
  assert.equal(nomeArquivoImagemEscala({ tipo: 'louvor', mes: '2026-12', formato: 'paisagem' }), 'escala-louvor-2026-12-paisagem.png');
  assert.equal(nomeArquivoImagemEscala({ tipo: 'louvor', mes: '2026-12', formato: 'retrato', semana: '2026-12-07' }),
    'escala-louvor-2026-12-semana-2026-12-07-retrato.png');
  assert.equal(nomeArquivoImagemEscala({}), 'escala-mes-retrato.png');
});

test('paisagem usa só as funções com pessoas, na ordem da escala, e destaca notas longas', () => {
  const blocos = montarImagemEscala({
    titulo: 'Escala do louvor', subtitulo: 'Dezembro de 2026', tipo: 'louvor', mes: '2026-12', formato: 'paisagem',
    ordemFuncoes: ['Ministro', 'Vocal', 'Bateria', 'Projeção'], cultos: CULTOS,
  });
  assert.equal(blocos.formato, 'paisagem');
  assert.deepEqual(blocos.colunas, ['Ministro', 'Vocal'], 'Bateria vazia fica fora, Projeção não existe');
  assert.deepEqual(colunasImagemEscala([], 'louvor', ['Ministro']), []);

  assert.equal(notaExtensaImagemEscala('curta'), false);
  assert.equal(notaExtensaImagemEscala('x'.repeat(161)), true);
  assert.equal(notaExtensaImagemEscala('linha\noutra'), true);
  assert.equal(notaResumoImagemEscala('curta'), 'curta');
  assert.match(notaResumoImagemEscala('x'.repeat(161)), /Ver observações dos cultos/);

  assert.equal(larguraImagemEscala(blocos), 1920);
  assert.equal(larguraImagemEscala({ formato: 'retrato' }), 1080);
  assert.equal(montarImagemEscala({ tipo: 'louvor', formato: 'qualquer', cultos: [] }).formato, 'retrato');
});

test('uma semana leva só os cultos dela e o nome do arquivo registra o período', () => {
  const domingo = CULTOS.find((c) => c.id === 'domingo');
  const blocos = montarImagemEscala({
    titulo: 'Escala do louvor', subtitulo: 'Semana de 07/12 a 13/12 · Dezembro de 2026', tipo: 'louvor',
    mes: '2026-12', formato: 'retrato', semana: '2026-12-07', cultos: [domingo],
  });
  assert.equal(blocos.semana, '2026-12-07');
  assert.equal(blocos.cultos.length, 1);
  assert.equal(nomeArquivoImagemEscala(blocos), 'escala-louvor-2026-12-semana-2026-12-07-retrato.png');

  const js = web('escalas.js');
  assert.match(js, /new Set\(comPessoas\.map\(\(c\) => segundaDaSemanaEscala\(c\.data\)\)\)/);
  assert.match(js, /segundaDaSemanaEscala\(c\.data\) === semana/);
  assert.match(js, /formato: 'paisagem'/);
});

test('nomes curtos como no PDF: primeiro nome, título junto e inicial quando o mapa manda', () => {
  assert.equal(primeiroNomeImagemEscala('Ana Paula'), 'Ana');
  assert.equal(primeiroNomeImagemEscala('  Maria Clara Nascimento  '), 'Maria');
  assert.equal(primeiroNomeImagemEscala('Pr. João Silva'), 'Pr. João');
  assert.equal(primeiroNomeImagemEscala(''), '');
  const blocos = montarImagemEscala({
    titulo: 'Escala do louvor', subtitulo: 'Dezembro de 2026', tipo: 'louvor', mes: '2026-12', formato: 'retrato',
    nomes: { a: 'Ana P.', b: 'Bia', c: 'Caio' }, cultos: CULTOS,
  });
  assert.deepEqual(blocos.cultos[0].funcoes.map((f) => f.pessoas), [['Ana P.'], ['Bia', 'Caio']]);
});

test('qualidade vira fator de pixels e Alta (2×) é o padrão', () => {
  assert.equal(escalaImagemEscala('padrao'), 1);
  assert.equal(escalaImagemEscala('alta'), 2);
  assert.equal(escalaImagemEscala('maxima'), 3);
  assert.equal(escalaImagemEscala(undefined), 2, 'sem escolha usa Alta');
  assert.equal(escalaImagemEscala('outra'), 2);
  assert.equal(escalaImagemEscala(1), 1);
  assert.equal(escalaImagemEscala(3), 3);
  assert.equal(escalaImagemEscala(9), 3, 'limita em 3×');

  assert.equal(fatorImagemEscala({ qualidade: 'maxima' }, 1000), 3);
  assert.equal(fatorImagemEscala({ qualidade: 'maxima' }, 9000), 2, '3× passaria de 20.000 px de altura');
  assert.equal(fatorImagemEscala({ qualidade: 'maxima' }, 12000), 1);
  assert.equal(fatorImagemEscala({ qualidade: 'alta' }, 30000), 1);

  const blocos = montarImagemEscala({ titulo: 'Escala', subtitulo: 'Dezembro', tipo: 'louvor', mes: '2026-12', cultos: CULTOS });
  assert.equal(blocos.qualidade, 'alta');
  assert.equal(montarImagemEscala({ tipo: 'louvor', qualidade: 'maxima', cultos: [] }).qualidade, 'maxima');
  assert.equal(montarImagemEscala({ tipo: 'louvor', qualidade: 'xyz', cultos: [] }).qualidade, 'alta');
});

test('logo do PDF tem pixels de sobra para o cabeçalho', () => {
  const b = fs.readFileSync(path.join(__dirname, '../web/logo.png'));
  assert.equal(b.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');
  assert.ok(b.readUInt32BE(16) >= 1200, 'largura mínima de 1200 px');
});

test('painel oferece a imagem ao lado do PDF, com formatos, período e sem HTML inseguro', () => {
  const html = web('painel.html');
  const iImprimir = html.indexOf('id="escala-imprimir"');
  const iImagem = html.indexOf('id="escala-imagem"');
  assert.ok(iImprimir !== -1 && iImagem > iImprimir, 'botão Gerar imagem logo depois de Gerar PDF');
  assert.match(html, /id="dlg-imagem-escala"/);
  assert.match(html, /id="imagem-escala-controles"/);
  assert.match(html, /id="imagem-escala-previa"/);
  assert.match(html, /id="imagem-escala-baixar"/);
  assert.match(html, /id="imagem-escala-compartilhar"/);
  assert.match(html, /\.imagem-escala-escolhas \{ display: grid; grid-template-columns: minmax/);
  assert.match(html, /\.imagem-escala-qualidades button\[aria-pressed="true"\]/);
  assert.match(html, /imagem-escala-previa canvas \{ display: block; width: 100%; height: auto; \}/);

  const js = web('escala-imagem.js');
  assert.doesNotMatch(js, /innerHTML/);
  assert.match(js, /navigator\.canShare/);
  assert.match(js, /toBlob/);
  assert.doesNotMatch(js, /qr-minha-escala|drawImage\(qr/, 'sem QR no rodapé da imagem');
  assert.match(js, /Paisagem · quadro do mês/);
  assert.match(js, /Retrato · cartões por culto/);
  assert.match(js, /Todas as semanas/);
  assert.match(js, /'padrao', 'Padrão', '1×'/, 'controle de qualidade');
  assert.match(js, /Alta \(2×\) já fica nítida/);
  assert.match(web('escalas.js'), /nomes: escala\.nomesGrade \|\| \{\}/);
  assert.match(web('escalas.js'), /qualidade: 'alta'/);
  assert.match(web('escalas.js'), /blocosPara: \(formato, semana, qualidade\) => montarImagemEscala\(/);
  assert.match(web('escalas.js'), /rodape: location\.origin \+ '\/minha-escala'/);
  assert.match(web('escalas.js'), /cultosDaImagemEscala\(d\.cultos, tipo\)/);
});
