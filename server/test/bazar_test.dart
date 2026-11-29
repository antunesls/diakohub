import 'dart:io';

import 'package:diako_server/bazar.dart';
import 'package:diako_server/bazar_pdf.dart';
import 'package:diako_server/store.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Store store;
  late Bazar bazar;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('diako_bazar');
    store = Store(tmp.path);
    await store.carregar();
    bazar = Bazar(store, agora: () => DateTime(2026, 11, 29, 10));
  });
  tearDown(() async {
    await store.fechar();
    await tmp.delete(recursive: true);
  });

  Future<Map<String, dynamic>> peca({String nome = 'Casaco de lã', int preco = 2500}) =>
      bazar.criarItem({'nome': nome, 'categoria': 'Roupas', 'tipo': 'unico', 'precoCentavos': preco}, por: 'Marta');
  Future<Map<String, dynamic>> produto({int quantidade = 10}) => bazar.criarItem(
      {'nome': 'Bolo de pote', 'categoria': 'Comidas', 'tipo': 'quantidade', 'precoCentavos': 800, 'quantidade': quantidade},
      por: 'Marta');

  test('códigos das etiquetas são sequenciais mesmo com cadastros simultâneos', () async {
    final itens = await Future.wait([for (var i = 0; i < 5; i++) peca(nome: 'Peça $i')]);
    expect(itens.map((i) => i['codigo']).toSet(), {'BZ-0001', 'BZ-0002', 'BZ-0003', 'BZ-0004', 'BZ-0005'});
    final terceiro = itens.firstWhere((i) => i['codigo'] == 'BZ-0003');
    expect(bazar.itemPorCodigo('bz-0003')?['id'], terceiro['id']);
  });

  test('peça única sempre tem quantidade 1; produto exige quantidade', () async {
    final p = await bazar.criarItem({'nome': 'Vestido', 'categoria': 'Roupas', 'tipo': 'unico', 'precoCentavos': 1800, 'quantidade': 9},
        por: 'x');
    expect(p['quantidade'], 1);
    expect(() => bazar.criarItem({'nome': 'Pão', 'categoria': 'Comidas', 'tipo': 'quantidade', 'precoCentavos': 1000}, por: 'x'),
        throwsFormatException);
  });

  test('preço só em centavos inteiros e maior que zero', () async {
    for (final preco in [0, -100, 12.5, '1500', null]) {
      expect(() => bazar.criarItem({'nome': 'X', 'categoria': 'Y', 'precoCentavos': preco}, por: 'x'), throwsFormatException,
          reason: '$preco');
    }
  });

  test('baixa tira do estoque com motivo e não passa do disponível', () async {
    final p = await produto(quantidade: 5);
    final depois = await bazar.baixa(p['id'], {'quantidade': 2, 'motivo': 'doacao', 'observacao': 'Lar Esperança'}, por: 'Joel');
    expect(depois['quantidade'], 3);
    expect((depois['movimentos'] as List).last, containsPair('motivo', 'doacao'));
    expect(() => bazar.baixa(p['id'], {'quantidade': 4, 'motivo': 'descarte'}, por: 'Joel'), throwsStateError);
    expect(() => bazar.baixa(p['id'], {'quantidade': 1, 'motivo': 'qualquer'}, por: 'Joel'), throwsFormatException);
  });

  test('peça única baixada fica como baixada e não aceita outra baixa', () async {
    final p = await peca();
    final depois = await bazar.baixa(p['id'], {'motivo': 'descarte'}, por: 'Joel');
    expect(depois['quantidade'], 0);
    expect(depois['situacao'], 'baixado');
    expect(() => bazar.baixa(p['id'], {'motivo': 'descarte'}, por: 'Joel'), throwsStateError);
  });

  test('inventário grava a diferença; produto zerado fica esgotado', () async {
    final p = await produto(quantidade: 10);
    final contado = await bazar.ajustar(p['id'], {'contagem': 7}, por: 'Marta');
    expect(contado['quantidade'], 7);
    expect((contado['movimentos'] as List).last, containsPair('quantidade', -3));
    final zerado = await bazar.ajustar(p['id'], {'contagem': 0}, por: 'Marta');
    expect(zerado['situacao'], 'esgotado');
    final reposto = await bazar.entrada(p['id'], {'quantidade': 12}, por: 'Marta');
    expect(reposto['quantidade'], 12);
    expect(reposto['situacao'], 'disponivel');
  });

  test('preço novo pede etiqueta nova', () async {
    final p = await peca();
    await bazar.marcarEtiquetasImpressas([p['id']]);
    expect(bazar.itensParaEtiquetas(), isEmpty);
    final caro = await bazar.editarItem(p['id'], {'precoCentavos': 3000}, por: 'Marta');
    expect(caro['etiquetaImpressa'], false);
    expect(bazar.itensParaEtiquetas().single['id'], p['id']);
  });

  test('só exclui item sem movimentação', () async {
    final p = await produto();
    await bazar.baixa(p['id'], {'quantidade': 1, 'motivo': 'perda'}, por: 'x');
    expect(() => bazar.excluirItem(p['id']), throwsStateError);
    final engano = await peca();
    await bazar.excluirItem(engano['id']);
    expect(store.buscar(Bazar.colItens, engano['id']), isNull);
  });

  test('doação com itens no estoque não pode ser excluída', () async {
    final d = await bazar.criarDoacao({'doador': 'Família Rocha', 'data': '2026-11-22', 'telefone': '(11) 98888-7777'}, por: 'x');
    await bazar.criarItem({'nome': 'Sapato', 'categoria': 'Calçados', 'precoCentavos': 1500, 'doacaoId': d['id']}, por: 'x');
    expect(() => bazar.excluirDoacao(d['id']), throwsStateError);
    expect(() => bazar.criarItem({'nome': 'X', 'categoria': 'Y', 'precoCentavos': 100, 'doacaoId': 'nao-existe'}, por: 'x'),
        throwsFormatException);
  });

  test('só uma edição aberta por vez; a atual é a aberta ou a próxima planejada', () async {
    final natal = await bazar.criarEdicao({'nome': 'Bazar de Natal', 'inicio': '2026-12-05', 'fim': '2026-12-06'}, por: 'x');
    await bazar.criarEdicao({'nome': 'Bazar de Páscoa', 'inicio': '2027-03-27'}, por: 'x');
    expect(bazar.edicaoAtual()?['id'], natal['id']);
    await bazar.editarEdicao(natal['id'], {'estado': 'aberta'}, por: 'x');
    expect(() => bazar.criarEdicao({'nome': 'Outra', 'inicio': '2027-01-01', 'estado': 'aberta'}, por: 'x'), throwsStateError);
    expect(() => bazar.criarEdicao({'nome': 'Errada', 'inicio': '2027-01-05', 'fim': '2027-01-01'}, por: 'x'),
        throwsFormatException);
  });

  test('backup recusa item do Bazar sem preço em centavos', () {
    expect(() => Bazar.validarBackup(Bazar.colItens,
        {'id': 'a', 'numero': 1, 'codigo': 'BZ-0001', 'tipo': 'unico', 'precoCentavos': 12.5, 'quantidade': 1, 'movimentos': []}),
        throwsFormatException);
    Bazar.validarBackup(Bazar.colDoacoes, {'id': 'a', 'doador': 'X', 'data': '2026-11-22'});
  });

  test('reais formata em pt-BR', () {
    expect(reais(0), r'R$ 0,00');
    expect(reais(500), r'R$ 5,00');
    expect(reais(318450), r'R$ 3.184,50');
    expect(reais(123456789), r'R$ 1.234.567,89');
    expect(reais(-250), r'-R$ 2,50');
  });

  test('etiquetas: PDF com várias páginas', () async {
    final pdf = await gerarEtiquetasPdf([
      for (var i = 1; i <= 30; i++) EtiquetaBazar(codigo: 'BZ-${'$i'.padLeft(4, '0')}', nome: 'Peça número $i — “especial”', precoCentavos: i * 100),
    ], rodape: 'Bazar de Natal');
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    expect(RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf)).length, 2);
  });
}
