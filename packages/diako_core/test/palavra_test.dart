import 'package:diako_core/diako_core.dart';
import 'package:test/test.dart';

List<String> refs(String texto) => [for (final r in acharReferencias(texto)) r.ref.abreviada];

void main() {
  group('achar referências', () {
    test('abreviações e nomes, com ponto ou dois-pontos', () {
      expect(refs('Leia Jo 3.16 e depois João 3:17.'), ['Jo 3.16', 'Jo 3.17']);
      expect(refs('Paulo repete em 1Co 11.23-24 e em 1 Coríntios 13:4-7.'), ['1Co 11.23-24', '1Co 13.4-7']);
      expect(refs('Veja I Coríntios 13.13'), ['1Co 13.13']);
      expect(refs('Gênesis 1.1, Genesis 1.2 e Êxodo 20.3'), ['Gn 1.1', 'Gn 1.2', 'Êx 20.3']);
    });

    test('listas e intervalos de versículos', () {
      expect(refs('Rm 8.28,31'), ['Rm 8.28,31']);
      expect(refs('Rm 8.28-30, 31'), ['Rm 8.28-30,31']);
      expect(acharReferencias('Sl 23.1-3').single.ref.ids, ['19023001', '19023002', '19023003']);
    });

    test('Jó e João não se confundem', () {
      expect([for (final r in acharReferencias('Jó 19.25 e Jo 1.1')) r.ref.livro.nome], ['Jó', 'João']);
      expect(acharReferencias('1Jo 4.8').single.ref.livro.nome, '1 João');
    });

    test('abreviação precisa de maiúscula e versículo: "os 3 irmãos" não é Oseias', () {
      expect(refs('Chamou os 3 irmãos. At 2 dias dali.'), isEmpty);
      expect(refs('Os 6.6'), ['Os 6.6']);
    });

    test('nome completo só com o capítulo fica incompleto', () {
      final r = acharReferencias('Lemos o Salmo 23 juntos.').single;
      expect(r.original, 'Salmo 23');
      expect(r.ref.completa, isFalse);
      expect(r.ref.nome, 'Salmos 23');
    });

    test('posição no texto e nome completo para o telão', () {
      const texto = 'como diz Romanos 5.8, Deus prova';
      final r = acharReferencias(texto).single;
      expect(texto.substring(r.inicio, r.fim), 'Romanos 5.8');
      expect(r.ref.nome, 'Romanos 5.8');
    });

    test('ler referência digitada no ajuste', () {
      expect(lerReferencia(' Jo 5.24 ')?.abreviada, 'Jo 5.24');
      expect(lerReferencia('qualquer coisa'), isNull);
      expect(lerReferencia('Jo 5.24 e mais'), isNull);
    });
  });

  group('trechos', () {
    test('linha em branco separa, # é tópico, quebras simples juntam', () {
      final t = dividirEmTrechos('Introdução curta.\n\n# 1 · A mesa\nPrimeira linha\nsegunda linha.\n\nOutro parágrafo.');
      expect([for (final x in t) (x.numero, x.topico, x.texto)], [
        (1, '', 'Introdução curta.'),
        (2, '1 · A mesa', 'Primeira linha segunda linha.'),
        (3, '1 · A mesa', 'Outro parágrafo.'),
      ]);
    });

    test('parágrafo longo é cortado nas frases', () {
      final frase = 'Esta é uma frase de exemplo com algumas palavras. ';
      final t = dividirEmTrechos(frase * 20, maximo: 200);
      expect(t.length, greaterThan(1));
      expect(t.every((x) => x.texto.length <= 200), isTrue);
      expect(t.map((x) => x.texto).join(' '), (frase * 20).trim());
    });
  });

  group('análise com as decisões do pastor', () {
    const texto = 'Como diz Romanos 5.8.\n\nLemos o Salmo 23 e Jo 3.16.';

    test('sem decisão: pendente ou incompleta', () {
      final t = analisarPalavra(texto, {});
      expect(t[0].referencias.single.status, StatusReferencia.pendente);
      expect(t[1].referencias.map((r) => r.status), [StatusReferencia.incompleta, StatusReferencia.pendente]);
      expect(t[1].referencias.first.projetavel, isFalse);
    });

    test('confirmar, ignorar e ajustar', () {
      final t = analisarPalavra(texto, {
        'Romanos 5.8': const DecisaoReferencia(StatusReferencia.confirmada),
        'Salmo 23': const DecisaoReferencia(StatusReferencia.confirmada, 'Sl 23.1-6'),
        'Jo 3.16': const DecisaoReferencia(StatusReferencia.ignorada),
      });
      expect(t[0].referencias.single.projetavel, isTrue);
      expect(t[1].referencias.first.ref?.abreviada, 'Sl 23.1-6');
      expect(t[1].referencias.first.status, StatusReferencia.confirmada);
      expect(t[1].referencias.last.projetavel, isFalse);
    });

    test('pendências para marcar como pronta', () {
      final p = Palavra(id: 'p', titulo: 'Em memória de mim', autorId: 'u', texto: texto);
      expect(p.pendencias(), containsAll(['Falta a data do culto.', 'Há versículos para conferir.']));
      final ok = Palavra(id: 'p', titulo: 'T', autorId: 'u', data: '2026-11-02', texto: 'Só texto, sem versículos.');
      expect(ok.pendencias(), isEmpty);
    });

    test('a do culto leva só o que dá para projetar, e os tópicos', () {
      final p = Palavra(id: 'p', titulo: 'T', autorId: 'u', texto: '# Abertura\n$texto\n\n# Apelo\nVenha.');
      final c = PalavraDoCulto.fromJson(PalavraDoCulto.de(p).toJson());
      expect(c.trechos.expand((t) => t.referencias).map((r) => r.ref!.abreviada), ['Rm 5.8', 'Jo 3.16']);
      expect(c.topicos, [('Abertura', 0), ('Apelo', 2)]);
    });
  });

  group('busca e resumo', () {
    final p = Palavra(
      id: 'p',
      titulo: 'Em memória de mim',
      autorId: 'u',
      autorNome: 'Pr. Marcos',
      data: '2026-11-01',
      serie: 'Ceia do Senhor',
      texto: '# A mesa (10 min)\nPaulo repete: 1Co 11.23-24. **A graça chegou primeiro.**\n\n'
          '# O convite\nComo diz Romanos 5.8, Deus prova o seu amor.',
      decisoes: {'1Co 11.23-24': const DecisaoReferencia(StatusReferencia.confirmada)},
    );

    test('busca por texto sem acento, série e versículo citado', () {
      expect(palavraCorresponde(p, 'memoria'), isTrue);
      expect(palavraCorresponde(p, 'ceia do'), isTrue);
      expect(palavraCorresponde(p, 'graça'), isTrue);
      expect(palavraCorresponde(p, '1Co 11'), isTrue, reason: 'capítulo citado');
      expect(palavraCorresponde(p, '1 Coríntios 11.24'), isTrue, reason: 'versículo dentro do intervalo');
      expect(palavraCorresponde(p, '1Co 11.30'), isFalse);
      expect(palavraCorresponde(p, 'Rm 5'), isTrue, reason: 'pendente também conta na busca');
      expect(palavraCorresponde(p, 'batismo'), isFalse);
      expect(palavraCorresponde(p, ''), isTrue);
    });

    test('resumo para o WhatsApp', () {
      expect(resumoDaPalavra(p), [
        '*Em memória de mim*',
        'Domingo, 01/11 · Pr. Marcos · Série: Ceia do Senhor',
        '',
        '*Tópicos*',
        '• A mesa',
        '• O convite',
        '',
        '*Versículos*',
        '• 1 Coríntios 11.23-24',
        '• Romanos 5.8',
        '',
        '*Para guardar*',
        '“A graça chegou primeiro.”',
      ].join('\n'));
    });
  });

  group('frases de destaque', () {
    test('tira as marcas e guarda as frases; marca solta some', () {
      final marcado = extrairDestaques('Repare: **A graça chegou primeiro.** E mais.');
      expect(marcado.texto, 'Repare: A graça chegou primeiro. E mais.');
      expect(marcado.destaques, ['A graça chegou primeiro.']);
      final solto = extrairDestaques('Sem par ** aqui');
      expect(solto.texto, 'Sem par  aqui');
      expect(solto.destaques, isEmpty);
      expect(slideDestaque(' A graça chegou primeiro. '), '“A graça chegou primeiro.”');
    });

    test('no trecho: texto limpo, referências na posição certa e destaques para o tablet', () {
      final p = Palavra(id: 'p', titulo: 'T', autorId: 'u', texto: '**A mesa foi posta.** Paulo repete: 1Co 11.23-24.');
      final t = p.trechos.single;
      expect(t.texto, 'A mesa foi posta. Paulo repete: 1Co 11.23-24.');
      expect(t.destaques, ['A mesa foi posta.']);
      final r = t.referencias.single;
      expect(t.texto.substring(r.inicio, r.fim), '1Co 11.23-24');
      final c = PalavraDoCulto.fromJson(PalavraDoCulto.de(p).toJson());
      expect(c.trechos.single.destaques, ['A mesa foi posta.']);
    });
  });

  group('tempo por tópico', () {
    test('lê o tempo escrito no tópico e tira do título', () {
      expect(lerTopico('# A mesa preparada (10 min)'), (titulo: 'A mesa preparada', minutos: 10));
      expect(lerTopico('## Apelo [5 minutos]'), (titulo: 'Apelo', minutos: 5));
      expect(lerTopico('# Introdução'), (titulo: 'Introdução', minutos: null));
      expect(lerTopico('# Salmo 23 (2 vezes)'), (titulo: 'Salmo 23 (2 vezes)', minutos: null));
      final t = dividirEmTrechos('# A mesa (10 min)\nTexto.');
      expect(t.single.topico, 'A mesa');
    });

    test('minutos de cada tópico vão para o tablet', () {
      const texto = '# Introdução (3 min)\nA.\n\n# 1 · A mesa (10 min)\nB.\n\n# Apelo\nC.';
      expect(minutosDosTopicos(texto), {'Introdução': 3, '1 · A mesa': 10});
      final p = Palavra(id: 'p', titulo: 'T', autorId: 'u', texto: texto);
      final c = PalavraDoCulto.fromJson(PalavraDoCulto.de(p).toJson());
      expect(c.minutosTopicos, {'Introdução': 3, '1 · A mesa': 10});
      expect(c.topicos.map((t) => t.$1), ['Introdução', '1 · A mesa', 'Apelo']);
    });

    test('desvio: atraso com que o tópico começou mais o que ele estourou', () {
      int? desvio(int atual, int desdeInicio, int noTopico) => desvioDaPregacao(
            minutosPorTopico: const [5, 10, null, 10],
            atual: atual,
            desdeOInicio: Duration(minutes: desdeInicio),
            noTopico: Duration(minutes: noTopico),
          );
      expect(desvio(0, 3, 3), 0, reason: 'no tempo');
      expect(desvio(1, 7, 1), 1, reason: 'começou o tópico 2 com 1 min de atraso');
      expect(desvio(1, 5, 2), -2, reason: 'começou 2 min antes do previsto');
      expect(desvio(1, 18, 12), 3, reason: '1 min de atraso no início mais 2 de estouro');
      expect(desvio(2, 20, 2), isNull, reason: 'tópico sem tempo');
      expect(desvio(3, 22, 1), 6, reason: 'tópico sem tempo conta zero no previsto');
    });
  });

  test('situação: rascunho, pronta e pregada', () {
    Palavra p(bool pronta, String data) => Palavra(id: 'p', titulo: 'T', autorId: 'u', pronta: pronta, data: data);
    expect(p(false, '2026-11-02').situacao('2026-11-02'), 'rascunho');
    expect(p(true, '2026-11-02').situacao('2026-11-02'), 'pronta');
    expect(p(true, '2026-11-01').situacao('2026-11-02'), 'pregada');
  });

  test('json ida e volta, com decisões e versões', () {
    final p = Palavra(
      id: 'p',
      titulo: 'T',
      autorId: 'u',
      data: '2026-11-02',
      decisoes: {'Salmo 23': const DecisaoReferencia(StatusReferencia.confirmada, 'Sl 23.1')},
      versoes: [VersaoPalavra(em: DateTime(2026, 10, 30), por: 'Pr. Marcos', titulo: 'T0', texto: 'antes')],
    );
    final volta = Palavra.fromJson(p.toJson());
    expect(volta.decisoes['Salmo 23']!.ajuste, 'Sl 23.1');
    expect(volta.versoes.single.texto, 'antes');
    expect(() => Palavra.fromJson({...p.toJson(), 'data': '02/11'}), throwsFormatException);
  });

  group('imagens na Palavra', () {
    const mapa = ImagemPalavra(id: 'i1', legenda: 'Mapa de Israel', arquivo: 'a.jpg', miniatura: 'a-m.jpg');
    const caminho = ImagemPalavra(id: 'i2', legenda: 'Caminho no deserto', arquivo: 'b.jpg', miniatura: 'b-m.jpg', legendaNoTelao: true);

    test('tira as marcas do texto e guarda as legendas', () {
      final r = extrairImagens('Veja o mapa [Imagem: Mapa de Israel] . E siga [imagem:caminho].');
      expect(r.texto, 'Veja o mapa. E siga.');
      expect(r.legendas, ['Mapa de Israel', 'caminho']);
      expect(extrairImagens('Sem marca  aqui').texto, 'Sem marca  aqui');
      expect(extrairImagens('Vazia [Imagem: ] fim').legendas, isEmpty);
      expect(marcaImagem(' Mapa '), '[Imagem: Mapa]');
      expect(chaveLegenda('  MAPA   de Israél '), chaveLegenda('mapa de israel'));
    });

    test('marca no meio do parágrafo fica no trecho, com a imagem achada pela legenda', () {
      final t = analisarPalavra('Em Jo 3.16 [Imagem: mapa de israel] vemos.', {}, imagens: [mapa]);
      expect(t.single.texto, 'Em Jo 3.16 vemos.');
      expect(t.single.referencias.single.original, 'Jo 3.16');
      expect(t.single.texto.substring(t.single.referencias.single.inicio, t.single.referencias.single.fim), 'Jo 3.16');
      expect(t.single.imagens.single.id, 'i1');
    });

    test('parágrafo só de imagem não vira trecho: vai para o anterior do tópico ou para o seguinte', () {
      const texto = '# Um\n[Imagem: Mapa de Israel]\n\nPrimeiro.\n\n[Imagem: Caminho no deserto]\n\n# Dois\nSegundo.';
      final t = analisarPalavra(texto, {}, imagens: [mapa, caminho]);
      expect(t.map((x) => x.numero), [1, 2]);
      expect(t[0].texto, 'Primeiro.');
      expect(t[0].imagens.map((i) => i.id), ['i1', 'i2']);
      expect(t[1].imagens, isEmpty);
    });

    test('imagem no fim, num tópico sem texto, fica no último trecho', () {
      final t = analisarPalavra('Texto.\n\n# Fim\n[Imagem: Mapa de Israel]', {}, imagens: [mapa]);
      expect(t.single.imagens.single.id, 'i1');
    });

    test('legenda sem imagem: marca não encontrada e pendência para ficar pronta', () {
      final p = Palavra(id: 'p', titulo: 'T', autorId: 'u', data: '2026-12-20', texto: 'Olhe [Imagem: Pastor] aqui.', imagens: [mapa]);
      expect(p.trechos.single.imagens.single.encontrada, isFalse);
      expect(p.pendencias(), contains('Há marcas de imagem sem imagem enviada com essa legenda.'));
    });

    test('destaque e imagem no mesmo trecho', () {
      final t = analisarPalavra('**Deus é refúgio.** [Imagem: Mapa de Israel]', {}, imagens: [mapa]);
      expect(t.single.destaques, ['Deus é refúgio.']);
      expect(t.single.imagens.single.id, 'i1');
    });

    test('Palavra e Palavra do culto guardam as imagens; o tablet só recebe as citadas e achadas', () {
      final p = Palavra(id: 'p', titulo: 'T', autorId: 'u', texto: 'A [Imagem: Caminho no deserto] [Imagem: Outra]', imagens: [mapa, caminho]);
      final volta = Palavra.fromJson(p.toJson());
      expect(volta.imagens.map((i) => i.legenda), ['Mapa de Israel', 'Caminho no deserto']);
      expect(volta.imagens[1].legendaNoTelao, isTrue);
      expect(Palavra.fromJson({...p.toJson()}..remove('imagens')).imagens, isEmpty);
      final culto = PalavraDoCulto.fromJson(PalavraDoCulto.de(p).toJson());
      expect(culto.imagens.map((i) => i.id), ['i2']);
      expect(culto.trechos.single.imagens.map((i) => i.legenda), ['Caminho no deserto']);
      expect(culto.imagem(culto.trechos.single.imagens.single)!.caminhoHolyrics, 'DiakoHub/palavras/b.jpg');
    });
  });
}
