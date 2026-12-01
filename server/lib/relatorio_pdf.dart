import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

final verdeRelatorio = PdfColor.fromHex('1f5f5b');
final verdeEscuroRelatorio = PdfColor.fromHex('16443f');
final fundoRelatorio = PdfColor.fromHex('dceae7');
final textoRelatorio = PdfColor.fromHex('2e2d2a');
final secundarioRelatorio = PdfColor.fromHex('5f5c55');
final linhaRelatorio = PdfColor.fromHex('e4e0d6');

/// Compatibilidade das fontes padrão offline: preserva Latin-1 e normaliza
/// pontuação Unicode sem depender de rede ou de fontes da máquina.
String textoLatin1(String texto) {
  final saida = StringBuffer();
  for (final rune in texto.runes) {
    if (rune <= 0xFF) {
      saida.writeCharCode(rune);
    } else {
      saida.write(switch (rune) {
        0x2010 ||
        0x2011 ||
        0x2012 ||
        0x2013 ||
        0x2014 ||
        0x2015 ||
        0x2212 =>
          '-',
        0x2018 || 0x2019 || 0x201A || 0x201B => "'",
        0x201C || 0x201D || 0x201E || 0x201F => '"',
        0x2026 => '...',
        _ => '?',
      });
    }
  }
  return saida.toString();
}

/// Moldura de relatórios operacionais. Captura um único instante em UTC; não
/// presume um fuso da instalação. Certificados e etiquetas não usam a moldura.
class MolduraRelatorioPdf {
  MolduraRelatorioPdf({
    required String igreja,
    required String titulo,
    String referencia = '',
    String filtros = 'Todos os registros autorizados',
    DateTime? emissao,
    Uint8List? logo,
    this.sigiloso = false,
  })  : igreja = textoLatin1(igreja),
        titulo = textoLatin1(titulo),
        referencia = textoLatin1(referencia),
        filtros = textoLatin1(filtros),
        emissao = (emissao ?? DateTime.now()).toUtc(),
        _logo = logo == null ? null : pw.MemoryImage(logo);

  final String igreja, titulo, referencia, filtros;
  final DateTime emissao;
  final bool sigiloso;
  final pw.MemoryImage? _logo;

  String get emissaoFormatada {
    String dois(int valor) => valor.toString().padLeft(2, '0');
    return '${dois(emissao.day)}/${dois(emissao.month)}/${emissao.year.toString().padLeft(4, '0')} '
        '${dois(emissao.hour)}:${dois(emissao.minute)} UTC';
  }

  pw.Widget cabecalho(pw.Context ctx) {
    if (ctx.pageNumber != 1) {
      return pw
          .Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(
            [igreja, titulo, if (referencia.isNotEmpty) referencia].join(' · '),
            style: pw.TextStyle(fontSize: 9, color: secundarioRelatorio)),
        pw.Divider(color: linhaRelatorio, thickness: .6, height: 12),
      ]);
    }
    return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(children: [
            if (_logo != null) ...[
              pw.Image(_logo, width: 50, height: 50, fit: pw.BoxFit.contain),
              pw.SizedBox(width: 12),
            ],
            pw.Expanded(
                child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                  pw.Text(igreja,
                      style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                          color: verdeRelatorio)),
                  pw.Text(titulo,
                      style: pw.TextStyle(
                          font: pw.Font.timesBold(),
                          fontSize: 22,
                          color: verdeEscuroRelatorio)),
                  if (referencia.isNotEmpty)
                    pw.Text(referencia,
                        style: pw.TextStyle(
                            fontSize: 10, color: secundarioRelatorio)),
                ])),
          ]),
          pw.Divider(color: verdeRelatorio, thickness: 1.3, height: 14),
          pw.Text('Filtros: $filtros',
              style: pw.TextStyle(fontSize: 9, color: textoRelatorio)),
          pw.Text('Emitido em: $emissaoFormatada',
              style: pw.TextStyle(fontSize: 9, color: secundarioRelatorio)),
          pw.SizedBox(height: 12),
        ]);
  }

  pw.Widget rodape(pw.Context ctx) => pw.Column(children: [
        pw.Divider(color: linhaRelatorio, thickness: .6, height: 12),
        pw.Row(children: [
          pw.Expanded(
              child: pw.Text(
                  '$igreja · DiakoHub · ${sigiloso ? 'Documento sigiloso' : 'Uso interno'}',
                  style:
                      pw.TextStyle(fontSize: 8, color: secundarioRelatorio))),
          pw.SizedBox(width: 10),
          pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}',
              style: pw.TextStyle(fontSize: 8, color: secundarioRelatorio)),
        ]),
      ]);
}
