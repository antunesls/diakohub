import 'dart:io';

import 'package:diako_server/atas.dart';
import 'package:diako_server/ministerios.dart';
import 'package:diako_server/store.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Store store;
  late Ministerios ministerios;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('diako_ministerios');
    store = Store(tmp.path);
    await store.carregar();
    ministerios = Ministerios(store);
  });
  tearDown(() async {
    await store.fechar();
    await tmp.delete(recursive: true);
  });

  test('na subida: cria os fixos e liga as atas antigas ao ministério certo', () async {
    await store.salvarVarios('atas', [
      {'id': 'a1', 'tipo': 'conselho', 'data': '2026-01-10', 'status': 'aprovada'},
      {'id': 'a2', 'tipo': 'ministerio', 'ministerio': 'Jovens', 'data': '2026-02-10', 'status': 'rascunho'},
      {'id': 'a3', 'tipo': 'ministerio', 'ministerio': 'JOVENS ', 'data': '2026-03-10', 'status': 'rascunho'},
      {'id': 'a4', 'tipo': 'outra', 'data': '2026-04-10', 'status': 'rascunho'},
    ]);
    await store.salvarVarios('membros', [
      {'id': 'm1', 'nome': 'Ana', 'ministerios': ['Jovens', 'Dança']},
    ]);
    // Antes da migração (ex.: backup antigo restaurado): a de ministério nunca fica aberta a todos.
    expect(AcessoAtas.donoDa(store.buscar('atas', 'a2')!), '?');
    expect(AcessoAtas.donoDa(store.buscar('atas', 'a1')!), 'conselho');
    expect(const AcessoAtas().ve(store.buscar('atas', 'a2')!), isFalse);

    await ministerios.garantirPadroes();
    final nomes = [for (final m in ministerios.listar()) m['nome']];
    expect(nomes, ['Assembleia', 'Conselho', 'Diretoria', 'Jovens'], reason: 'fixos primeiro; "JOVENS " é o mesmo');
    final jovens = ministerios.porNome('jovens')!['id'];
    expect(store.buscar('atas', 'a1')!['ministerioId'], 'conselho');
    expect(store.buscar('atas', 'a2')!['ministerioId'], jovens);
    expect(store.buscar('atas', 'a3')!['ministerioId'], jovens);
    expect(store.buscar('atas', 'a4')!['ministerioId'], '', reason: '"Outra" sem ministério: para todos com acesso às atas');
    expect(ministerios.doMembro('m1'), {jovens});
    expect(ministerios.semCadastro(), {'Dança': 1}, reason: 'nome solto no cadastro de membro não vira ministério sozinho');

    // Rodar de novo não duplica nem mexe no que já foi ligado.
    await ministerios.garantirPadroes();
    expect(ministerios.listar(), hasLength(4));
  });

  test('excluir tira o nome das pessoas; renomear troca nas pessoas', () async {
    final danca = await ministerios.criar({'nome': 'Dança'});
    await store.salvar('membros', {'id': 'm1', 'nome': 'Ana', 'ministerios': ['danca', 'Louvor']});
    await ministerios.editar(danca['id'] as String, {'nome': 'Dança e Artes'});
    expect(store.buscar('membros', 'm1')!['ministerios'], ['Dança e Artes', 'Louvor']);
    await ministerios.excluir(danca['id'] as String);
    expect(store.buscar('membros', 'm1')!['ministerios'], ['Louvor']);
    await expectLater(ministerios.criar({'nome': 'A, B'}), throwsFormatException);
  });

  test('líder, reuniões e cor: o líder é do ministério e sai junto quando a pessoa sai', () async {
    final louvor = await ministerios.criar({'nome': 'Louvor', 'reuniao': ' Quinta,   20h ', 'cor': '#B5562F'});
    expect(louvor['reuniao'], 'Quinta, 20h');
    expect(louvor['cor'], '#b5562f');
    final id = louvor['id'] as String;
    await store.salvarVarios('membros', [
      {'id': 'm1', 'nome': 'Ana', 'ministerios': ['Louvor']},
      {'id': 'm2', 'nome': 'Bruno', 'ministerios': <String>[]},
    ]);
    expect(() => ministerios.editar(id, {'lider': 'm2'}), throwsA(isA<FormatException>()),
        reason: 'quem não participa não pode liderar');
    expect(() => ministerios.editar(id, {'cor': '#000000'}), throwsA(isA<FormatException>()));
    expect(() => ministerios.editar(id, {'reuniao': 'x' * 61}), throwsA(isA<FormatException>()));
    await ministerios.editar(id, {'lider': 'm1'});
    expect(ministerios.liderDe(ministerios.buscar(id)!), 'm1');

    // Saindo pelo cadastro de membros, a lista não mostra mais como líder.
    await store.salvar('membros', {'id': 'm1', 'nome': 'Ana', 'ministerios': <String>[]});
    expect(ministerios.liderDe(ministerios.buscar(id)!), isNull);
    // Saindo pela tela de ministérios, o líder é apagado.
    await store.salvar('membros', {'id': 'm1', 'nome': 'Ana', 'ministerios': ['Louvor']});
    expect(ministerios.liderDe(ministerios.buscar(id)!), 'm1');
    await ministerios.vincular(id, ['m1'], entrar: false);
    expect(ministerios.buscar(id)!['lider'], '');

    // Os fixos aceitam líder, reuniões e cor, mas não troca de nome.
    await ministerios.garantirPadroes();
    final conselho = await ministerios.editar('conselho', {'reuniao': '1º sábado, 9h', 'cor': ''});
    expect(conselho['reuniao'], '1º sábado, 9h');
  });

  test('liderança por grupo: a comissão (outro ministério) lidera o louvor', () async {
    final louvor = (await ministerios.criar({'nome': 'Louvor'}))['id'] as String;
    final comissao = (await ministerios.criar({'nome': 'Comissão do Louvor'}))['id'] as String;
    final infantil = (await ministerios.criar({'nome': 'Infantil'}))['id'] as String;
    await store.salvarVarios('membros', [
      {'id': 'm1', 'nome': 'Ana', 'ministerios': ['Louvor', 'Comissão do Louvor']},
      {'id': 'm2', 'nome': 'Bruno', 'ministerios': ['Comissão do Louvor']},
    ]);
    await ministerios.editar(louvor, {'lider': 'm1'});
    await ministerios.editar(louvor, {'lider': '', 'liderMinisterio': comissao});
    var doc = ministerios.buscar(louvor)!;
    expect(doc['liderMinisterio'], comissao);
    expect(doc['lider'], '', reason: 'pessoa ou grupo, nunca os dois');
    expect(ministerios.grupoLider(doc)!['nome'], 'Comissão do Louvor');
    expect([for (final p in ministerios.pessoas(comissao)) p['nome']], ['Ana', 'Bruno']);

    // A mesma comissão pode liderar mais de um ministério.
    await ministerios.editar(infantil, {'liderMinisterio': comissao});
    expect([for (final m in ministerios.liderados(comissao)) m['nome']], ['Infantil', 'Louvor']);

    expect(() => ministerios.editar(comissao, {'liderMinisterio': comissao}), throwsA(isA<FormatException>()));
    expect(() => ministerios.editar(comissao, {'liderMinisterio': louvor}), throwsA(isA<FormatException>()),
        reason: 'um não lidera o outro de volta');
    expect(() => ministerios.editar(louvor, {'liderMinisterio': 'nao-existe'}), throwsA(isA<FormatException>()));

    // Voltar para uma pessoa tira o grupo.
    await ministerios.editar(infantil, {'lider': '', 'liderMinisterio': ''});
    await ministerios.editar(louvor, {'lider': 'm1'});
    expect(ministerios.buscar(louvor)!['liderMinisterio'], '');

    // Excluir o grupo deixa quem ele liderava sem liderança.
    await ministerios.editar(louvor, {'lider': '', 'liderMinisterio': comissao});
    await ministerios.excluir(comissao);
    expect(ministerios.buscar(louvor)!['liderMinisterio'], '');
  });
}
