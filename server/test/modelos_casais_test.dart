import 'dart:io';

import 'package:diako_server/auth.dart';
import 'package:diako_server/casais_ministerio.dart';
import 'package:diako_server/email_casais.dart';
import 'package:diako_server/modelos_casais.dart';
import 'package:diako_server/permissoes.dart';
import 'package:diako_server/store.dart';
import 'package:test/test.dart';

void main() {
  final casal = {
    'nome': 'Ana',
    'conjugeNome': 'Bruno',
    'anos': 10,
    'dataAniversario': '2026-11-18'
  };

  test('preenche os campos e deixa os desconhecidos como estão', () {
    expect(
        preencherModeloCasais(
            '{nomes} · {tempo} · {anos} · {data} · {igreja} · {nome}', casal,
            igreja: 'Igreja X'),
        'Ana e Bruno · 10 anos de casamento · 10 · 18/11/2026 · Igreja X · {nome}');
    expect(
        preencherModeloCasais('{tempo}', {...casal, 'anos': 1}, igreja: ''),
        '1 ano de casamento');
  });

  test('aponta campos desconhecidos sem repetir', () {
    expect(camposDesconhecidosCasais('{nomes} {nome} {nome} {Data}'),
        ['{nome}', '{Data}']);
    expect(camposDesconhecidosCasais(modeloCasaisWhatsappPadrao), isEmpty);
    expect(camposDesconhecidosCasais(modeloCasaisEmailPadrao), isEmpty);
  });

  test('e-mail sem texto editado usa o modelo, com o nome da igreja', () {
    final original =
        montarEmailCasais(casal, destinatario: 'a@b.test', igreja: 'Igreja X');
    expect(original.texto, contains('Ana e Bruno'));
    expect(original.texto, endsWith('Ministério de Casais e Família\nIgreja X'));
    final editado = montarEmailCasais(casal,
        destinatario: 'a@b.test', igreja: 'Igreja X', modelo: 'Parabéns, {nomes}!');
    expect(editado.texto, 'Parabéns, Ana e Bruno!');
  });

  group('ministério', () {
    late Directory pasta;
    late Store store;
    final lider = Conta(
        id: 'l', nome: 'Líder', login: 'lider', perfil: Perfil.liderCasais);
    setUp(() async {
      pasta = await Directory.systemTemp.createTemp('diako_modelos_casais_');
      store = Store(pasta.path);
      await store.carregar();
      await store.salvarVarios('membros', [
        {
          'id': 'a',
          'nome': 'Ana',
          'status': 'membro',
          'conjugeId': 'b',
          'dataCasamento': '2016-11-18',
          'email': 'ana@example.test',
          'consentimentoEm': '2026-01-01'
        },
        {
          'id': 'b',
          'nome': 'Bruno',
          'status': 'membro',
          'conjugeId': 'a',
          'dataCasamento': '2016-11-18'
        },
      ]);
    });
    tearDown(() async {
      await store.fechar();
      await pasta.delete(recursive: true);
    });

    test('consulta entrega os modelos e a prévia sem texto usa o de e-mail',
        () {
      final m = MinisterioCasais(store,
          agora: () => DateTime(2026, 11, 18, 12),
          igreja: () => 'Igreja X',
          modelos: () => (whatsapp: 'Zap {nomes}', email: 'Mail {nomes}'));
      final r = m.consultar(mes: 11, ano: 2026, conta: lider);
      expect(r['modelos'], {'whatsapp': 'Zap {nomes}', 'email': 'Mail {nomes}'});
      expect(r['igreja'], 'Igreja X');
      final previa = m.previaParabens({
        'membrosIds': ['a', 'b'],
        'dataCasamento': '2016-11-18',
        'ocorrencia': '2026-11-18',
        'destinatarioMembroId': 'a'
      }, conta: lider);
      expect(previa['texto'], 'Mail Ana e Bruno');
    });
  });
}
