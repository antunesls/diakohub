import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'bazar_pdf.dart' show reais;
import 'escala_pdf.dart' show textoLatin1;

const _estados = {'disponivel': 'Disponível', 'emUso': 'Em uso', 'emprestado': 'Emprestado',
  'manutencao': 'Em manutenção', 'baixado': 'Baixado'};

/// Recebe somente bens já autorizados pelo serviço de patrimônio.
Future<Uint8List> gerarEtiquetasPatrimonio(List<Map<String, dynamic>> bens, {required String urlBase}) async {
  if (bens.isEmpty) throw const FormatException('Selecione ao menos um equipamento.');
  if (bens.length > 500) throw const FormatException('Imprima até 500 etiquetas por vez.');
  final doc = pw.Document(title: 'Etiquetas do Patrimônio', author: 'DiakoHub');
  for (var inicio = 0; inicio < bens.length; inicio += 24) {
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(24), build: (_) =>
      pw.Wrap(children: [for (final b in bens.skip(inicio).take(24))
        pw.Container(width: 180, height: 90, padding: const pw.EdgeInsets.all(7),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400, width: .5)),
          child: pw.Row(children: [
            pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), width: 60, height: 60,
              data: '$urlBase/painel?aba=patrimonio&bem=${Uri.encodeComponent(b['id'] as String)}'),
            pw.SizedBox(width: 6),
            pw.Expanded(child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(textoLatin1('${b['codigo']}'), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                pw.Text(textoLatin1('${b['nome']}'), maxLines: 2, style: const pw.TextStyle(fontSize: 9)),
                pw.Text('DiakoHub - Patrimonio', style: const pw.TextStyle(fontSize: 7)),
              ])),
          ])),
      ])));
  }
  return doc.save();
}

Future<Uint8List> gerarRelatorioPatrimonio(List<Map<String, dynamic>> bens, {required String igreja}) async {
  if (bens.length > 5000) throw const FormatException('Filtre o relatório para até 5.000 equipamentos.');
  final doc = pw.Document(title: 'Patrimônio dos Ministérios', author: 'DiakoHub');
  doc.addPage(pw.MultiPage(pageFormat: PdfPageFormat.a4, maxPages: 250, margin: const pw.EdgeInsets.all(30),
    build: (_) => [
      pw.Text(textoLatin1(igreja), style: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 8),
      pw.Text('Patrimonio dos Ministerios', style: pw.TextStyle(fontSize: 20, color: PdfColor.fromHex('#16443f'))),
      pw.Text('${bens.length} equipamento(s)', style: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 15),
      if (bens.isEmpty) pw.Text('Nenhum equipamento neste filtro.')
      else pw.TableHelper.fromTextArray(
        headers: ['Codigo', 'Equipamento', 'Qtd', 'Proprietario', 'Local', 'Situacao', 'Aquisicao'],
        data: [for (final b in bens) [
          b['codigo'], b['nome'], b['quantidade'] ?? 1, b['ministerioNome'] ?? b['ministerioId'], b['localAtual'], _estados[b['estado']] ?? b['estado'],
          b['valorCentavos'] == null ? '' : reais(b['valorCentavos'] as int),
        ].map((v) => textoLatin1('${v ?? ''}')).toList()],
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        cellStyle: const pw.TextStyle(fontSize: 8), cellPadding: const pw.EdgeInsets.all(4)),
    ]));
  return doc.save();
}

const _resultados = {'presente': 'Presente', 'faltante': 'Faltante', 'avariado': 'Avariado'};

/// Resultado de uma conferência para a liderança assinar.
Future<Uint8List> gerarConferenciaPatrimonio(Map<String, dynamic> c, {required String igreja}) async {
  final itens = (c['itens'] as List).cast<Map<String, dynamic>>();
  int conta(String r) => itens.where((i) => i['resultado'] == r).length;
  String data(Object? iso) {
    final s = '${iso ?? ''}';
    return s.length < 16 ? '' : '${s.substring(8, 10)}/${s.substring(5, 7)}/${s.substring(0, 4)} ${s.substring(11, 16)}';
  }
  final concluida = c['estado'] == 'concluida';
  final doc = pw.Document(title: 'Conferencia de patrimonio', author: 'DiakoHub');
  doc.addPage(pw.MultiPage(pageFormat: PdfPageFormat.a4, maxPages: 100, margin: const pw.EdgeInsets.all(30),
    build: (_) => [
      pw.Text(textoLatin1(igreja), style: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 8),
      pw.Text('Conferencia de patrimonio', style: pw.TextStyle(fontSize: 20, color: PdfColor.fromHex('#16443f'))),
      pw.Text(textoLatin1('${c['ministerioNome'] ?? c['ministerioId']} - ${(c['local'] as String? ?? '').isEmpty ? 'todos os locais' : c['local']}'),
        style: const pw.TextStyle(fontSize: 12)),
      pw.Text(textoLatin1('Aberta em ${data(c['criadoEm'])} por ${c['autorNome'] ?? ''}'
        '${concluida ? ' - concluida em ${data(c['concluidaEm'])}' : ' - ainda aberta'}'), style: const pw.TextStyle(fontSize: 9)),
      pw.SizedBox(height: 10),
      pw.Text(textoLatin1('${itens.length} equipamento(s): ${conta('presente')} presente(s), ${conta('avariado')} avariado(s), '
        '${conta('faltante')} faltante(s)${concluida ? '' : ', ${itens.where((i) => i['resultado'] == null).length} sem conferir'}.'),
        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 12),
      pw.TableHelper.fromTextArray(
        headers: ['Codigo', 'Equipamento', 'Qtd', 'Local', 'Resultado', 'Conferido por', 'Observacao'],
        data: [for (final i in itens) [
          i['codigo'], i['nome'], i['quantidade'] ?? 1, i['localAtual'], _resultados[i['resultado']] ?? 'Sem conferir',
          i['autorNome'] == null ? '' : '${i['autorNome']} ${data(i['conferidoEm'])}', i['observacao'],
        ].map((v) => textoLatin1('${v ?? ''}')).toList()],
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        cellStyle: const pw.TextStyle(fontSize: 8), cellPadding: const pw.EdgeInsets.all(4)),
      pw.SizedBox(height: 40),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceAround, children: [
        for (final papel in ['Responsavel pela conferencia', 'Lideranca do ministerio'])
          pw.Column(children: [
            pw.Container(width: 200, height: .6, color: PdfColors.grey700),
            pw.SizedBox(height: 4),
            pw.Text(papel, style: const pw.TextStyle(fontSize: 9)),
          ]),
      ]),
    ]));
  return doc.save();
}

String patrimonioCsv(List<Map<String, dynamic>> bens) {
  String celula(Object? v) {
    var s = '${v ?? ''}';
    if (RegExp(r'^\s*[=+@\-\t\r]').hasMatch(s)) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }
  return '\uFEFF${[
    ['Código', 'Equipamento', 'Quantidade', 'Categoria', 'Proprietário', 'Local', 'Situação', 'Aquisição (centavos)'],
    for (final b in bens) [b['codigo'], b['nome'], b['quantidade'] ?? 1, b['categoria'], b['ministerioNome'] ?? b['ministerioId'],
      b['localAtual'], _estados[b['estado']] ?? b['estado'], b['valorCentavos']],
  ].map((linha) => linha.map(celula).join(';')).join('\r\n')}\r\n';
}
