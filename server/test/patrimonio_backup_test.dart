import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/auth.dart';
import 'package:diako_server/patrimonio.dart';
import 'package:diako_server/patrimonio_api.dart';
import 'package:diako_server/store.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test(
      'backup inclui fotos privadas do patrimônio mas nunca as concessões de acesso',
      () async {
    final tmp = await Directory.systemTemp.createTemp('patrimonio_backup');
    final dados = p.join(tmp.path, 'data');
    final store = Store(dados);
    try {
      await store.carregar();
      final pasta = Directory(p.join(dados, 'patrimonio-fotos'));
      await pasta.create();
      const nome = '0123456789abcdef0123.jpg';
      await File(p.join(pasta.path, nome)).writeAsBytes([1, 2, 3]);
      await File(p.join(dados, 'patrimonio-acessos.json'))
          .writeAsString('{"segredo":"nao-exportar"}');
      final backup = Backup(pastaDados: dados);
      final zip = await backup.executar();
      final arquivo = ZipDecoder().decodeBytes(await zip.readAsBytes());
      expect(arquivo.findFile('patrimonio-fotos/$nome'), isNotNull);
      expect(arquivo.files.any((f) => f.name.contains('patrimonio-acessos')),
          isFalse);
    } finally {
      await store.fechar();
      await tmp.delete(recursive: true);
    }
  });

  group('restauração patrimonial', () {
    late Directory tmp;
    late Store store;
    late Patrimonio patrimonio;
    late Backup backup;
    late Map<String, List<Map<String, dynamic>>> valido;
    var falharGravacao = false;
    final conta = Conta.principal;
    const foto = '0123456789abcdef0123.jpg';
    const nomes = [
      'ministerios',
      'membros',
      'patrimonioBens',
      'patrimonioConferencias'
    ];

    Map<String, List<Map<String, dynamic>>> copiar() => {
          for (final e in valido.entries)
            e.key: [
              for (final d in e.value)
                jsonDecode(jsonEncode(d)) as Map<String, dynamic>
            ],
        };
    List<int> zip(Map<String, List<Map<String, dynamic>>> snapshot,
        {bool injetarAcessos = false, bool comFoto = false}) {
      final arquivo = Archive();
      for (final e in snapshot.entries) {
        arquivo
            .add(ArchiveFile.string('data/${e.key}.json', jsonEncode(e.value)));
      }
      if (injetarAcessos) {
        for (final caminho in [
          'data/patrimonio-acessos.json',
          'patrimonio-acessos.json',
          'data/patrimonioAcessos.json'
        ]) {
          arquivo.add(ArchiveFile.string(caminho,
              '[{"usuarioId":"intruso","ministerioId":"igreja","nivel":"gestao"}]'));
        }
      }
      if (comFoto)
        arquivo.add(ArchiveFile.bytes('patrimonio-fotos/$foto', [1, 2, 3]));
      return ZipEncoder().encodeBytes(arquivo);
    }

    Restauracao restauracao([Backup? outro]) => Restauracao(
          store: store,
          backup: outro ?? backup,
          pastaDados: store.pasta,
          pastaCartazes: p.join(store.pasta, 'cartazes'),
        );
    Future<void> rejeitar(
        Map<String, List<Map<String, dynamic>>> snapshot) async {
      final antes =
          jsonEncode({for (final c in Store.colecoes) c: store.listar(c)});
      final arquivos = {
        for (final c in Store.colecoes)
          if (await File(p.join(store.pasta, '$c.json')).exists())
            c: await File(p.join(store.pasta, '$c.json')).readAsString()
      };
      await expectLater(
          restauracao().restaurar(zip(snapshot)), throwsFormatException);
      expect(jsonEncode({for (final c in Store.colecoes) c: store.listar(c)}),
          antes);
      for (final e in arquivos.entries) {
        expect(await File(p.join(store.pasta, '${e.key}.json')).readAsString(),
            e.value);
      }
      expect(await backup.listar(), isEmpty,
          reason: 'Validar antes até do backup de segurança.');
    }

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('patrimonio_restore_');
      falharGravacao = false;
      store =
          Store(p.join(tmp.path, 'data'), gravar: (caminho, conteudo) async {
        if (falharGravacao)
          throw const FileSystemException('Disco indisponível');
        await Store.gravarArquivo(caminho, conteudo);
      });
      await store.carregar();
      await store.salvarVarios('ministerios', [
        {'id': 'louvor', 'nome': 'Louvor'},
        {'id': 'infantil', 'nome': 'Infantil'},
      ]);
      await store.salvar('membros', {'id': 'm1', 'nome': 'Marta'});
      patrimonio = Patrimonio(store, agora: () => DateTime(2026, 11, 29, 10));
      await patrimonio.carregar();
      for (var i = 0; i < 5; i++) {
        await patrimonio.criarBem(conta, {
          'nome': 'Bem $i',
          'categoria': 'Som',
          'ministerioId': 'louvor',
          'origem': 'compra',
          'localHabitual': 'Armário',
          'valorCentavos': 100,
          'dataAquisicao': '2024-02-29',
          if (i == 0) 'codigosAntigos': ['ETQ-ANTIGA-1', '7891234567895'],
        });
      }
      final bens = store.listar('patrimonioBens');
      await patrimonio.definirFoto(conta, bens[0]['id'], foto);
      final e = await patrimonio.emprestar(conta, {
        'bemIds': [bens[1]['id'], bens[2]['id']],
        'destinoTipo': 'ministerio',
        'destinoId': 'infantil',
        'responsavelId': 'm1',
        'previsaoDevolucao': '2026-12-01',
      });
      await patrimonio.devolver(conta, e['id'], {
        'bemIds': [bens[1]['id']],
        'conservacao': 'regular'
      });
      await patrimonio.iniciarManutencao(conta, bens[3]['id'],
          {'descricao': 'Troca de cabo', 'custoCentavos': 500});
      final c =
          await patrimonio.criarConferencia(conta, {'ministerioId': 'louvor'});
      await patrimonio.conferir(
          conta, c['id'], {'bemId': bens[0]['id'], 'resultado': 'avariado'});
      await patrimonio.concluirConferencia(conta, c['id']);
      await patrimonio.baixar(conta, bens[4]['id'], {'motivo': 'Inservível'});
      await patrimonio.criarConferencia(conta, {'ministerioId': 'igreja'});
      await patrimonio.definirAcesso(conta, {
        'usuarioId': 'local',
        'ministerioId': 'louvor',
        'nivel': 'consulta'
      });
      valido = {for (final nome in nomes) nome: store.listar(nome)};
      backup = Backup(pastaDados: store.pasta);
    });
    tearDown(() async {
      await store.fechar();
      await tmp.delete(recursive: true);
    });

    final invalidosBem = <String, dynamic>{
      'id': null,
      'codigo': 'PAT-x',
      'nome': '',
      'categoria': false,
      'serie': 7,
      'origem': 'emprestimo',
      'localHabitual': [],
      'localAtual': false,
      'observacao': 'x' * 2001,
      'responsavelId': 10,
      'ministerioId': 'ausente',
      'conservacao': 'novo',
      'estado': 'qualquer',
      'foto': '../segredo.jpg',
      'valorCentavos': 9007199254740992,
      'dataAquisicao': '2026-02-30',
      'criadoEm': '2026-02-30T10:00:00',
      'atualizadoEm': '2026-11-29T25:00:00',
      'emprestimos': null,
      'historico': null,
      'codigosAntigos': ['PAT-9'],
    };
    for (final e in invalidosBem.entries) {
      test('rejeita campo inválido de bem ${e.key} antes de alterar', () async {
        final s = copiar();
        s['patrimonioBens']![0][e.key] = e.value;
        await rejeitar(s);
      });
    }
    for (final campo in [
      'id',
      'nome',
      'categoria',
      'serie',
      'origem',
      'conservacao',
      'localAtual',
      'localHabitual',
      'observacao',
      'criadoEm',
      'atualizadoEm',
      'emprestimos',
      'historico'
    ]) {
      test('rejeita bem sem $campo', () async {
        final s = copiar();
        s['patrimonioBens']![0].remove(campo);
        await rejeitar(s);
      });
    }
    for (final campo in ['id', 'codigo']) {
      test('rejeita $campo duplicado', () async {
        final s = copiar();
        s['patrimonioBens']![1][campo] = s['patrimonioBens']![0][campo];
        await rejeitar(s);
      });
    }
    test('rejeita etiqueta antiga repetida no mesmo bem', () async {
      final s = copiar();
      s['patrimonioBens']![0]['codigosAntigos'] = ['ABC', 'abc '];
      await rejeitar(s);
    });
    test('rejeita etiqueta antiga repetida entre bens', () async {
      final s = copiar();
      s['patrimonioBens']![1]['codigosAntigos'] = ['7891234567895'];
      await rejeitar(s);
    });
    test('rejeita mais de 10 etiquetas antigas', () async {
      final s = copiar();
      s['patrimonioBens']![0]['codigosAntigos'] = [for (var i = 0; i < 11; i++) 'E$i'];
      await rejeitar(s);
    });
    for (final valor in [-1, 1.5, '100']) {
      test('rejeita dinheiro inválido $valor', () async {
        final s = copiar();
        s['patrimonioBens']![0]['valorCentavos'] = valor;
        await rejeitar(s);
      });
    }
    for (final valor in ['2026-1-01', '0000-01-01', 5]) {
      test('rejeita data inválida $valor', () async {
        final s = copiar();
        s['patrimonioBens']![0]['dataAquisicao'] = valor;
        await rejeitar(s);
      });
    }
    for (final valor in [
      [],
      [5],
      [
        {'data': '2026-11-29'}
      ],
      [
        {
          'data': 5,
          'autorId': 'x',
          'autorNome': 'X',
          'acao': 'criacao',
          'detalhes': {}
        }
      ]
    ]) {
      test('rejeita histórico malformado $valor', () async {
        final s = copiar();
        s['patrimonioBens']![0]['historico'] = valor;
        await rejeitar(s);
      });
    }
    final invalidosEmprestimo = <String, dynamic>{
      'id': null,
      'ministerioId': 'igreja',
      'destinoTipo': 'x',
      'destinoId': 'ausente',
      'responsavelId': false,
      'responsavelNome': 7,
      'previsaoDevolucao': '2026-02-30',
      'autorId': [],
      'autorNome': null,
      'criadoEm': 'ontem',
      'observacao': 5,
      'conservacaoDevolucao': 'bom',
      'responsavelAnteriorId': 7,
    };
    for (final e in invalidosEmprestimo.entries) {
      test('rejeita empréstimo com ${e.key} inválido', () async {
        final s = copiar();
        (s['patrimonioBens']![2]['emprestimos'] as List).first[e.key] = e.value;
        await rejeitar(s);
      });
    }
    test('rejeita entradas não tipadas na lista de empréstimos', () async {
      final s = copiar();
      s['patrimonioBens']![0]['emprestimos'] = [null];
      await rejeitar(s);
    });
    for (final tipo in [
      'sem aberto',
      'dois abertos',
      'aberto disponível',
      'id repetido',
      'cabeçalho divergente',
      'devolução incompleta'
    ]) {
      test('rejeita empréstimo inconsistente: $tipo', () async {
        final s = copiar(), b = s['patrimonioBens']![2];
        final lista = b['emprestimos'] as List;
        switch (tipo) {
          case 'sem aberto':
            lista.clear();
          case 'dois abertos':
            lista.add({...lista.first, 'id': 'outro'});
          case 'aberto disponível':
            b['estado'] = 'disponivel';
          case 'id repetido':
            lista.add(<String, dynamic>{...lista.first});
          case 'cabeçalho divergente':
            lista.first['previsaoDevolucao'] = '2027-01-01';
          case 'devolução incompleta':
            (s['patrimonioBens']![1]['emprestimos'] as List)
                .first
                .remove('devolvidoPorId');
        }
        await rejeitar(s);
      });
    }
    for (final valor in [
      null,
      {},
      {'descricao': 'X', 'custoCentavos': -1},
      {'descricao': 4, 'iniciadaEm': 'ontem', 'autorId': 'x'}
    ]) {
      test('rejeita manutenção malformada $valor', () async {
        final s = copiar();
        s['patrimonioBens']![3]['manutencao'] = valor;
        await rejeitar(s);
      });
    }
    test('rejeita baixa sem justificativa/data', () async {
      final s = copiar();
      s['patrimonioBens']![4].remove('motivoBaixa');
      await rejeitar(s);
    });
    final invalidosConferencia = <String, dynamic>{
      'id': null,
      'ministerioId': 'ausente',
      'local': 3,
      'estado': 'x',
      'itens': null,
      'historico': [],
      'autorId': null,
      'autorNome': 5,
      'criadoEm': 'ontem',
      'concluidaEm': null,
      'concluidaPorId': null,
    };
    for (final e in invalidosConferencia.entries) {
      test('rejeita conferência com ${e.key} inválido', () async {
        final s = copiar();
        s['patrimonioConferencias']![0][e.key] = e.value;
        await rejeitar(s);
      });
    }
    final invalidosSnapshot = <String, dynamic>{
      'bemId': 'ausente',
      'codigo': 'PAT-9999',
      'nome': false,
      'localAtual': [],
      'conservacao': 'novo',
      'estado': 'x',
      'resultado': null,
      'conferidoEm': '2026-02-30T10:00:00',
      'autorId': [],
      'autorNome': 7,
      'observacao': 7,
    };
    for (final e in invalidosSnapshot.entries) {
      test('rejeita snapshot com ${e.key} inválido', () async {
        final s = copiar();
        (s['patrimonioConferencias']![0]['itens'] as List).first[e.key] =
            e.value;
        await rejeitar(s);
      });
    }
    test('rejeita IDs repetidos de conferência e itens', () async {
      var s = copiar();
      s['patrimonioConferencias']!.add({...s['patrimonioConferencias']!.first});
      await rejeitar(s);
      s = copiar();
      final itens = s['patrimonioConferencias']![0]['itens'] as List;
      itens.add(<String, dynamic>{...itens.first});
      await rejeitar(s);
    });
    test('rejeita conferência de outro dono e fechamento em aberta', () async {
      var s = copiar();
      s['patrimonioConferencias']![0]['ministerioId'] = 'igreja';
      await rejeitar(s);
      s = copiar();
      s['patrimonioConferencias']![0]['estado'] = 'aberta';
      await rejeitar(s);
    });
    test('valida snapshot final também quando uma coleção fica fora do ZIP',
        () async {
      var s = copiar();
      s.remove('patrimonioBens');
      s['ministerios'] = [];
      await rejeitar(s);
      s = copiar();
      s.remove('patrimonioConferencias');
      s['patrimonioBens'] = [];
      await rejeitar(s);
    });
    test('restaura fotos em roundtrip sem restaurar acessos injetados',
        () async {
      final pasta = Directory(p.join(store.pasta, 'patrimonio-fotos'));
      await pasta.create();
      final arquivoFoto = File(p.join(pasta.path, foto));
      await arquivoFoto.writeAsBytes([1, 2, 3]);
      final exportado = await backup.gerarZip();
      final arquivo = ZipDecoder().decodeBytes(exportado);
      arquivo.add(ArchiveFile.string('data/patrimonio-acessos.json', '[]'));
      arquivo.add(ArchiveFile.string('data/patrimonioAcessos.json', '[]'));
      final acessos = File(p.join(store.pasta, 'patrimonio-acessos.json'));
      final antes = await acessos.readAsString();
      await arquivoFoto.writeAsBytes([9]);
      await patrimonio.editarBem(
          conta, valido['patrimonioBens']![0]['id'], {'nome': 'Alterado'});
      await restauracao().restaurar(ZipEncoder().encodeBytes(arquivo));
      expect(await arquivoFoto.readAsBytes(), [1, 2, 3]);
      expect(await acessos.readAsString(), antes);
      expect(
          patrimonio.obter(conta, valido['patrimonioBens']![0]['id'])['nome'],
          'Bem 0');
      expect(
          patrimonio.obter(conta, valido['patrimonioBens']![0]['id'])['codigosAntigos'],
          ['ETQ-ANTIGA-1', '7891234567895']);
      expect(patrimonio.listar(conta)['emprestimos'], hasLength(1));
    });
    test('aceita histórico de membro excluído e snapshot anterior à baixa',
        () async {
      final s = copiar();
      final encerrado = (s['patrimonioBens']![1]['emprestimos'] as List).first;
      // Empréstimo já devolvido a membro cujo cadastro não integra o snapshot.
      encerrado['id'] = 'emprestimo-antigo';
      encerrado['destinoTipo'] = 'membro';
      encerrado['destinoId'] = 'membro-excluido';
      encerrado['responsavelId'] = 'membro-excluido';
      encerrado['responsavelAnteriorId'] = 'membro-excluido';
      for (final b in s['patrimonioBens']!) {
        for (final h in b['historico'] as List) {
          h['autorId'] = 'usuario-excluido';
        }
      }
      await restauracao().restaurar(zip(s));
      expect(patrimonio.listar(conta)['bens'], hasLength(5));
      expect((patrimonio.listar(conta)['conferencias'] as List).first['itens'],
          hasLength(5));
    });
    test(
        'restauração aguarda fila antes até de ler o ZIP e recupera erro anterior',
        () async {
      final entrou = Completer<void>(), liberar = Completer<void>();
      final bloqueada = store.serializarPatrimonio(() async {
        entrou.complete();
        await liberar.future;
        throw StateError('falha anterior');
      });
      final erro = expectLater(bloqueada, throwsStateError);
      await entrou.future;
      final observado = _ZipObservado(zip(copiar()));
      final restaurando = restauracao().restaurar(observado);
      await Future<void>(() {});
      try {
        expect(observado.lido, isFalse);
      } finally {
        liberar.complete();
        await erro;
        await restaurando;
      }
      expect(observado.lido, isTrue);
    });
    test('restauração mantém fila até terminar gravações e libera após falha',
        () async {
      final bloqueado = _BackupBloqueado(store.pasta);
      final restaurando = restauracao(bloqueado).restaurar(zip(copiar()));
      await bloqueado.entrou.future;
      final id = valido['patrimonioBens']![0]['id'];
      final editando = patrimonio.editarBem(conta, id, {'nome': 'Depois'});
      await Future<void>(() {});
      try {
        expect(patrimonio.obter(conta, id)['nome'], 'Bem 0');
      } finally {
        bloqueado.liberar.complete();
      }
      await restaurando;
      await editando;
      expect(patrimonio.obter(conta, id)['nome'], 'Depois');
      final s = copiar();
      s['patrimonioBens']![0]['emprestimos'] = null;
      await expectLater(restauracao().restaurar(zip(s)), throwsFormatException);
      await patrimonio.editarBem(conta, id, {'nome': 'Fila recuperada'});
      expect(patrimonio.obter(conta, id)['nome'], 'Fila recuperada');
    });
    test('erro de disco na restauração libera fila para a próxima gestão',
        () async {
      falharGravacao = true;
      final restaura = restauracao().restaurar(zip(copiar()));
      await expectLater(restaura, throwsA(isA<FileSystemException>()));
      falharGravacao = false;
      final id = valido['patrimonioBens']![0]['id'];
      await patrimonio.editarBem(conta, id, {'nome': 'Recuperado após disco'});
      expect(patrimonio.obter(conta, id)['nome'], 'Recuperado após disco');
    });
  });
  group('trava do snapshot e das fotos', () {
    late Directory tmp;
    late Store store;
    late Patrimonio patrimonio;
    late String bemId;
    const fotoA = '0123456789abcdef0123.jpg';
    const fotoB = '0123456789abcdef0124.jpg';
    File foto(String nome) =>
        File(p.join(store.pasta, 'patrimonio-fotos', nome));

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('patrimonio_snapshot_');
      store = Store(p.join(tmp.path, 'data'));
      await store.carregar();
      patrimonio = Patrimonio(store);
      await patrimonio.carregar();
      bemId = (await patrimonio.criarBem(Conta.principal, {
        'ministerioId': 'igreja',
        'nome': 'Mesa',
        'categoria': 'Móveis',
        'origem': 'doacao',
        'localHabitual': 'Salão',
      }))['id'] as String;
      await foto(fotoA).parent.create();
      await foto(fotoA).writeAsBytes([1, 2, 3]);
      await patrimonio.definirFoto(Conta.principal, bemId, fotoA);
    });
    tearDown(() async {
      await store.fechar();
      await tmp.delete(recursive: true);
    });

    test(
        'geração espera troca de referência e foto, sem ler JSON antes da trava',
        () async {
      final entrou = Completer<void>(), liberar = Completer<void>();
      final troca = store.serializarPatrimonio(() async {
        entrou.complete();
        await liberar.future;
        await foto(fotoB).writeAsBytes([4, 5, 6]);
        // Simula a parte persistida da troca sem depender ainda de reentrância.
        await store.salvar('patrimonioBens',
            {...store.buscar('patrimonioBens', bemId)!, 'foto': fotoB});
        await foto(fotoA).delete();
      });
      await entrou.future;
      var leituras = 0;
      final backup = Backup(
          pastaDados: store.pasta,
          relogio: () {
            leituras++;
            return DateTime(2026, 11, 29);
          });
      final gerando = backup.gerarZip();
      try {
        expect(leituras, 0,
            reason: 'O relógio inicia o corpo que lê os JSONs.');
      } finally {
        liberar.complete();
        await troca;
        await gerando;
      }
      final arquivo = ZipDecoder().decodeBytes(await gerando);
      final bens = jsonDecode(utf8.decode(
          arquivo.findFile('data/patrimonioBens.json')!.content)) as List;
      expect(bens.single['foto'], fotoB);
      expect(arquivo.findFile('patrimonio-fotos/$fotoB')!.content, [4, 5, 6]);
      expect(arquivo.findFile('patrimonio-fotos/$fotoA'), isNull);
    });

    test('fila é compartilhada por instâncias e pastas equivalentes, em FIFO',
        () async {
      final alias = p.join(store.pasta, 'subpasta', '..');
      final outro = Store(Platform.isWindows ? alias.toUpperCase() : alias);
      final entrou = Completer<void>(), liberar = Completer<void>();
      final ordem = <String>[];
      final primeira = store.serializarPatrimonio(() async {
        ordem.add('primeira');
        entrou.complete();
        await liberar.future;
      });
      await entrou.future;
      final segunda = outro.serializarPatrimonio(() async {
        ordem.add('segunda');
      });
      final gerando = Backup(
          pastaDados: alias,
          relogio: () {
            ordem.add('backup');
            return DateTime(2026, 11, 29);
          }).gerarZip();
      final ultima = store.serializarPatrimonio(() async {
        ordem.add('ultima');
      });
      await Future<void>(() {});
      try {
        expect(ordem, ['primeira']);
      } finally {
        liberar.complete();
        await primeira;
        await segunda;
        await gerando;
        await ultima;
        await outro.fechar();
      }
      expect(ordem, ['primeira', 'segunda', 'backup', 'ultima']);
    });

    test('reentrância permite domínio e backup dentro da operação sem deadlock',
        () async {
      await store.serializarPatrimonio(() async {
        await store.serializarPatrimonio(
            () => patrimonio.definirFoto(Conta.principal, bemId, fotoA));
        final arquivo = ZipDecoder()
            .decodeBytes(await Backup(pastaDados: store.pasta).gerarZip());
        expect(arquivo.findFile('patrimonio-fotos/$fotoA'), isNotNull);
      }).timeout(const Duration(seconds: 2));
    });

    test('callback tardio não herda bypass do proprietário que já terminou',
        () async {
      final disparar = Completer<void>();
      late Future<void> tardio;
      var executou = false;
      await store.serializarPatrimonio(() async {
        tardio =
            disparar.future.then((_) => store.serializarPatrimonio(() async {
                  executou = true;
                }));
      });
      final entrou = Completer<void>(), liberar = Completer<void>();
      final donoAtual = store.serializarPatrimonio(() async {
        entrou.complete();
        await liberar.future;
      });
      await entrou.future;
      disparar.complete();
      await Future<void>(() {});
      try {
        expect(executou, isFalse);
      } finally {
        liberar.complete();
        await donoAtual;
        await tardio;
      }
      expect(executou, isTrue);
    });

    test('falha em operação e em geração não trava fila compartilhada',
        () async {
      final outro = Store(store.pasta);
      await expectLater(store.serializarPatrimonio(() async {
        throw StateError('falha');
      }), throwsStateError);
      await expectLater(
          Backup(
              pastaDados: store.pasta,
              relogio: () => throw StateError('falha no backup')).gerarZip(),
          throwsStateError);
      final resultado = await outro
          .serializarPatrimonio(() async => 42)
          .timeout(const Duration(seconds: 2));
      expect(resultado, 42);
      expect(
          ZipDecoder()
              .decodeBytes(await Backup(pastaDados: store.pasta).gerarZip())
              .findFile('data/patrimonioBens.json'),
          isNotNull);
      await outro.fechar();
    });

    test('pastas diferentes não são bloqueadas pela fila de outra instalação',
        () async {
      final liberar = Completer<void>(), entrou = Completer<void>();
      final primeira = store.serializarPatrimonio(() async {
        entrou.complete();
        await liberar.future;
      });
      await entrou.future;
      final outro = Store(p.join(tmp.path, 'outra'));
      try {
        expect(
            await outro
                .serializarPatrimonio(() async => 7)
                .timeout(const Duration(seconds: 2)),
            7);
      } finally {
        liberar.complete();
        await primeira;
        await outro.fechar();
      }
    });

    test(
        'uploads concorrentes reobtêm referência na trava e removem fotos substituídas',
        () async {
      final auth = Auth(senha: 'teste', pastaDados: store.pasta);
      final token = await auth.login('teste', 'local');
      final api = PatrimonioApi(
          patrimonio: patrimonio,
          pronto: Future.value(),
          store: store,
          auth: auth,
          urlBase: () => 'http://x',
          igreja: () => 'Igreja');
      final handler = auth.middleware((_) => false)(api.handler);
      final corpo1 = StreamController<List<int>>(),
          corpo2 = StreamController<List<int>>();
      Future<Response> enviar(Stream<List<int>> corpo) async =>
          handler(Request('POST', Uri.parse('http://x/bens/$bemId/foto'),
              headers: {'authorization': 'Bearer $token'}, body: corpo));
      final primeira = enviar(corpo1.stream), segunda = enviar(corpo2.stream);
      // As duas requisições ficam aguardando a rede antes de qualquer gravação.
      await Future<void>(() {});
      final duranteRede = await Backup(pastaDados: store.pasta)
          .gerarZip()
          .timeout(const Duration(seconds: 2));
      expect(
          ZipDecoder()
              .decodeBytes(duranteRede)
              .findFile('patrimonio-fotos/$fotoA'),
          isNotNull);
      final bytes = img.encodePng(img.Image(width: 2, height: 2));
      corpo1.add(bytes);
      corpo2.add(bytes);
      await corpo1.close();
      await corpo2.close();
      expect((await primeira).statusCode, 200);
      expect((await segunda).statusCode, 200);
      final referencia =
          patrimonio.obter(Conta.principal, bemId)['foto'] as String;
      final arquivos = await foto(fotoA)
          .parent
          .list()
          .where((e) => e is File)
          .map((e) => p.basename(e.path))
          .toList();
      expect(arquivos, [referencia],
          reason:
              'Não conservar arquivos substituídos por capturar a referência antes da fila.');
      final arquivo = ZipDecoder()
          .decodeBytes(await Backup(pastaDados: store.pasta).gerarZip());
      expect(arquivo.findFile('patrimonio-fotos/$referencia'), isNotNull);
      final removida = await handler(Request(
          'DELETE', Uri.parse('http://x/bens/$bemId/foto'),
          headers: {'authorization': 'Bearer $token'}));
      expect(removida.statusCode, 200);
      expect(await foto(referencia).exists(), isFalse);
      expect(patrimonio.obter(Conta.principal, bemId)['foto'], isNull);
    });
  });
}

class _ZipObservado extends ListBase<int> {
  _ZipObservado(this.bytes);
  final List<int> bytes;
  bool lido = false;
  @override
  int get length {
    lido = true;
    return bytes.length;
  }

  @override
  set length(int valor) => throw UnsupportedError('Somente leitura');
  @override
  int operator [](int indice) {
    lido = true;
    return bytes[indice];
  }

  @override
  void operator []=(int indice, int valor) =>
      throw UnsupportedError('Somente leitura');
}

class _BackupBloqueado extends Backup {
  _BackupBloqueado(String dados) : super(pastaDados: dados);
  final entrou = Completer<void>(), liberar = Completer<void>();
  @override
  Future<File> executar({DateTime? agora, String? sufixo}) async {
    entrou.complete();
    await liberar.future;
    return super.executar(agora: agora, sufixo: sufixo);
  }
}
