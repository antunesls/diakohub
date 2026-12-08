import 'dart:io';

import 'package:diako_server/bazar.dart';
import 'package:diako_server/bazar_pdf.dart';
import 'package:diako_server/pagina_inicial.dart';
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

  group('caixa e vendas', () {
    late Map<String, dynamic> caixa;
    setUp(() async {
      await bazar.criarEdicao({'nome': 'Natal', 'inicio': '2026-12-05', 'estado': 'aberta'}, por: 'x');
      caixa = await bazar.abrirCaixa({'nome': 'Caixa 1', 'trocoCentavos': 15000}, por: 'Marta');
    });

    test('caixa só abre com edição aberta e o mesmo nome não abre duas vezes', () async {
      expect(() => bazar.abrirCaixa({'nome': 'Caixa 1'}, por: 'x'), throwsStateError);
      final outro = await bazar.abrirCaixa({'nome': 'Caixa 2'}, por: 'x');
      expect(outro['trocoCentavos'], 0);
    });

    test('venda baixa o estoque com o preço do cadastro e calcula o troco', () async {
      final casaco = await peca();
      final bolo = await produto(quantidade: 5);
      final venda = await bazar.vender({'caixaId': caixa['id'], 'forma': 'dinheiro', 'recebidoCentavos': 5000, 'totalEsperado': 4100,
        'itens': [{'itemId': casaco['id']}, {'itemId': bolo['id'], 'quantidade': 2}]}, por: 'Rute');
      expect(venda['totalCentavos'], 2500 + 1600);
      expect(venda['trocoCentavos'], 900);
      expect(venda['numero'], 1);
      expect(bazar.item(casaco['id'])['situacao'], 'vendido');
      expect(bazar.item(bolo['id'])['quantidade'], 3);
      expect((bazar.item(bolo['id'])['movimentos'] as List).last, containsPair('vendaId', venda['id']));
    });

    test('peça única não é vendida duas vezes, nem por dois celulares ao mesmo tempo', () async {
      final casaco = await peca();
      final pedido = {'caixaId': caixa['id'], 'forma': 'pix', 'itens': [{'itemId': casaco['id']}]};
      final resultados = await Future.wait([
        bazar.vender(pedido, por: 'Rute').then((_) => 'ok', onError: (Object e) => 'erro'),
        bazar.vender(pedido, por: 'Ana').then((_) => 'ok', onError: (Object e) => 'erro'),
      ]);
      expect(resultados..sort(), ['erro', 'ok']);
    });

    test('preço mudou entre a tela e a confirmação: recusa', () async {
      final casaco = await peca();
      expect(() => bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'totalEsperado': 2000,
        'itens': [{'itemId': casaco['id']}]}, por: 'x'), throwsStateError);
      expect(bazar.item(casaco['id'])['quantidade'], 1);
    });

    test('dinheiro recebido menor que o total é recusado', () async {
      final casaco = await peca();
      expect(() => bazar.vender({'caixaId': caixa['id'], 'forma': 'dinheiro', 'recebidoCentavos': 2000,
        'itens': [{'itemId': casaco['id']}]}, por: 'x'), throwsFormatException);
    });

    test('cancelar devolve ao estoque e sai do total do caixa', () async {
      final casaco = await peca();
      final venda = await bazar.vender({'caixaId': caixa['id'], 'forma': 'cartao', 'itens': [{'itemId': casaco['id']}]}, por: 'x');
      expect(() => bazar.cancelarVenda(venda['id'], {}, por: 'Marta'), throwsFormatException);
      await bazar.cancelarVenda(venda['id'], {'motivo': 'Cliente desistiu'}, por: 'Marta');
      expect(bazar.item(casaco['id'])['situacao'], 'disponivel');
      final resumo = bazar.resumoCaixa(bazar.caixa(caixa['id']));
      expect(resumo['totalCentavos'], 0);
      expect(resumo['canceladas'], 1);
      expect(() => bazar.cancelarVenda(venda['id'], {'motivo': 'de novo'}, por: 'Marta'), throwsStateError);
    });

    test('fechamento: esperado = troco + dinheiro + suprimento - sangria, diferença registrada', () async {
      final bolo = await produto(quantidade: 50);
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'dinheiro', 'itens': [{'itemId': bolo['id'], 'quantidade': 10}]}, por: 'x');
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'itens': [{'itemId': bolo['id'], 'quantidade': 5}]}, por: 'x');
      await bazar.movimentarCaixa(caixa['id'], {'tipo': 'sangria', 'valorCentavos': 10000, 'observacao': 'cofre'}, por: 'Marta');
      await bazar.movimentarCaixa(caixa['id'], {'tipo': 'suprimento', 'valorCentavos': 2000}, por: 'Marta');
      expect(() => bazar.movimentarCaixa(caixa['id'], {'tipo': 'sangria', 'valorCentavos': 999999}, por: 'x'), throwsStateError);
      // 150,00 + 80,00 + 20,00 - 100,00 = 150,00 esperados; contamos 147,50.
      final fechado = await bazar.fecharCaixa(caixa['id'], {'contagem': {'10000': 1, '2000': 2, '500': 1, '200': 1, '50': 1}}, por: 'Marta');
      final f = fechado['fechamento'];
      expect(f['esperadoCentavos'], 15000);
      expect(f['contadoCentavos'], 14750);
      expect(f['diferencaCentavos'], -250);
      expect(f['resumo']['porForma'], {'dinheiro': 8000, 'pix': 4000, 'cartao': 0});
      expect(() => bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'itens': [{'itemId': bolo['id']}]}, por: 'x'),
          throwsStateError);
      expect(() => bazar.fecharCaixa(caixa['id'], {'contagem': {}}, por: 'x'), throwsStateError);
    });

    test('contagem com cédula que não existe é recusada', () {
      expect(() => bazar.fecharCaixa(caixa['id'], {'contagem': {'300': 1}}, por: 'x'), throwsFormatException);
    });

    test('PDV recebe só itens disponíveis e campos enxutos', () async {
      final casaco = await peca();
      await bazar.baixa((await peca(nome: 'Rasgado'))['id'], {'motivo': 'descarte'}, por: 'x');
      final dados = bazar.pdv(caixaId: caixa['id']);
      expect((dados['itens'] as List).map((i) => i['id']), [casaco['id']]);
      expect((dados['itens'] as List).single.containsKey('movimentos'), isFalse);
      expect((dados['caixas'] as List).single['nome'], 'Caixa 1');
    });
  });

  group('promoções e relatório', () {
    late Map<String, dynamic> edicao;
    late Map<String, dynamic> caixa;
    setUp(() async {
      edicao = await bazar.criarEdicao({'nome': 'Natal', 'inicio': '2026-11-29', 'fim': '2026-11-30', 'estado': 'aberta'}, por: 'x');
      caixa = await bazar.abrirCaixa({'nome': 'Caixa 1'}, por: 'Marta');
    });
    Future<Map<String, dynamic>> livro() =>
        bazar.criarItem({'nome': 'Livro', 'categoria': 'Livros', 'tipo': 'quantidade', 'quantidade': 10, 'precoCentavos': 1250}, por: 'x');

    test('promoção vale só na categoria e no horário; a melhor vence; venda guarda preço e desconto', () async {
      final l = await livro();
      final casaco = await peca();
      // Agora (fixo nos testes) é 29/11/2026 10:00.
      await bazar.criarPromocao(edicao['id'], {'nome': 'Livros pela metade', 'categoria': 'Livros', 'tipo': 'percentual', 'valor': 50,
        'inicio': '2026-11-29T08:00', 'fim': '2026-11-29T18:00'}, por: 'x');
      await bazar.criarPromocao(edicao['id'], {'nome': 'Tudo a R\$ 3', 'categoria': '', 'tipo': 'precoFixo', 'valor': 300,
        'inicio': '2026-11-30T14:00', 'fim': '2026-11-30T18:00'}, por: 'x');
      final e = store.buscar(Bazar.colEdicoes, edicao['id'])!;
      expect(bazar.precoAgora(l, e), (preco: 625, promocao: 'Livros pela metade'));
      expect(bazar.precoAgora(casaco, e), (preco: 2500, promocao: null));
      final pdv = (bazar.pdv()['itens'] as List).firstWhere((i) => i['id'] == l['id']);
      expect((pdv['precoCentavos'], pdv['precoOriginalCentavos'], pdv['promocao']), (625, 1250, 'Livros pela metade'));
      expect((bazar.pdv()['promocoes'] as List).single['nome'], 'Livros pela metade');
      final venda = await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'totalEsperado': 625 * 2 + 2500,
        'itens': [{'itemId': l['id'], 'quantidade': 2}, {'itemId': casaco['id']}]}, por: 'Rute');
      expect(venda['totalCentavos'], 3750);
      final linha = (venda['itens'] as List).firstWhere((i) => i['itemId'] == l['id']);
      expect((linha['precoCentavos'], linha['precoFinalCentavos'], linha['promocao']), (1250, 625, 'Livros pela metade'));
    });

    test('promoção inválida é recusada e pode ser apagada', () async {
      expect(() => bazar.criarPromocao(edicao['id'], {'nome': 'X', 'tipo': 'percentual', 'valor': 95,
        'inicio': '2026-11-29T08:00', 'fim': '2026-11-29T18:00'}, por: 'x'), throwsFormatException);
      expect(() => bazar.criarPromocao(edicao['id'], {'nome': 'X', 'tipo': 'percentual', 'valor': 10,
        'inicio': '2026-11-29T18:00', 'fim': '2026-11-29T08:00'}, por: 'x'), throwsFormatException);
      final p = await bazar.criarPromocao(edicao['id'], {'nome': 'Dez', 'tipo': 'percentual', 'valor': 10,
        'inicio': '2026-11-29T08:00', 'fim': '2026-11-29T18:00'}, por: 'x');
      await bazar.excluirPromocao(edicao['id'], p['id']);
      expect(store.buscar(Bazar.colEdicoes, edicao['id'])!['promocoes'], isEmpty);
    });

    test('CSV de vendas neutraliza texto hostil sem alterar valores e colunas', () async {
      final l = await livro();
      await bazar.editarItem(l['id'], {'nome': '=2+2'}, por: 'x');
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'itens': [{'itemId': l['id']}]}, por: '  @SOMA(1;2)');
      final csv = bazar.relatorioCsv(edicao['id']);
      expect(csv, contains("'=2+2"));
      expect(csv, contains("'  @SOMA(1;2)"));
      expect(csv, contains('"12,50"'));
      expect(csv, startsWith('﻿"Venda";"Data"'));
    });

    test('relatório soma por forma, categoria, vendedor, dia e hora, sem as canceladas', () async {
      final l = await livro();
      final casaco = await peca();
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'dinheiro', 'itens': [{'itemId': l['id'], 'quantidade': 3}]}, por: 'Rute');
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'itens': [{'itemId': casaco['id']}]}, por: 'Ana');
      final cancelada = await bazar.vender({'caixaId': caixa['id'], 'forma': 'cartao', 'itens': [{'itemId': l['id']}]}, por: 'Ana');
      await bazar.cancelarVenda(cancelada['id'], {'motivo': 'erro'}, por: 'Marta');
      await bazar.baixa(l['id'], {'quantidade': 2, 'motivo': 'doacao'}, por: 'x');
      final r = bazar.relatorio(edicao['id']);
      expect(r['totalCentavos'], 3750 + 2500);
      expect((r['vendas'], r['canceladas'], r['pecasVendidas']), (2, 1, 4));
      expect(r['ticketMedioCentavos'], 3125);
      expect(r['porForma'], {'dinheiro': 3750, 'pix': 2500, 'cartao': 0});
      expect((r['porCategoria'] as List).map((c) => c['categoria']), ['Livros', 'Roupas']);
      expect((r['porVendedor'] as List).map((v) => (v['vendedor'], v['quantidade'])), [('Rute', 1), ('Ana', 1)]);
      expect((r['porDia'] as List).single['dia'], '2026-11-29');
      expect((r['porHora'] as List).single['hora'], 10);
      expect((r['baixas'] as List).single, containsPair('quantidade', 2));
      expect((r['comparativo'] as List).single['totalCentavos'], 6250);
      final csv = bazar.relatorioCsv(edicao['id']);
      expect(csv, startsWith('﻿"Venda";"Data"'));
      expect(csv, contains('"1";"29/11/2026";"10:00";"Caixa 1";"Rute";"Dinheiro";"BZ-0001";"Livro";"Livros";"3";"12,50";"12,50";"";"37,50";"ok"'));
      expect(csv, contains('"cancelada"'));
      final pdf = await gerarRelatorioBazarPdf(r, igreja: 'Igreja Teste');
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    });
  });

  group('vitrine, TV e equipe', () {
    test('vitrine: só com edição visível; destaques à venda, com preço da promoção', () async {
      expect(bazar.vitrine(), isNull);
      final e = await bazar.criarEdicao({'nome': 'Natal', 'inicio': '2026-11-29', 'fim': '2026-11-30', 'estado': 'aberta',
        'horario': 'Sáb 8h às 18h', 'local': 'Salão'}, por: 'x');
      final bolsa = await peca(nome: 'Bolsa');
      await bazar.editarItem(bolsa['id'], {'destaque': true}, por: 'x');
      final vendida = await peca(nome: 'Vestido');
      await bazar.editarItem(vendida['id'], {'destaque': true}, por: 'x');
      await bazar.baixa(vendida['id'], {'motivo': 'perda'}, por: 'x');
      await peca(nome: 'Sem destaque');
      await bazar.criarPromocao(e['id'], {'nome': 'Roupas -20%', 'categoria': 'Roupas', 'tipo': 'percentual', 'valor': 20,
        'inicio': '2026-11-29T00:00', 'fim': '2026-11-30T23:00'}, por: 'x');
      final v = bazar.vitrine()!;
      expect((v['nome'], v['horario'], v['local']), ('Natal', 'Sáb 8h às 18h', 'Salão'));
      final destaques = v['destaques'] as List;
      expect(destaques.map((d) => d['nome']), ['Bolsa']);
      expect((destaques.single['precoCentavos'], destaques.single['precoOriginalCentavos']), (2000, 2500));
      expect((v['promocoes'] as List).single['nome'], 'Roupas -20%');
      await bazar.definirFoto(bolsa['id'], 'aaaaaaaaaaaaaaaaaaaa.jpg');
      expect(bazar.fotoPublica('aaaaaaaaaaaaaaaaaaaa.jpg'), isTrue);
      await bazar.editarItem(bolsa['id'], {'destaque': false}, por: 'x');
      expect(bazar.fotoPublica('aaaaaaaaaaaaaaaaaaaa.jpg'), isFalse);
      await bazar.editarEdicao(e['id'], {'mostrarNoSite': false}, por: 'x');
      expect(bazar.vitrine(), isNull);
    });

    test('TV: edição aberta sempre; planejada só nos 21 dias antes', () async {
      final longe = await bazar.criarEdicao({'nome': 'Páscoa', 'inicio': '2027-03-27'}, por: 'x');
      expect(bazar.slideTv(), isNull);
      await bazar.editarEdicao(longe['id'], {'inicio': '2026-12-12', 'fim': '2026-12-13', 'horario': '9h às 17h'}, por: 'x');
      expect(bazar.slideTv()?.titulo, 'Páscoa');
      expect(bazar.slideTv()?.texto, startsWith('12/12 a 13/12 · 9h às 17h'));
      await bazar.editarEdicao(longe['id'], {'mostrarNaTv': false}, por: 'x');
      expect(bazar.slideTv(), isNull);
      await bazar.editarEdicao(longe['id'], {'mostrarNaTv': true, 'estado': 'aberta'}, por: 'x');
      expect(bazar.slideTv()?.texto, startsWith('Acontecendo agora'));
    });

    test('turnos: validados, ordenados por dia e hora, com id estável', () async {
      final e = await bazar.criarEdicao({'nome': 'Natal', 'inicio': '2026-12-05', 'fim': '2026-12-06'}, por: 'x');
      final salvo = await bazar.salvarTurnos(e['id'], {'turnos': [
        {'dia': '2026-12-06', 'inicio': '09:00', 'fim': '13:00', 'funcao': 'Caixa', 'pessoas': ['Ana']},
        {'id': 'fixo', 'dia': '2026-12-05', 'inicio': '08:00', 'fim': '13:00', 'funcao': 'Caixa', 'pessoas': [' Marta ', 'Joel']},
      ]}, por: 'x');
      final turnos = salvo['turnos'] as List;
      expect(turnos.map((t) => t['dia']), ['2026-12-05', '2026-12-06']);
      expect(turnos.first['id'], 'fixo');
      expect(turnos.first['pessoas'], ['Marta', 'Joel']);
      for (final ruim in [
        {'dia': '2026-12-05', 'inicio': '13:00', 'fim': '08:00', 'funcao': 'Caixa', 'pessoas': []},
        {'dia': '2026-12-05', 'inicio': '8h', 'fim': '13:00', 'funcao': 'Caixa', 'pessoas': []},
        {'dia': '2026-12-05', 'inicio': '08:00', 'fim': '13:00', 'funcao': '', 'pessoas': []},
        {'dia': '2026-12-05', 'inicio': '08:00', 'fim': '13:00', 'funcao': 'Caixa', 'pessoas': ['']},
      ]) {
        expect(() => bazar.salvarTurnos(e['id'], {'turnos': [ruim]}, por: 'x'), throwsFormatException, reason: '$ruim');
      }
    });
  });

  group('resumo da edição', () {
    test('sem edição: só estoque e avisos gerais, sem vendas', () async {
      await produto(quantidade: 2);
      final r = bazar.resumo(comValores: true);
      expect(r['edicao'], isNull);
      expect(r['vendasHoje'], isNull);
      expect((r['estoque'] as Map)['pecas'], 2);
      expect((r['atencao'] as List).map((a) => a['tipo']), containsAll(['estoque', 'etiquetas']));
    });

    test('vendas de hoje, por hora, equipe do turno e avisos do que falta', () async {
      final e = await bazar.criarEdicao({'nome': 'Natal', 'inicio': '2026-11-29', 'fim': '2026-11-30', 'estado': 'aberta'}, por: 'x');
      expect((bazar.resumo(comValores: true)['atencao'] as List).map((a) => a['tipo']), contains('caixa'));
      final caixa = await bazar.abrirCaixa({'nome': 'Caixa 1'}, por: 'Marta');
      final doacao = await bazar.criarDoacao({'doador': 'Família Rocha', 'data': '2026-11-28', 'telefone': '11 99999-0000'}, por: 'x');
      final bolo = await bazar.criarItem({'nome': 'Bolo de pote', 'categoria': 'Comidas', 'tipo': 'quantidade', 'precoCentavos': 800,
        'quantidade': 4, 'doacaoId': doacao['id']}, por: 'x');
      final casaco = await peca();
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'itens': [{'itemId': bolo['id'], 'quantidade': 2}]}, por: 'Rute');
      final cancelada = await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'itens': [{'itemId': casaco['id']}]}, por: 'Rute');
      await bazar.cancelarVenda(cancelada['id'], {'motivo': 'erro'}, por: 'Marta');
      await bazar.salvarTurnos(e['id'], {'turnos': [
        {'dia': '2026-11-29', 'inicio': '08:00', 'fim': '13:00', 'funcao': 'Caixa', 'pessoas': ['Rute']},
        {'dia': '2026-11-30', 'inicio': '08:00', 'fim': '13:00', 'funcao': 'Triagem', 'pessoas': []},
      ]}, por: 'x');
      await bazar.criarPromocao(e['id'], {'nome': 'Roupas a R\$ 5', 'categoria': 'Roupas', 'tipo': 'precoFixo', 'valor': 500,
        'inicio': '2026-11-30T14:00', 'fim': '2026-11-30T18:00'}, por: 'x');

      final r = bazar.resumo(comValores: true);
      expect((r['edicao'] as Map)['nome'], 'Natal');
      final v = r['vendasHoje'] as Map;
      expect((v['totalCentavos'], v['vendas'], v['pecas'], v['ticketMedioCentavos']), (1600, 1, 2, 1600));
      expect(v['porHora'], [{'hora': 10, 'quantidade': 1, 'totalCentavos': 1600}]);
      expect((v['caixasAbertos'] as List).single['nome'], 'Caixa 1');
      final equipe = (r['equipeHoje'] as List).single as Map;
      expect((equipe['funcao'], equipe['agora'], equipe['vendas']), ('Caixa', true, 1));
      expect(r['doacoes'], {'quantidade': 1, 'itens': 1});
      final textos = (r['atencao'] as List).map((a) => a['texto']).toList();
      expect(textos, contains('Bolo de pote está acabando (2 restantes)'));
      expect(textos, contains('Amanhã, 08:00–13:00: ninguém em Triagem'));
      expect(textos, contains('"Roupas a R\$ 5" começa em 30/11 às 14:00'));
      expect(textos, contains('1 doação espera o agradecimento'));
      expect(textos.any((t) => t.contains('caixa aberto')), isFalse);
      expect((r['atencao'] as List).first['nivel'], 'alerta');

      // Voluntário sem caixa nem relatórios não vê dinheiro.
      expect(bazar.resumo(comValores: false)['vendasHoje'], isNull);

      // Doações: quanto já foi vendido das peças, sem contar venda cancelada.
      final d = (bazar.listar()['doacoes'] as List).single as Map;
      expect((d['pecasVendidas'], d['vendidoCentavos']), (2, 1600));
    });
  });

  test('PIX com valor: campo 54 no lugar certo e CRC válido; sem valor continua igual', () {
    final semValor = payloadPix(chave: 'igreja@exemplo.com', nome: 'Igreja', cidade: 'Sao Paulo');
    expect(semValor, isNot(contains('5405')));
    final comValor = payloadPix(chave: 'igreja@exemplo.com', nome: 'Igreja', cidade: 'Sao Paulo', valorCentavos: 4150, txid: 'BAZAR');
    expect(comValor, contains('5303986540541.505802BR'));
    expect(comValor, contains('62090505BAZAR'));
    expect(comValor.substring(comValor.length - 4), crc16Pix(comValor.substring(0, comValor.length - 4)));
    expect(payloadPix(chave: 'k', nome: 'n', cidade: 'c', valorCentavos: 5), contains('54040.05'));
    expect(() => payloadPix(chave: 'k', nome: 'n', cidade: 'c', valorCentavos: 0), throwsArgumentError);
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

  group('venda só com valor, vales e prestação de contas', () {
    late Map<String, dynamic> edicao;
    late Map<String, dynamic> caixa;
    setUp(() async {
      edicao = await bazar.criarEdicao({'nome': 'Natal', 'inicio': '2026-12-05', 'estado': 'aberta',
        'assinaturas': {'pastor1': 'Pr. Paulo', 'lider1': 'Marta'}}, por: 'x');
      caixa = await bazar.abrirCaixa({'nome': 'Caixa 1', 'trocoCentavos': 10000}, por: 'Marta');
    });

    test('edição guarda 10% do faturamento como padrão e valida a base', () async {
      expect(edicao['partePercentual'], 10);
      expect(edicao['parteBase'], 'faturamento');
      expect(edicao['assinaturas'], {'pastor1': 'Pr. Paulo', 'pastor2': '', 'lider1': 'Marta', 'lider2': ''});
      expect(() => bazar.editarEdicao(edicao['id'], {'parteBase': 'bruto'}, por: 'x'), throwsFormatException);
      expect(() => bazar.editarEdicao(edicao['id'], {'partePercentual': 101}, por: 'x'), throwsFormatException);
    });

    test('venda só com valor não mexe no estoque e entra no caixa', () async {
      final bolo = await produto(quantidade: 5);
      final v = await bazar.vender({'caixaId': caixa['id'], 'forma': 'dinheiro', 'avulsa': true, 'valorCentavos': 1500,
        'descricao': 'Sacola de roupas', 'recebidoCentavos': 2000}, por: 'Rute');
      expect(v['avulsa'], true);
      expect(v['itens'], isEmpty);
      expect(v['trocoCentavos'], 500);
      expect(bazar.item(bolo['id'])['quantidade'], 5);
      final r = bazar.resumoCaixa(bazar.caixa(caixa['id']));
      expect(r['semEtiquetaCentavos'], 1500);
      expect(r['dinheiroEsperadoCentavos'], 11500);
      expect(() => bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'avulsa': true, 'valorCentavos': 0}, por: 'Rute'),
          throwsFormatException);
      await bazar.cancelarVenda(v['id'], {'motivo': 'digitou errado'}, por: 'Marta');
      expect(bazar.resumoCaixa(bazar.caixa(caixa['id']))['semEtiquetaCentavos'], 0);
      expect(bazar.relatorioCsv(edicao['id']), contains('Sacola de roupas'));
    });

    test('vale sai da gaveta, não passa do que há e pode ser anulado com motivo', () async {
      final vale = await bazar.registrarVale(caixa['id'], {'valorCentavos': 4500, 'categoria': 'gas',
        'descricao': 'Botijão da cozinha', 'recebidoPor': 'Marcos'}, por: 'Marta');
      expect(vale['numero'], 1);
      expect(bazar.resumoCaixa(bazar.caixa(caixa['id']))['dinheiroEsperadoCentavos'], 5500);
      expect(() => bazar.registrarVale(caixa['id'], {'valorCentavos': 6000, 'categoria': 'gas', 'descricao': 'x', 'recebidoPor': 'y'},
          por: 'Marta'), throwsStateError);
      expect(() => bazar.registrarVale(caixa['id'], {'valorCentavos': 100, 'categoria': 'gas', 'descricao': 'x'}, por: 'Marta'),
          throwsFormatException);
      await bazar.anularVale(caixa['id'], vale['id'], {'motivo': 'valor errado'}, por: 'Marta');
      expect(bazar.resumoCaixa(bazar.caixa(caixa['id']))['dinheiroEsperadoCentavos'], 10000);
      expect(() => bazar.anularVale(caixa['id'], vale['id'], {'motivo': 'de novo'}, por: 'Marta'), throwsStateError);
      expect(await bazar.definirComprovante(caixa['id'], vale['id'], 'a.jpg'), isNull);
      expect(await bazar.definirComprovante(caixa['id'], vale['id'], 'b.jpg'), 'a.jpg');
    });

    test('prestação soma vendas por forma, desconta vales e separa a parte do Bazar', () async {
      final casaco = await peca(preco: 8000);
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'dinheiro', 'itens': [{'itemId': casaco['id']}]}, por: 'Rute');
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'avulsa': true, 'valorCentavos': 2000}, por: 'Rute');
      await bazar.registrarVale(caixa['id'], {'valorCentavos': 3000, 'categoria': 'gas', 'descricao': 'Gás', 'recebidoPor': 'Marcos'},
          por: 'Marta');
      await bazar.movimentarCaixa(caixa['id'], {'tipo': 'sangria', 'valorCentavos': 4000}, por: 'Marta');
      // Gaveta: 100 + 80 - 30 - 40 = 110; contam 109.
      await bazar.fecharCaixa(caixa['id'], {'contagem': {'10000': 1, '500': 1, '200': 2}}, por: 'Marta');
      final p = bazar.prestacaoContas(edicao['id']);
      expect(p['vendidoCentavos'], 10000);
      expect(p['semEtiqueta'], {'vendas': 1, 'totalCentavos': 2000});
      expect(p['valesCentavos'], 3000);
      expect(p['liquidoCentavos'], 7000);
      expect(p['parte']['valorCentavos'], 1000);
      expect(p['repasseIgrejaCentavos'], 6000);
      expect(p['dinheiro']['esperadoCentavos'], 11000);
      expect(p['dinheiro']['contadoCentavos'], 10900);
      expect(p['dinheiro']['diferencaCentavos'], -100);
      expect(p['destino']['apuradoCentavos'], 4000 + 10900 - 10000);
      expect(p['destino']['parteBazarCentavos'], 1000);
      expect(p['destino']['tesoureiroCentavos'], 3900);
      expect(p['destino']['trocoCentavos'], 10000);
      expect(p['destino']['trocoFaltaCentavos'], 0);
      expect(p['caixasAbertos'], isEmpty);
      expect(p['assinaturas']['pastor1'], 'Pr. Paulo');

      await bazar.editarEdicao(edicao['id'], {'parteBase': 'lucro', 'partePercentual': 20}, por: 'x');
      expect(bazar.prestacaoContas(edicao['id'])['parte']['valorCentavos'], 1400);
      final pdf = await gerarPrestacaoBazarPdf(bazar.prestacaoContas(edicao['id']), igreja: 'Igreja Teste');
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });

    test('vales maiores que as vendas em dinheiro: o troco que faltou aparece e a parte vai por transferência', () async {
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'dinheiro', 'avulsa': true, 'valorCentavos': 1000}, por: 'Rute');
      await bazar.registrarVale(caixa['id'], {'valorCentavos': 5000, 'categoria': 'gas', 'descricao': 'Gás', 'recebidoPor': 'M'}, por: 'Marta');
      await bazar.fecharCaixa(caixa['id'], {'contagem': {'5000': 1, '1000': 1}}, por: 'Marta');
      final d = bazar.prestacaoContas(edicao['id'])['destino'];
      expect(d['trocoCentavos'], 6000);
      expect(d['trocoFaltaCentavos'], 4000);
      expect(d['apuradoCentavos'], 0);
      expect(d['parteFaltaCentavos'], 100);
    });

    test('caixa do Bazar acumula a parte das edições e aceita gastos até o saldo', () async {
      await bazar.vender({'caixaId': caixa['id'], 'forma': 'pix', 'avulsa': true, 'valorCentavos': 50000}, por: 'Rute');
      expect(bazar.fundo()['saldoCentavos'], 5000);
      await bazar.lancarFundo({'tipo': 'entrada', 'valorCentavos': 1000, 'descricao': 'Saldo anterior', 'data': '2026-11-01'}, por: 'Marta');
      final gasto = await bazar.lancarFundo({'tipo': 'gasto', 'valorCentavos': 4000, 'descricao': 'Araras'}, por: 'Marta');
      expect(bazar.fundo()['saldoCentavos'], 2000);
      expect(() => bazar.lancarFundo({'tipo': 'gasto', 'valorCentavos': 2500, 'descricao': 'Cabides'}, por: 'Marta'), throwsStateError);
      await bazar.anularLancamentoFundo(gasto['id'], {'motivo': 'lançado duas vezes'}, por: 'Marta');
      expect(bazar.fundo()['saldoCentavos'], 6000);
      expect((bazar.fundo()['partes'] as List).single['parcial'], true);
    });
  });

  group('edição simplificada', () {
    Future<Map<String, dynamic>> simples({int troco = 10000}) => bazar.criarEdicao(
        {'nome': 'Páscoa', 'inicio': '2026-11-28', 'fim': '2026-11-30', 'modo': 'simples', 'trocoCentavos': troco}, por: 'Marta');
    Map<String, dynamic> caixaDe(Map<String, dynamic> e) =>
        store.listar(Bazar.colCaixas).firstWhere((c) => c['edicaoId'] == e['id']);

    test('nasce aberta, com o Caixa 1 aberto, fora do site e da TV; só uma aberta por vez', () async {
      final e = await simples();
      expect(e['modo'], 'simples');
      expect(e['estado'], 'aberta');
      expect(e['mostrarNoSite'], false);
      expect(e['mostrarNaTv'], false);
      final c = caixaDe(e);
      expect(c['nome'], 'Caixa 1');
      expect(c['estado'], 'aberto');
      expect(c['trocoCentavos'], 10000);
      expect(bazar.vitrine(), isNull);
      expect(() => simples(), throwsStateError);
      expect(() => bazar.criarEdicao({'nome': 'X', 'inicio': '2026-11-28', 'modo': 'enorme'}, por: 'x'), throwsFormatException);
    });

    test('edição sem modo (antiga) é completa e não ganha caixa', () async {
      await store.salvar(Bazar.colEdicoes, {'id': 'velha', 'nome': 'Velha', 'inicio': '2026-01-01', 'fim': '2026-01-01', 'estado': 'encerrada'});
      final completa = await bazar.criarEdicao({'nome': 'Nova', 'inicio': '2026-12-05'}, por: 'x');
      expect(completa['modo'], 'completo');
      expect(completa['estado'], 'planejada');
      expect(store.listar(Bazar.colCaixas), isEmpty);
      expect((bazar.listar()['edicoes'] as List).map((e) => e['modo']), everyElement('completo'));
    });

    test('lança os totais do dia: uma venda só valor por forma, sem mexer no estoque', () async {
      final e = await simples();
      final c = caixaDe(e);
      final bolo = await produto(quantidade: 5);
      final l = await bazar.lancarTotais(c['id'], {'dia': '2026-11-28', 'dinheiro': 42000, 'pix': 18000, 'cartao': 0, 'observacao': 'Sexta'}, por: 'Marta');
      expect(l['totalCentavos'], 60000);
      expect(l['porForma'], {'dinheiro': 42000, 'pix': 18000, 'cartao': 0});
      expect(l['observacao'], 'Sexta');
      final vendas = store.listar(Bazar.colVendas);
      expect(vendas, hasLength(2));
      expect(vendas.every((v) => v['avulsa'] == true && (v['itens'] as List).isEmpty && v['lancamentoId'] == l['id']), isTrue);
      expect(vendas.map((v) => v['numero']).toList()..sort(), [1, 2]);
      expect(bazar.item(bolo['id'])['quantidade'], 5);
      final r = bazar.resumoCaixa(bazar.caixa(c['id']));
      expect(r['totalCentavos'], 60000);
      expect(r['dinheiroEsperadoCentavos'], 52000);
      expect(bazar.lancamentos(c['id']), hasLength(1));
    });

    test('recusa valores inválidos, dia fora da edição e edição completa', () async {
      final e = await simples();
      final c = caixaDe(e);
      Future<void> lanca(Map<String, dynamic> m) => bazar.lancarTotais(c['id'], {'dia': '2026-11-29', ...m}, por: 'x');
      expect(() => lanca({}), throwsFormatException);
      expect(() => lanca({'dinheiro': 0, 'pix': 0}), throwsFormatException);
      expect(() => lanca({'dinheiro': 12.5}), throwsFormatException);
      expect(() => lanca({'pix': -100}), throwsFormatException);
      expect(() => lanca({'pix': '100'}), throwsFormatException);
      expect(() => bazar.lancarTotais(c['id'], {'dia': '2026-12-20', 'pix': 100}, por: 'x'), throwsFormatException);
      expect(() => bazar.lancarTotais(c['id'], {'pix': 100}, por: 'x'), throwsFormatException);
      expect(store.listar(Bazar.colVendas), isEmpty);
      await bazar.promoverParaCompleta(e['id'], por: 'x');
      expect(() => lanca({'pix': 100}), throwsStateError);
    });

    test('anular tira o lançamento das contas e fica no histórico com o motivo', () async {
      final e = await simples();
      final c = caixaDe(e);
      final a = await bazar.lancarTotais(c['id'], {'dia': '2026-11-28', 'dinheiro': 10000, 'cartao': 5000}, por: 'Marta');
      final b = await bazar.lancarTotais(c['id'], {'dia': '2026-11-29', 'pix': 7000}, por: 'Marta');
      expect(() => bazar.anularLancamento(c['id'], a['id'], {}, por: 'x'), throwsFormatException);
      final anulado = await bazar.anularLancamento(c['id'], a['id'], {'motivo': 'Valor digitado errado'}, por: 'Joel');
      expect(anulado['anulado'], true);
      expect(anulado['motivoAnulacao'], 'Valor digitado errado');
      expect(anulado['totalCentavos'], 0);
      expect(() => bazar.anularLancamento(c['id'], a['id'], {'motivo': 'de novo'}, por: 'x'), throwsStateError);
      expect(() => bazar.anularLancamento(c['id'], 'nao-existe', {'motivo': 'x'}, por: 'x'), throwsA(isA<NaoEncontrado>()));
      expect(bazar.resumoCaixa(bazar.caixa(c['id']))['totalCentavos'], 7000);
      final lista = bazar.lancamentos(c['id']);
      expect(lista.map((l) => l['id']), [a['id'], b['id']]);
      expect(lista.map((l) => l['anulado']), [true, false]);
    });

    test('fechar o caixa encerra a edição e trava os lançamentos; a situação não muda à mão', () async {
      final e = await simples();
      final c = caixaDe(e);
      expect(() => bazar.editarEdicao(e['id'], {'estado': 'encerrada'}, por: 'x'), throwsStateError);
      expect((await bazar.editarEdicao(e['id'], {'nome': 'Páscoa 2026'}, por: 'x'))['nome'], 'Páscoa 2026');
      await bazar.lancarTotais(c['id'], {'dia': '2026-11-28', 'dinheiro': 20000}, por: 'x');
      final fechado = await bazar.fecharCaixa(c['id'], {'contagem': {'20000': 1, '10000': 1}}, por: 'Marta');
      expect(fechado['fechamento']['esperadoCentavos'], 30000);
      expect(fechado['fechamento']['diferencaCentavos'], 0);
      expect(store.buscar(Bazar.colEdicoes, e['id'])!['estado'], 'encerrada');
      expect(() => bazar.lancarTotais(c['id'], {'dia': '2026-11-29', 'pix': 100}, por: 'x'), throwsStateError);
      expect(() => bazar.anularLancamento(c['id'], bazar.lancamentos(c['id']).first['id'] as String, {'motivo': 'x'}, por: 'x'), throwsStateError);
    });

    test('balanço: lançamentos contam como vendas, despesas e parte do Bazar saem como na edição completa', () async {
      final e = await simples(troco: 10000);
      final c = caixaDe(e);
      await bazar.lancarTotais(c['id'], {'dia': '2026-11-28', 'dinheiro': 42000, 'pix': 18000, 'cartao': 26000}, por: 'Marta');
      await bazar.lancarTotais(c['id'], {'dia': '2026-11-29', 'dinheiro': 61000, 'pix': 34000, 'cartao': 39000}, por: 'Marta');
      await bazar.registrarVale(c['id'], {'valorCentavos': 12000, 'categoria': 'gas', 'descricao': 'Botijão', 'recebidoPor': 'João'}, por: 'Marta');
      final p = bazar.prestacaoContas(e['id'] as String);
      expect(p['modo'], 'simples');
      expect(p['vendas'], 2);
      expect(p['vendidoCentavos'], 220000);
      expect(p['porForma']['dinheiro'], {'vendas': 2, 'totalCentavos': 103000});
      expect(p['valesCentavos'], 12000);
      expect(p['liquidoCentavos'], 208000);
      expect(p['parte']['valorCentavos'], 22000);
      expect(p['dinheiro']['esperadoCentavos'], 10000 + 103000 - 12000);
      final pdf = await gerarPrestacaoBazarPdf(p, igreja: 'Igreja');
      expect(pdf.length, greaterThan(1000));
    });

    test('passar para completa libera o resto, mantém os totais e não volta', () async {
      final e = await simples();
      final c = caixaDe(e);
      await bazar.lancarTotais(c['id'], {'dia': '2026-11-28', 'pix': 9000}, por: 'x');
      final completa = await bazar.promoverParaCompleta(e['id'] as String, por: 'Marta');
      expect(completa['modo'], 'completo');
      expect(completa['mostrarNoSite'], true);
      expect(completa['estado'], 'aberta');
      expect(bazar.resumoCaixa(bazar.caixa(c['id']))['totalCentavos'], 9000);
      expect(() => bazar.promoverParaCompleta(e['id'] as String, por: 'x'), throwsStateError);
      expect(() => bazar.promoverParaCompleta('nao-existe', por: 'x'), throwsA(isA<NaoEncontrado>()));
      expect((await bazar.editarEdicao(e['id'] as String, {'estado': 'encerrada'}, por: 'x'))['estado'], 'encerrada');
    });
  });

  test('excluir edição apaga caixas, vendas e vales e devolve as peças ao estoque', () async {
    final e = await bazar.criarEdicao({'nome': 'Teste', 'inicio': '2026-12-05', 'estado': 'aberta'}, por: 'x');
    final c = await bazar.abrirCaixa({'nome': 'Caixa 1', 'trocoCentavos': 10000}, por: 'x');
    final casaco = await peca();
    final bolo = await produto(quantidade: 5);
    await bazar.vender({'caixaId': c['id'], 'forma': 'pix', 'itens': [{'itemId': casaco['id']}, {'itemId': bolo['id'], 'quantidade': 2}]}, por: 'x');
    final cancelada = await bazar.vender({'caixaId': c['id'], 'forma': 'pix', 'itens': [{'itemId': bolo['id']}]}, por: 'x');
    await bazar.cancelarVenda(cancelada['id'], {'motivo': 'teste'}, por: 'x');
    await bazar.vender({'caixaId': c['id'], 'forma': 'dinheiro', 'avulsa': true, 'valorCentavos': 500}, por: 'x');
    final vale = await bazar.registrarVale(c['id'], {'valorCentavos': 100, 'categoria': 'gas', 'descricao': 'g', 'recebidoPor': 'm'}, por: 'x');
    await bazar.definirComprovante(c['id'], vale['id'], 'foto.jpg');

    expect(() => bazar.excluirEdicao(e['id'], confirmacao: 'teste'), throwsFormatException);
    final r = await bazar.excluirEdicao(e['id'], confirmacao: ' Teste ');
    expect(r['vendas'], 3);
    expect(r['caixas'], 1);
    expect(r['pecasDevolvidas'], 3);
    expect(r['comprovantes'], ['foto.jpg']);
    expect(store.buscar(Bazar.colEdicoes, e['id']), isNull);
    expect(store.listar(Bazar.colVendas), isEmpty);
    expect(store.listar(Bazar.colCaixas), isEmpty);
    expect(bazar.item(casaco['id'])['situacao'], 'disponivel');
    expect(bazar.item(casaco['id'])['quantidade'], 1);
    expect(bazar.item(bolo['id'])['quantidade'], 5);
    expect((bazar.item(bolo['id'])['movimentos'] as List).where((m) => m['vendaId'] != null), isEmpty);
    expect(bazar.fundo()['saldoCentavos'], 0);
  });
}
