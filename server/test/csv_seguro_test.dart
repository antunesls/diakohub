import 'package:diako_server/csv.dart';
import 'package:test/test.dart';

void main() {
  test('texto perigoso é neutralizado inclusive após espaços e controles', () {
    for (final prefixo in [
      '',
      '  ',
      '\t',
      '\r',
      '\n ',
      '\u0000',
      '\u0001',
      '\u007f'
    ]) {
      for (final texto in ['=1+1', '+SUM(1)', '-1+2', '@SOMA(1)']) {
        expect(
            celulaCsv('$prefixo$texto', sempreAspas: true), startsWith('"\''));
      }
    }
  });
  test('negativo é número apenas quando tipado ou em coluna numérica válida',
      () {
    expect(celulaCsv(-12.5), '-12.5');
    expect(celulaCsv('-12,50', numerico: true), '-12,50');
    expect(celulaCsv('-1+2', numerico: true), "'-1+2");
    expect(celulaCsv('-12,50'), "'-12,50");
    expect(celulaCsv('00123'), '00123');
  });
  test('aspas, separadores e quebras continuam escapados', () {
    expect(celulaCsv('Olá; "Ana"\r\nLinha'), '"Olá; ""Ana""\r\nLinha"');
    expect(celulaCsv(null), '');
  });
}
