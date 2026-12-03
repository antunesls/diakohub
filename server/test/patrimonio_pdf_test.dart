import 'dart:convert';

import 'package:diako_server/patrimonio_pdf.dart';
import 'package:test/test.dart';

void main() {
  final bem = {
    'id': 'bem1',
    'codigo': 'PAT-0001',
    'nome': 'Mesa dobrável',
    'ministerioId': 'igreja',
    'ministerioNome': 'Igreja / Uso geral',
    'categoria': 'Móveis',
    'localAtual': 'Depósito',
    'estado': 'disponivel',
    'valorCentavos': 25000
  };

  test('etiquetas e relatório geram PDF dos bens autorizados fornecidos',
      () async {
    for (final bytes in [
      await gerarEtiquetasPatrimonio([bem], urlBase: 'https://igreja.test'),
      await gerarRelatorioPatrimonio([bem], igreja: 'Igreja Teste')
    ]) {
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      expect(bytes.length, greaterThan(500));
    }
    await expectLater(
        gerarEtiquetasPatrimonio([], urlBase: 'https://igreja.test'),
        throwsFormatException);
  });

  test('CSV preserva acentos e neutraliza fórmulas em todos os campos', () {
    final csv = patrimonioCsv([
      {
        ...bem,
        'nome': '=HYPERLINK("https://externo")',
        'localAtual': ' @SOMA(1;2)'
      }
    ]);
    expect(csv, startsWith('\uFEFF'));
    expect(csv, contains('"\'=HYPERLINK(""https://externo"")"'));
    expect(csv, contains('"\' @SOMA(1;2)"'));
    expect(csv, contains('Móveis'));
    expect(csv, contains('25000'));
  });
  test('CSV inclui as etiquetas antigas e neutraliza fórmulas', () {
    final csv = patrimonioCsv([
      {...bem, 'codigosAntigos': ['ETQ-1', '=1+1']}
    ]);
    expect(csv, contains('Etiquetas antigas'));
    expect(csv, contains('"ETQ-1; =1+1"'));
    final soFormula = patrimonioCsv([
      {...bem, 'codigosAntigos': ['=1+1']}
    ]);
    expect(soFormula, contains('"\'=1+1"'));
  });
  test('CSV do patrimônio neutraliza fórmulas após controles ASCII', () {
    for (final controle in ['\u0000', '\u0001', '\u007f']) {
      final csv = patrimonioCsv([
        {...bem, 'nome': '$controle=1+1'}
      ]);
      expect(csv, contains('"\'$controle=1+1"'));
    }
  });
}
