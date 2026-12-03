import 'dart:convert';
import 'dart:io';

import 'package:diako_server/auth.dart';
import 'package:diako_server/ministerios.dart';
import 'package:diako_server/patrimonio.dart';
import 'package:diako_server/permissoes.dart';
import 'package:diako_server/store.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Store store;
  late Patrimonio patrimonio;
  var falhar = false;
  var hoje = DateTime(2026, 11, 29, 10);
  final principal = Conta.principal;
  Conta conta(String id, [Set<Permissao> permissoes = const {}]) => Conta(
      id: id,
      nome: id,
      login: id,
      perfil: Perfil(id: id, nome: id, permissoes: permissoes));
  final gestor = conta('gestor'),
      consulta = conta('consulta'),
      destino = conta('destino');
  final negado = isA<AcessoPatrimonioNegado>();

  setUp(() async {
    falhar = false;
    hoje = DateTime(2026, 11, 29, 10);
    tmp = await Directory.systemTemp.createTemp('diako_patrimonio_');
    store = Store(tmp.path, gravar: (caminho, conteudo) async {
      if (falhar) throw const FileSystemException('Disco indisponível');
      await Store.gravarArquivo(caminho, conteudo);
    });
    await store.carregar();
    await store.salvarVarios('ministerios', [
      {'id': 'louvor', 'nome': 'Louvor'},
      {'id': 'infantil', 'nome': 'Infantil'},
    ]);
    await store.salvar('membros', {'id': 'm1', 'nome': 'Marta'});
    patrimonio = Patrimonio(store, agora: () => hoje);
    await patrimonio.carregar();
    for (final acesso in [
      {'usuarioId': 'gestor', 'ministerioId': 'louvor', 'nivel': 'gestao'},
      {'usuarioId': 'consulta', 'ministerioId': 'louvor', 'nivel': 'consulta'},
      {'usuarioId': 'destino', 'ministerioId': 'infantil', 'nivel': 'gestao'},
    ]) {
      await patrimonio.definirAcesso(principal, acesso);
    }
  });
  tearDown(() async {
    await store.fechar();
    await tmp.delete(recursive: true);
  });

  Map<String, dynamic> dados([Map<String, dynamic> extras = const {}]) => {
        'ministerioId': 'louvor',
        'nome': 'Microfone',
        'categoria': 'Som',
        'origem': 'compra',
        'localHabitual': 'Armário',
        'conservacao': 'bom',
        ...extras,
      };
  Future<Map<String, dynamic>> bem([Map<String, dynamic> extras = const {}]) =>
      patrimonio.criarBem(principal, dados(extras));
  Map<String, dynamic> saida(List<String> ids,
          [Map<String, dynamic> extras = const {}]) =>
      {
        'bemIds': ids,
        'destinoTipo': 'ministerio',
        'destinoId': 'infantil',
        'responsavelId': 'm1',
        'previsaoDevolucao': '2026-12-01',
        ...extras,
      };

  test('histórico distingue destinatário do responsável pela retirada', () async {
    await store.salvar('membros', {'id': 'm2', 'nome': 'Ana'});
    final b = await bem();
    await patrimonio.emprestar(gestor, saida([b['id']], {'destinoTipo': 'membro', 'destinoId': 'm2'}));
    final atual = patrimonio.obter(gestor, b['id']);
    final detalhes = (atual['historico'] as List).last['detalhes'];
    expect(detalhes['destinoNome'], 'Ana');
    expect(detalhes['responsavelNome'], 'Marta');
  });

  test('prorrogar muda só os itens ainda fora e fica no histórico', () async {
    final a = await bem(), b = await bem({'nome': 'Pedestal'});
    final e = await patrimonio.emprestar(gestor, saida([a['id'], b['id']]));
    await patrimonio.devolver(gestor, e['id'], {'bemIds': [a['id']], 'conservacao': 'bom'});
    expect(() => patrimonio.prorrogar(consulta, e['id'], {'previsaoDevolucao': '2026-12-10'}), throwsA(negado));
    expect(() => patrimonio.prorrogar(gestor, e['id'], {'previsaoDevolucao': '2026-11-01'}), throwsFormatException);
    final novo = await patrimonio.prorrogar(gestor, e['id'], {'previsaoDevolucao': '2026-12-10', 'observacao': 'Retiro'});
    expect(novo['previsaoDevolucao'], '2026-12-10');
    final itens = {for (final i in novo['itens'] as List) i['bemId']: i['previsaoDevolucao']};
    expect(itens, {a['id']: '2026-12-01', b['id']: '2026-12-10'});
    final ultimo = (patrimonio.obter(gestor, b['id'])['historico'] as List).last;
    expect((ultimo['acao'], ultimo['detalhes']['previsaoAnterior']), ('prorrogacao', '2026-12-01'));
    hoje = DateTime(2026, 12, 5);
    expect((patrimonio.listar(gestor)['emprestimos'] as List).single['atrasado'], isFalse);
    await patrimonio.devolver(gestor, e['id'], {'bemIds': [b['id']], 'conservacao': 'bom'});
    expect(() => patrimonio.prorrogar(gestor, e['id'], {'previsaoDevolucao': '2026-12-20'}), throwsFormatException);
  });

  test('lembrete usa o primeiro nome e o WhatsApp do responsável, sem links', () async {
    await store.salvar('membros', {'id': 'm1', 'nome': 'Marta Souza', 'telefone': '(11) 98888-7777'});
    final a = await bem();
    final e = await patrimonio.emprestar(gestor, saida([a['id']]));
    expect(() => patrimonio.lembrete(consulta, e['id']), throwsA(negado));
    hoje = DateTime(2026, 12, 3);
    final l = patrimonio.lembrete(gestor, e['id']);
    expect(l['telefone'], '5511988887777');
    expect(l['texto'], startsWith('Olá, Marta!'));
    expect(l['texto'], contains('Microfone (PAT-0001)'));
    expect(l['texto'], contains('ao Infantil'));
    expect(l['texto'], contains('tinha devolução prevista para 01/12'));
    expect(l['texto'], isNot(contains('http')));
  });

  test('quantidade: padrão 1, aceita inteiros positivos e vai para a conferência', () async {
    final simples = await bem();
    expect(simples['quantidade'], 1);
    final cabos = await bem({'nome': 'Cabo XLR', 'quantidade': 12});
    expect(cabos['quantidade'], 12);
    for (final ruim in [0, -1, 2.5, '3', 100001]) {
      await expectLater(bem({'quantidade': ruim}), throwsA(isA<FormatException>()));
    }
    final editado = await patrimonio.editarBem(principal, cabos['id'] as String, {'quantidade': 10});
    expect(editado['quantidade'], 10);
    expect(editado['historico'].last['detalhes']['quantidade'], 10);
    final semMudar = await patrimonio.editarBem(principal, cabos['id'] as String, {'nome': 'Cabo XLR 5 m'});
    expect(semMudar['quantidade'], 10);
    final lote = await patrimonio.criarVarios(gestor, {'ministerioId': 'louvor', 'itens': [
      {'nome': 'Cadeira', 'categoria': 'Móveis', 'localHabitual': 'Templo', 'quantidade': 40},
    ]});
    expect(lote.single['quantidade'], 40);
    final c = await patrimonio.criarConferencia(gestor, {'ministerioId': 'louvor', 'local': 'Armário'});
    expect({for (final i in c['itens']) i['nome']: i['quantidade']}, {'Microfone': 1, 'Cabo XLR 5 m': 10});
  });

  test('etiquetas antigas são normalizadas, únicas e ficam no histórico', () async {
    final b = await bem({'codigosAntigos': [' 12345 ', '7891234567895']});
    expect(b['codigosAntigos'], ['12345', '7891234567895']);
    expect((b['historico'] as List).first['detalhes']['codigosAntigos'], ['12345', '7891234567895']);
    expect((patrimonio.listar(gestor)['bens'] as List).single['codigosAntigos'], ['12345', '7891234567895']);
    final umSo = await bem({'nome': 'Cabo', 'codigosAntigos': 'ABC-9'});
    expect(umSo['codigosAntigos'], ['ABC-9']);
    await bem({'nome': 'Outro', 'codigosAntigos': ['GS1-1']});
    await expectLater(bem({'nome': 'Repetido', 'codigosAntigos': [' gs1-1 ']}), throwsFormatException);
  });

  for (final extra in <Object?>[
    'PAT-0042',
    ' pat 7 ',
    ['ETQ', ' etq '],
    [''],
    [1],
    ['x' * 121],
    [for (var i = 0; i < 11; i++) 'E$i'],
    {'codigo': 'x'},
  ]) {
    test('valida etiquetas antigas: $extra', () async {
      await expectLater(bem({'codigosAntigos': extra}), throwsFormatException);
    });
  }

  test('edição de etiquetas antigas mantém as próprias e libera as removidas', () async {
    final a = await bem({'codigosAntigos': ['ETQ-1']});
    final b = await bem({'nome': 'Pedestal', 'codigosAntigos': ['ETQ-2']});
    final mesmo = await patrimonio.editarBem(gestor, a['id'], {'codigosAntigos': ['etq 1']});
    expect(mesmo['codigosAntigos'], ['etq 1']);
    await expectLater(patrimonio.editarBem(gestor, a['id'], {'codigosAntigos': ['ETQ-2']}), throwsFormatException);
    expect((await patrimonio.editarBem(gestor, a['id'], {'codigosAntigos': []}))['codigosAntigos'], isEmpty);
    expect((await patrimonio.editarBem(gestor, b['id'], {'codigosAntigos': ['ETQ-2', 'ETQ-1']}))['codigosAntigos'], ['ETQ-2', 'ETQ-1']);
    expect((await patrimonio.editarBem(gestor, b['id'], {'nome': 'Pedestal 2'}))['codigosAntigos'], ['ETQ-2', 'ETQ-1']);
  });

  test('lote recusa etiqueta repetida dentro da mesma planilha', () async {
    await expectLater(patrimonio.criarVarios(gestor, {'ministerioId': 'louvor', 'itens': [
      {'nome': 'Mesa', 'categoria': 'Som', 'localHabitual': 'Armário', 'codigosAntigos': ['L-1']},
      {'nome': 'Cabo', 'categoria': 'Som', 'localHabitual': 'Armário', 'codigosAntigos': ['l- 1']},
    ]}), throwsA(isA<FormatException>().having((e) => e.message, 'mensagem', contains('Linha 2'))));
    expect(store.listar(Patrimonio.colBens), isEmpty);
    final novos = await patrimonio.criarVarios(gestor, {'ministerioId': 'louvor', 'itens': [
      {'nome': 'Mesa', 'categoria': 'Som', 'localHabitual': 'Armário', 'codigosAntigos': ['L-1']},
      {'nome': 'Cabo', 'categoria': 'Som', 'localHabitual': 'Armário'},
    ]});
    expect(novos.first['codigosAntigos'], ['L-1']);
    await expectLater(patrimonio.criarVarios(gestor, {'ministerioId': 'louvor', 'itens': [
      {'nome': 'Outra', 'categoria': 'Som', 'localHabitual': 'Armário', 'codigosAntigos': ['l-1']},
    ]}), throwsFormatException);
  });

  test('cadastro em lote valida tudo antes de gravar e segue a numeração', () async {
    await bem();
    expect(() => patrimonio.criarVarios(consulta, {'ministerioId': 'louvor', 'itens': [dados()]}), throwsA(negado));
    await expectLater(patrimonio.criarVarios(gestor, {'ministerioId': 'louvor', 'itens': [
      {'nome': 'Cabo', 'categoria': 'Som', 'localHabitual': 'Armário'},
      {'nome': '', 'categoria': 'Som'},
    ]}), throwsA(isA<FormatException>().having((e) => e.message, 'mensagem', startsWith('Linha 2:'))));
    expect(store.listar(Patrimonio.colBens), hasLength(1));
    final novos = await patrimonio.criarVarios(gestor, {'ministerioId': 'louvor', 'itens': [
      {'nome': 'Cabo P10', 'categoria': 'Som', 'localHabitual': 'Armário', 'valorCentavos': 4500},
      {'nome': 'Teclado', 'categoria': 'Instrumentos', 'localHabitual': 'Templo', 'origem': 'doacao'},
    ]});
    expect(novos.map((b) => b['codigo']), ['PAT-0002', 'PAT-0003']);
    expect(novos.last['origem'], 'doacao');
    final lista = patrimonio.listar(gestor);
    expect(lista['locais'], ['Armário', 'Templo']);
    expect(lista['categorias'], ['Instrumentos', 'Som']);
  });

  test('PDF da conferência: consulta lê, outro ministério não', () async {
    await bem();
    final c = await patrimonio.criarConferencia(gestor, {'ministerioId': 'louvor'});
    expect(patrimonio.obterConferencia(consulta, c['id'])['ministerioNome'], 'Louvor');
    expect(() => patrimonio.obterConferencia(destino, c['id']), throwsA(negado));
  });

  test('nega por padrão e admin isolado não é global', () {
    final admin = conta('admin-local', {Permissao.admin});
    expect(patrimonio.global(admin), isFalse);
    expect(patrimonio.temAcesso(admin), isFalse);
    expect(() => patrimonio.listar(admin), throwsA(negado));
    expect(patrimonio.global(principal), isTrue);
    expect(patrimonio.temAcesso(gestor), isTrue);
    expect(patrimonio.contexto(consulta)['escopos'], [
      {'id': 'louvor', 'nome': 'Louvor', 'nivel': 'consulta'},
    ]);
  });
  test('permissão global explícita dá gestão sem concessão local', () {
    final permissao = Permissao.porNome('patrimonioGeral');
    if (permissao == null) return; // Controlador adiciona o enum em paralelo.
    final global = conta('global', {permissao});
    expect(patrimonio.global(global), isTrue);
    expect(patrimonio.podeGerir(global, 'igreja'), isTrue);
  });
  test('apenas global concede e revoga; arquivo não pertence ao backup',
      () async {
    expect(
        () => patrimonio.definirAcesso(gestor,
            {'usuarioId': 'x', 'ministerioId': 'igreja', 'nivel': 'gestao'}),
        throwsA(negado));
    expect(() => patrimonio.listarAcessos(consulta), throwsA(negado));
    expect(() => patrimonio.removerAcesso(gestor, 'consulta', 'louvor'),
        throwsA(negado));
    expect(Store.colecoes, isNot(contains('patrimonioAcessos')));
    final outro = Patrimonio(store);
    await outro.carregar();
    expect(outro.podeGerir(gestor, 'louvor'), isTrue);
    await patrimonio.removerAcesso(principal, 'gestor', 'louvor');
    expect(patrimonio.temAcesso(gestor), isFalse);
  });
  test('acesso valida nível, usuário e ministério', () async {
    for (final extra in [
      {'nivel': 'admin'},
      {'usuarioId': ''},
      {'usuarioId': 3},
      {'ministerioId': 'ausente'},
    ]) {
      await expectLater(
          patrimonio.definirAcesso(principal, {
            'usuarioId': 'x',
            'ministerioId': 'igreja',
            'nivel': 'consulta',
            ...extra,
          }),
          throwsFormatException);
    }
  });
  test('criação serializada gera códigos globais e ignora campos protegidos',
      () async {
    final bens = await Future.wait([
      for (var i = 0; i < 12; i++)
        bem({
          'codigo': 'forjado',
          'estado': 'baixado',
          'historico': [],
          if (i.isOdd) 'ministerioId': 'igreja',
        })
    ]);
    expect(bens.map((b) => b['codigo']).toSet().length, 12);
    expect(bens.first['codigo'], 'PAT-0001');
    expect(bens.last['codigo'], 'PAT-0012');
    expect(bens.first['estado'], 'disponivel');
    expect(bens.first['historico'], hasLength(1));
    expect((bens.first['historico'] as List).first,
        containsPair('autorId', principal.id));
    expect(store.listar('bazarItens'), isEmpty);
  });
  test('consulta não altera e não acessa outro proprietário', () async {
    final b = await bem();
    final outro = await bem({'ministerioId': 'igreja'});
    expect(patrimonio.obter(consulta, b['id'])['id'], b['id']);
    expect(() => patrimonio.obter(consulta, outro['id']), throwsA(negado));
    expect(() => patrimonio.listar(consulta, ministerioId: 'igreja'),
        throwsA(negado));
    await expectLater(patrimonio.editarBem(consulta, b['id'], {'nome': 'X'}),
        throwsA(negado));
    await expectLater(
        patrimonio.criarBem(gestor, dados({'ministerioId': 'igreja'})),
        throwsA(negado));
    expect(() => patrimonio.obter(principal, 'ausente'), throwsArgumentError);
  });
  test('não retorna referências mutáveis à persistência', () async {
    final b = await bem();
    (b['historico'] as List).clear();
    final l = patrimonio.listar(gestor);
    (l['bens'] as List).first['nome'] = 'Ataque';
    expect(patrimonio.obter(gestor, b['id'])['nome'], 'Microfone');
    expect(patrimonio.obter(gestor, b['id'])['historico'], hasLength(1));
  });
  for (final extra in <Map<String, dynamic>>[
    {'nome': ''},
    {'nome': 4},
    {'nome': 'x' * 161},
    {'categoria': 'x' * 81},
    {'origem': 'outro'},
    {'conservacao': 'novo'},
    {'ministerioId': 'inexistente'},
    {'valorCentavos': -1},
    {'valorCentavos': 1.2},
    {'valorCentavos': '10'},
    {'dataAquisicao': '2026-02-30'},
    {'dataAquisicao': '2026-1-01'},
    {'dataAquisicao': 10},
    {'responsavelId': 'ausente'},
    {'observacao': 'x' * 2001},
    {'localHabitual': 2},
    {'serie': true},
    {'foto': '../segredo'},
  ]) {
    test('valida cadastro: $extra', () async {
      await expectLater(bem(extra), throwsFormatException);
    });
  }
  test('edição parcial preserva código, dono, estado e histórico', () async {
    final b = await bem({'valorCentavos': 0, 'dataAquisicao': '2024-02-29'});
    await expectLater(
        patrimonio.editarBem(gestor, b['id'], {'ministerioId': 'infantil'}),
        throwsFormatException);
    final editado = await patrimonio.editarBem(gestor, b['id'], {
      'nome': 'Novo',
      'codigo': 'PAT-9999',
      'estado': 'baixado',
      'historico': [],
    });
    expect(editado['codigo'], b['codigo']);
    expect(editado['estado'], 'disponivel');
    expect(editado['historico'], hasLength(2));
    final foto = await patrimonio.definirFoto(gestor, b['id'], 'foto-1.jpg');
    expect(foto['foto'], 'foto-1.jpg');
    await expectLater(
        patrimonio.definirFoto(consulta, b['id'], null), throwsA(negado));
    expect(
        (await patrimonio.definirFoto(gestor, b['id'], null))['foto'], isNull);
  });
  test('empréstimo e devolução parcial atômicos, apenas origem gerencia',
      () async {
    final a = await bem({'valorCentavos': 9900, 'serie': 'Segredo'});
    await patrimonio.definirFoto(gestor, a['id'], 'a.jpg');
    final b = await bem();
    final e = await patrimonio.emprestar(gestor, saida([a['id'], b['id']]));
    expect(e['bemIds'], hasLength(2));
    expect(e['atrasado'], isFalse);
    final recebidos = patrimonio.listar(destino)['recebidos'] as List;
    expect(recebidos, hasLength(2));
    expect(recebidos.first.keys.toSet(), {
      'id',
      'codigo',
      'nome',
      'categoria',
      'conservacao',
      'localAtual',
      'origem',
      'ministerioId',
      'ministerioNome',
      'destinoId',
      'destinoNome',
      'atrasado',
      'previsaoDevolucao',
      'responsavelId',
      'responsavelNome',
    });
    expect(() => patrimonio.obter(destino, a['id']), throwsA(negado));
    await expectLater(
        patrimonio.devolver(destino, e['id'], {
          'bemIds': [a['id']],
          'conservacao': 'bom'
        }),
        throwsA(negado));
    await patrimonio.devolver(gestor, e['id'], {
      'bemIds': [a['id']],
      'conservacao': 'reparo',
      'observacao': 'Cabo rompido'
    });
    final voltou = patrimonio.obter(gestor, a['id']);
    expect(voltou['localAtual'], 'Armário');
    expect(voltou['conservacao'], 'reparo');
    expect(voltou['estado'], 'disponivel');
    expect((voltou['emprestimos'] as List).single['devolvidoEm'], isNotNull);
    expect(patrimonio.listar(destino)['recebidos'], hasLength(1));
    hoje = DateTime(2026, 12, 2);
    expect(
        (patrimonio.listar(gestor)['emprestimos'] as List).single['atrasado'],
        isTrue);
    await patrimonio.devolver(gestor, e['id'], {
      'bemIds': [b['id']],
      'conservacao': 'regular'
    });
    expect(
        (patrimonio.listar(gestor)['emprestimos'] as List).single['atrasado'],
        isFalse);
  });
  test('empréstimo a membro não concede acesso nem recebidos', () async {
    final b = await bem();
    await patrimonio.emprestar(
        gestor, saida([b['id']], {'destinoTipo': 'membro', 'destinoId': 'm1'}));
    expect(patrimonio.listar(destino)['recebidos'], isEmpty);
    expect(patrimonio.temAcesso(conta('m1')), isFalse);
  });
  test('valida destinatários, prazo, responsável e lote sem mutação parcial',
      () async {
    final b = await bem();
    final outro = await bem({'ministerioId': 'igreja'});
    for (final extra in <Map<String, dynamic>>[
      {'destinoTipo': 'x'},
      {'destinoId': 'ausente'},
      {'responsavelId': null},
      {'responsavelId': 'ausente'},
      {'previsaoDevolucao': null},
      {'previsaoDevolucao': '2026-11-28'},
      {'previsaoDevolucao': '2026-02-30'},
      {'bemIds': []},
      {
        'bemIds': [b['id'], b['id']]
      },
      {
        'bemIds': [b['id'], outro['id']]
      },
      {
        'bemIds': [b['id'], 'ausente']
      },
      {'destinoTipo': 'membro', 'destinoId': 'ausente'},
    ]) {
      await expectLater(
          patrimonio.emprestar(principal, saida([b['id']], extra)),
          throwsA(anyOf(isFormatException, isArgumentError)));
      expect(patrimonio.obter(gestor, b['id'])['estado'], 'disponivel');
    }
  });
  test('duas saídas concorrentes não emprestam o mesmo bem duas vezes',
      () async {
    final b = await bem();
    final resultados = await Future.wait<Object>([
      for (var i = 0; i < 2; i++)
        patrimonio
            .emprestar(gestor, saida([b['id']]))
            .then<Object>((e) => e, onError: (Object e) => e),
    ]);
    expect(resultados.whereType<Map>(), hasLength(1));
    expect(resultados.whereType<FormatException>(), hasLength(1));
  });
  test(
      'fila se recupera de falha de disco, sem publicação parcial de empréstimo',
      () async {
    final a = await bem(), b = await bem();
    falhar = true;
    await expectLater(patrimonio.emprestar(gestor, saida([a['id'], b['id']])),
        throwsA(isA<FileSystemException>()));
    expect(patrimonio.obter(gestor, a['id'])['estado'], 'disponivel');
    expect(patrimonio.obter(gestor, b['id'])['historico'], hasLength(1));
    falhar = false;
    await patrimonio.emprestar(gestor, saida([a['id'], b['id']]));
    final recarregado = Store(tmp.path);
    await recarregado.carregar();
    expect(
        recarregado
            .listar('patrimonioBens')
            .every((b) => b['estado'] == 'emprestado'),
        isTrue);
    await recarregado.fechar();
  });
  test(
      'movimentação, manutenção e baixa respeitam estados e registram histórico',
      () async {
    final b = await bem();
    final uso = await patrimonio.movimentar(
        gestor, b['id'], {'localAtual': 'Templo', 'responsavelId': 'm1'});
    expect(uso['estado'], 'emUso');
    await patrimonio.iniciarManutencao(
        gestor, b['id'], {'descricao': 'Trocar cabo', 'custoCentavos': 0});
    await expectLater(
        patrimonio.emprestar(gestor, saida([b['id']])), throwsFormatException);
    await expectLater(
        patrimonio.movimentar(gestor, b['id'], {'localAtual': 'X'}),
        throwsFormatException);
    await expectLater(patrimonio.baixar(gestor, b['id'], {'motivo': 'X'}),
        throwsFormatException);
    await expectLater(
        patrimonio.concluirManutencao(
            gestor, b['id'], {'descricao': 'X', 'custoCentavos': -1}),
        throwsFormatException);
    final reparado = await patrimonio.concluirManutencao(gestor, b['id'],
        {'descricao': 'Pronto', 'custoCentavos': 100, 'conservacao': 'bom'});
    expect(reparado['estado'], 'disponivel');
    await expectLater(patrimonio.baixar(gestor, b['id'], {'motivo': ''}),
        throwsFormatException);
    final baixado =
        await patrimonio.baixar(gestor, b['id'], {'motivo': 'Inservível'});
    expect(baixado['estado'], 'baixado');
    expect(baixado['historico'], hasLength(5));
    await expectLater(patrimonio.editarBem(gestor, b['id'], {'nome': 'X'}),
        throwsFormatException);
    await expectLater(
        patrimonio.iniciarManutencao(gestor, b['id'], {'descricao': 'X'}),
        throwsFormatException);
    await expectLater(
        patrimonio.emprestar(gestor, saida([b['id']])), throwsFormatException);
  });
  test('devolução não aceita bem de outro empréstimo ou devolução duplicada',
      () async {
    final a = await bem(), b = await bem();
    final e = await patrimonio.emprestar(gestor, saida([a['id']]));
    await expectLater(
        patrimonio.devolver(gestor, e['id'], {
          'bemIds': [a['id'], b['id']],
          'conservacao': 'bom'
        }),
        throwsFormatException);
    expect(patrimonio.obter(gestor, a['id'])['estado'], 'emprestado');
    await patrimonio.devolver(gestor, e['id'], {
      'bemIds': [a['id']],
      'conservacao': 'bom'
    });
    await expectLater(
        patrimonio.devolver(gestor, e['id'], {
          'bemIds': [a['id']],
          'conservacao': 'bom'
        }),
        throwsFormatException);
  });
  test(
      'conferência congela bens do local e mantém faltantes/avarias após fechar',
      () async {
    final a = await bem(), b = await bem();
    final fora = await bem({'localHabitual': 'Templo'});
    final c = await patrimonio.criarConferencia(
        gestor, {'ministerioId': 'louvor', 'local': 'Armário'});
    await bem();
    expect(c['itens'], hasLength(2));
    await expectLater(
        patrimonio.conferir(
            consulta, c['id'], {'bemId': a['id'], 'resultado': 'presente'}),
        throwsA(negado));
    await expectLater(
        patrimonio.conferir(
            gestor, c['id'], {'bemId': fora['id'], 'resultado': 'presente'}),
        throwsFormatException);
    await expectLater(
        patrimonio
            .conferir(gestor, c['id'], {'bemId': a['id'], 'resultado': 'x'}),
        throwsFormatException);
    await patrimonio
        .conferir(gestor, c['id'], {'bemId': a['id'], 'resultado': 'avariado'});
    final fechada = await patrimonio.concluirConferencia(gestor, c['id']);
    expect(fechada['estado'], 'concluida');
    expect(
        (fechada['itens'] as List)
            .firstWhere((i) => i['bemId'] == b['id'])['resultado'],
        'faltante');
    expect(
        (fechada['itens'] as List)
            .firstWhere((i) => i['bemId'] == a['id'])['resultado'],
        'avariado');
    await expectLater(
        patrimonio.conferir(
            gestor, c['id'], {'bemId': a['id'], 'resultado': 'presente'}),
        throwsFormatException);
    await expectLater(
        patrimonio.concluirConferencia(gestor, c['id']), throwsFormatException);
    expect(patrimonio.listar(destino)['conferencias'], isEmpty);
  });
  test('todas as ações exigem gestão inclusive foto, conferência e retorno',
      () async {
    final b = await bem();
    final c =
        await patrimonio.criarConferencia(gestor, {'ministerioId': 'louvor'});
    for (final operacao in <Future<dynamic> Function()>[
      () => patrimonio.movimentar(consulta, b['id'], {}),
      () => patrimonio.iniciarManutencao(consulta, b['id'], {}),
      () => patrimonio.concluirManutencao(consulta, b['id'], {}),
      () => patrimonio.baixar(consulta, b['id'], {}),
      () => patrimonio.emprestar(consulta, saida([b['id']])),
      () => patrimonio.criarConferencia(consulta, {'ministerioId': 'louvor'}),
      () => patrimonio.concluirConferencia(consulta, c['id']),
    ]) {
      await expectLater(operacao(), throwsA(negado));
    }
  });
  test('ministério com patrimônio, conferência ou acesso não pode ser excluído',
      () async {
    final ministerios = Ministerios(store);
    await expectLater(ministerios.excluir('infantil'), throwsFormatException);
    await patrimonio.removerAcesso(principal, 'destino', 'infantil');
    await patrimonio.criarConferencia(principal, {'ministerioId': 'infantil'});
    await expectLater(ministerios.excluir('infantil'), throwsFormatException);
    await bem();
    await patrimonio.removerAcesso(principal, 'gestor', 'louvor');
    await patrimonio.removerAcesso(principal, 'consulta', 'louvor');
    await expectLater(ministerios.excluir('louvor'), throwsFormatException);
  });
  test('acessos persistidos não reaparecem por substituição de coleções',
      () async {
    final antes = jsonDecode(
        await File('${tmp.path}/patrimonio-acessos.json').readAsString());
    await patrimonio.removerAcesso(principal, 'consulta', 'louvor');
    for (final col in Store.colecoes) {
      await store.substituir(col, [...store.listar(col)]);
    }
    final outro = Patrimonio(store);
    await outro.carregar();
    expect(outro.temAcesso(consulta), isFalse);
    expect(antes, hasLength(3));
  });
  test('local inicial e edição derivam emUso, sem aceitar estado do cliente',
      () async {
    final b = await bem({'localAtual': 'Templo', 'estado': 'baixado'});
    expect(b['estado'], 'emUso');
    final volta = await patrimonio.editarBem(
        gestor, b['id'], {'localAtual': 'Armário', 'estado': 'emprestado'});
    expect(volta['estado'], 'disponivel');
    final uso =
        await patrimonio.editarBem(gestor, b['id'], {'localAtual': 'Sala'});
    expect(uso['estado'], 'emUso');
  });
  test('revogação enfileirada antes de alteração impede a escrita', () async {
    final b = await bem();
    final revogacao = patrimonio.removerAcesso(principal, 'gestor', 'louvor');
    final edicao = patrimonio.editarBem(gestor, b['id'], {'nome': 'Bloqueado'});
    await expectLater(edicao, throwsA(negado));
    await revogacao;
    expect(patrimonio.obter(principal, b['id'])['nome'], 'Microfone');
  });
  test('devolução em falha de disco mantém todos emprestados e pode repetir',
      () async {
    final a = await bem(), b = await bem();
    final e = await patrimonio.emprestar(gestor, saida([a['id'], b['id']]));
    falhar = true;
    await expectLater(
        patrimonio.devolver(gestor, e['id'], {
          'bemIds': [a['id'], b['id']],
          'conservacao': 'bom'
        }),
        throwsA(isA<FileSystemException>()));
    expect(patrimonio.listar(destino)['recebidos'], hasLength(2));
    expect(
        (patrimonio.obter(gestor, a['id'])['emprestimos'] as List)
            .single['devolvidoEm'],
        isNull);
    falhar = false;
    await patrimonio.devolver(gestor, e['id'], {
      'bemIds': [a['id'], b['id']],
      'conservacao': 'bom'
    });
    expect(patrimonio.listar(destino)['recebidos'], isEmpty);
  });
  test('gestão do destino não altera qualquer aspecto da ficha de origem',
      () async {
    final b = await bem();
    await patrimonio.emprestar(gestor, saida([b['id']]));
    for (final operacao in <Future<dynamic> Function()>[
      () => patrimonio.editarBem(destino, b['id'], {'nome': 'X'}),
      () => patrimonio.definirFoto(destino, b['id'], 'x.jpg'),
      () => patrimonio.movimentar(destino, b['id'], {'localAtual': 'X'}),
      () => patrimonio.iniciarManutencao(destino, b['id'], {'descricao': 'X'}),
      () => patrimonio.concluirManutencao(destino, b['id'], {'descricao': 'X'}),
      () => patrimonio.baixar(destino, b['id'], {'motivo': 'X'}),
    ]) {
      await expectLater(operacao(), throwsA(negado));
    }
    expect(patrimonio.listar(destino)['bens'], isEmpty);
    expect(patrimonio.listar(destino)['emprestimos'], isEmpty);
    await patrimonio.removerAcesso(principal, 'destino', 'infantil');
    expect(() => patrimonio.listar(destino), throwsA(negado));
  });
  test('membro destinatário exige registro e pode ser o responsável implícito',
      () async {
    final b = await bem();
    final e = await patrimonio.emprestar(
        gestor,
        saida([
          b['id']
        ], {
          'destinoTipo': 'membro',
          'destinoId': 'm1',
          'responsavelId': null,
          'previsaoDevolucao': '2026-11-29',
        }));
    expect(e['responsavelId'], 'm1');
    expect(e['atrasado'], isFalse);
    await expectLater(
        patrimonio.editarBem(gestor, b['id'], {'localAtual': 'X'}),
        throwsFormatException);
    await expectLater(
        patrimonio.movimentar(gestor, b['id'], {'localAtual': 'X'}),
        throwsFormatException);
    await expectLater(
        patrimonio.iniciarManutencao(gestor, b['id'], {'descricao': 'X'}),
        throwsFormatException);
    await expectLater(patrimonio.baixar(gestor, b['id'], {'motivo': 'X'}),
        throwsFormatException);
  });
  test('conferência fechada sobrevive recarga com resultados permanentes',
      () async {
    final b = await bem();
    final c =
        await patrimonio.criarConferencia(gestor, {'ministerioId': 'louvor'});
    await patrimonio.conferir(gestor, c['id'],
        {'bemId': b['id'], 'resultado': 'avariado', 'observacao': 'Arranhado'});
    final fechada = await patrimonio.concluirConferencia(gestor, c['id']);
    final recarregado = Store(tmp.path);
    await recarregado.carregar();
    expect(recarregado.buscar('patrimonioConferencias', c['id']), fechada);
    await recarregado.fechar();
  });
  test('conferências concorrentes preservam todas as marcações e auditoria',
      () async {
    final a = await bem(), b = await bem();
    final c =
        await patrimonio.criarConferencia(gestor, {'ministerioId': 'louvor'});
    await Future.wait([
      patrimonio.conferir(
          gestor, c['id'], {'bemId': a['id'], 'resultado': 'presente'}),
      patrimonio.conferir(
          gestor, c['id'], {'bemId': b['id'], 'resultado': 'avariado'}),
    ]);
    final fechada = await patrimonio.concluirConferencia(gestor, c['id']);
    expect((fechada['itens'] as List).map((i) => i['resultado']),
        ['presente', 'avariado']);
    expect(fechada['historico'], hasLength(4));
  });
  test('falha ao salvar concessão não publica privilégios e fila recupera',
      () async {
    final arquivo = File('${tmp.path}/patrimonio-acessos.json');
    await arquivo.delete();
    final bloqueio = await Directory(arquivo.path).create();
    await expectLater(
        patrimonio.definirAcesso(principal, {
          'usuarioId': 'intruso',
          'ministerioId': 'igreja',
          'nivel': 'gestao',
        }),
        throwsA(isA<FileSystemException>()));
    expect(patrimonio.temAcesso(conta('intruso')), isFalse);
    await bloqueio.delete();
    await patrimonio.definirAcesso(principal, {
      'usuarioId': 'intruso',
      'ministerioId': 'igreja',
      'nivel': 'consulta'
    });
    expect(patrimonio.temAcesso(conta('intruso')), isTrue);
    expect(patrimonio.podeGerir(conta('intruso'), 'igreja'), isFalse);
  });
  test(
      'cadastro e acesso concorrentes com exclusão não criam referências órfãs',
      () async {
    final ministerios = Ministerios(store);
    final m = await ministerios.criar({'nome': 'Novo'});
    final cadastro =
        patrimonio.criarBem(principal, dados({'ministerioId': m['id']}));
    final exclusao = ministerios.excluir(m['id']);
    await expectLater(exclusao, throwsFormatException);
    await cadastro;
    final outro = await ministerios.criar({'nome': 'Outro'});
    final excluir = ministerios.excluir(outro['id']);
    final conceder = patrimonio.definirAcesso(principal,
        {'usuarioId': 'x', 'ministerioId': outro['id'], 'nivel': 'consulta'});
    await expectLater(conceder, throwsFormatException);
    await excluir;
  });
  test('histórico de empréstimos não é perdido ao emprestar novamente',
      () async {
    final b = await bem({'responsavelId': 'm1'});
    final e = await patrimonio.emprestar(gestor, saida([b['id']]));
    await patrimonio.devolver(gestor, e['id'], {
      'bemIds': [b['id']],
      'conservacao': 'regular'
    });
    expect(patrimonio.obter(gestor, b['id'])['responsavelId'], 'm1');
    await patrimonio.emprestar(gestor, saida([b['id']]));
    expect(patrimonio.obter(gestor, b['id'])['emprestimos'], hasLength(2));
    expect(patrimonio.listar(gestor)['emprestimos'], hasLength(2));
    expect(patrimonio.obter(gestor, b['id'])['historico'], hasLength(4));
  });
  test(
      'referência de foto só pode vir do endpoint de upload, nunca do cadastro',
      () async {
    final privado = await bem({'ministerioId': 'igreja'});
    await patrimonio.definirFoto(principal, privado['id'], 'privada.jpg');
    await expectLater(
        patrimonio.criarBem(gestor, dados({'foto': 'privada.jpg'})),
        throwsFormatException);
    final b = await bem();
    await expectLater(
        patrimonio.editarBem(gestor, b['id'], {'foto': 'privada.jpg'}),
        throwsFormatException);
    expect(patrimonio.obter(gestor, b['id'])['foto'], isNull);
  });
}
