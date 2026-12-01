import 'dart:convert';

import 'package:diako_core/diako_core.dart';
import 'package:diako_server/membros_pdf.dart';
import 'package:test/test.dart';
import 'apoio/pdf_texto.dart';

void main() {
  final emissao = DateTime.utc(2026, 12, 1, 15, 30);
  test(
      'data de nascimento completa e CPF não perdem informação na impressão oficial',
      () async {
    final membro = Membro.fromJson({
      'id': 'a',
      'nome': 'Ana',
      'dia': 18,
      'mes': 11,
      'ano': 1990,
      'cpf': '52998224725'
    });
    final lista = textoPdf(await gerarRelatorioMembrosPdf([membro],
        igreja: 'Igreja', filtros: 'Todos', emissao: emissao));
    final termo = textoPdf(await gerarTermoMembroPdf(membro,
        igreja: 'Igreja',
        texto: 'Texto aprovado.',
        versao: 1,
        emissao: emissao));
    expect(lista, contains('18/11/1990'));
    expect(lista, isNot(contains('52998224725')));
    expect(termo, contains('18/11/1990'));
    expect(termo, contains('529.982.247-25'));
  });
  test('listagem vazia e multipágina preservam o formato oficial', () async {
    for (final quantidade in [0, 180]) {
      final dados = [
        for (var i = 0; i < quantidade; i++)
          Membro.fromJson({
            'id': '$i',
            'nome': 'Ana Conceição da Silva $i',
            'status': 'membro',
            'dia': 18,
            'mes': 11,
            'ano': 1990,
            'email': 'ana$i@example.test',
            'ministerios': ['Recepção', 'Louvor'],
            'cidade': 'São Paulo',
            'estado': 'SP',
          })
      ];
      final bytes = await gerarRelatorioMembrosPdf(dados,
          igreja: 'Igreja Teste',
          filtros: 'Todos os registros autorizados',
          emissao: emissao);
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      final paginas =
          RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length;
      expect(paginas, quantidade == 0 ? 1 : greaterThan(1));
    }
  });
  test('termo com texto longo e responsável gera mais de uma página sem corte',
      () async {
    final membro = Membro.fromJson(
        {'id': 'a', 'nome': 'Ana Conceição', 'dia': 1, 'mes': 12, 'ano': 2015});
    final texto = List.filled(100,
            'Texto aprovado da autorização. O conteúdo e as quebras são preservados.')
        .join('\n');
    final bytes = await gerarTermoMembroPdf(membro,
        igreja: 'Igreja Teste', texto: texto, versao: 4, emissao: emissao);
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length,
        greaterThan(1));
  });
}
