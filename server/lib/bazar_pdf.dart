import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'escala_pdf.dart' show textoLatin1;

/// Uma etiqueta já pronta para imprimir.
class EtiquetaBazar {
  const EtiquetaBazar({required this.codigo, required this.nome, required this.precoCentavos});
  final String codigo;
  final String nome;
  final int precoCentavos;
}

/// "R$ 1.234,50" sem depender de intl.
String reais(int centavos) {
  final negativo = centavos < 0;
  final c = centavos.abs();
  final inteiro = (c ~/ 100).toString();
  final milhar = StringBuffer();
  for (var i = 0; i < inteiro.length; i++) {
    if (i > 0 && (inteiro.length - i) % 3 == 0) milhar.write('.');
    milhar.write(inteiro[i]);
  }
  return '${negativo ? '-' : ''}R\$ $milhar,${(c % 100).toString().padLeft(2, '0')}';
}

const colunasEtiqueta = 3;
const linhasEtiqueta = 8;

final _verdeEscuro = PdfColor.fromHex('#16443f');
final _cinza = PdfColor.fromHex('#5f5c55');
final _corte = PdfColor.fromHex('#bdb8ab');

/// Folha A4 comum com 24 etiquetas (3 × 8) e linhas de corte tracejadas. O QR leva
/// só o código do item; o preço impresso é o cadastrado (promoções entram no caixa).
Future<Uint8List> gerarEtiquetasPdf(List<EtiquetaBazar> etiquetas, {String rodape = ''}) async {
  if (etiquetas.isEmpty) throw ArgumentError('Nenhuma etiqueta para imprimir.');
  final doc = pw.Document(title: 'Etiquetas do Bazar', author: 'DiakoHub');
  const margem = 10 * PdfPageFormat.mm;
  final formato = PdfPageFormat.a4.copyWith(marginLeft: margem, marginRight: margem, marginTop: margem, marginBottom: margem);
  final largura = formato.availableWidth / colunasEtiqueta;
  final altura = formato.availableHeight / linhasEtiqueta;
  final textoRodape = textoLatin1(rodape);
  const porPagina = colunasEtiqueta * linhasEtiqueta;

  for (var inicio = 0; inicio < etiquetas.length; inicio += porPagina) {
    final pagina = etiquetas.sublist(inicio, (inicio + porPagina).clamp(0, etiquetas.length));
    doc.addPage(pw.Page(
      pageFormat: formato,
      build: (_) => pw.Wrap(children: [
        for (final e in pagina)
          pw.Container(
            width: largura,
            height: altura,
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: _corte, width: .5, style: pw.BorderStyle.dashed)),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
              pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: e.codigo, drawText: false, width: altura - 14, height: altura - 14),
              pw.SizedBox(width: 6),
              pw.Expanded(child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  pw.Text(textoLatin1(e.nome), maxLines: 2, overflow: pw.TextOverflow.clip,
                      style: const pw.TextStyle(fontSize: 8, lineSpacing: 1)),
                  pw.SizedBox(height: 3),
                  pw.Text(reais(e.precoCentavos),
                      style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _verdeEscuro)),
                  pw.SizedBox(height: 2),
                  pw.Text(e.codigo, style: pw.TextStyle(fontSize: 8, font: pw.Font.courierBold(), color: _cinza)),
                  if (textoRodape.isNotEmpty)
                    pw.Text(textoRodape, maxLines: 1, overflow: pw.TextOverflow.clip,
                        style: pw.TextStyle(fontSize: 6, color: _cinza)),
                ],
              )),
            ]),
          ),
      ]),
    ));
  }
  return doc.save();
}
