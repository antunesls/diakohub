import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'bazar_pdf.dart' show reais;
import 'csv.dart';
import 'relatorio_pdf.dart';

const _estados = {
  'disponivel': 'Disponível',
  'emUso': 'Em uso',
  'emprestado': 'Emprestado',
  'manutencao': 'Em manutenção',
  'baixado': 'Baixado'
};

/// Recebe somente bens já autorizados pelo serviço de patrimônio.
Future<Uint8List> gerarEtiquetasPatrimonio(List<Map<String, dynamic>> bens,
    {required String urlBase, String igreja = ''}) async {
  if (bens.isEmpty)
    throw const FormatException('Selecione ao menos um equipamento.');
  if (bens.length > 500)
    throw const FormatException('Imprima até 500 etiquetas por vez.');
  final doc = pw.Document(
      title: 'Etiquetas do Patrimônio',
      author: textoLatin1(igreja.isEmpty ? 'DiakoHub' : igreja));
  for (var inicio = 0; inicio < bens.length; inicio += 24) {
    doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Wrap(children: [
              for (final b in bens.skip(inicio).take(24))
                pw.Container(
                    width: 180,
                    height: 90,
                    padding: const pw.EdgeInsets.all(7),
                    decoration: pw.BoxDecoration(
                        border:
                            pw.Border.all(color: PdfColors.grey400, width: .5)),
                    child: pw.Row(children: [
                      pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(),
                          width: 60,
                          height: 60,
                          data:
                              '$urlBase/painel?aba=patrimonio&bem=${Uri.encodeComponent(b['id'] as String)}'),
                      pw.SizedBox(width: 6),
                      pw.Expanded(
                          child: pw.Column(
                              mainAxisAlignment: pw.MainAxisAlignment.center,
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                            pw.Text(textoLatin1('${b['codigo']}'),
                                style: pw.TextStyle(
                                    fontSize: 11,
                                    fontWeight: pw.FontWeight.bold)),
                            pw.Text(textoLatin1('${b['nome']}'),
                                maxLines: 2,
                                style: const pw.TextStyle(fontSize: 9)),
                            pw.Text(
                                textoLatin1(igreja.isEmpty
                                    ? 'DiakoHub - Patrimônio'
                                    : igreja),
                                maxLines: 2,
                                style: const pw.TextStyle(fontSize: 7)),
                          ])),
                    ])),
            ])));
  }
  return doc.save();
}

Future<Uint8List> gerarRelatorioPatrimonio(List<Map<String, dynamic>> bens,
    {required String igreja,
    DateTime? emissao,
    Uint8List? logo,
    String filtros = 'Todos os registros autorizados',
    String referencia = ''}) async {
  if (bens.length > 5000)
    throw const FormatException(
        'Filtre o relatório para até 5.000 equipamentos.');
  final doc = pw.Document(
      title: 'Patrimônio dos Ministérios', author: textoLatin1(igreja));
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: 'Patrimônio dos Ministérios',
      referencia: referencia,
      filtros: filtros,
      emissao: emissao,
      logo: logo);
  doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 250,
      margin: const pw.EdgeInsets.all(40),
      header: moldura.cabecalho,
      footer: moldura.rodape,
      build: (_) => [
            pw.Text('${bens.length} equipamento(s)',
                style: const pw.TextStyle(fontSize: 10)),
            pw.SizedBox(height: 15),
            if (bens.isEmpty)
              pw.Text('Nenhum equipamento neste filtro.')
            else
              // Sete colunas: 8 pt evita comprimir nomes/valores no A4 retrato.
              pw.TableHelper.fromTextArray(
                  headers: [
                    'Código',
                    'Equipamento',
                    'Qtd (un.)',
                    'Proprietário',
                    'Local',
                    'Situação',
                    'Aquisição (R\$)'
                  ],
                  data: [
                    for (final b in bens)
                      [
                        b['codigo'],
                        b['nome'],
                        b['quantidade'] ?? 1,
                        b['ministerioNome'] ?? b['ministerioId'],
                        b['localAtual'],
                        _estados[b['estado']] ?? b['estado'],
                        b['valorCentavos'] == null
                            ? ''
                            : reais(b['valorCentavos'] as int),
                      ].map((v) => textoLatin1('${v ?? ''}')).toList()
                  ],
                  headerCount: 1,
                  headerAlignment: pw.Alignment.centerLeft,
                  cellAlignment: pw.Alignment.centerLeft,
                  cellAlignments: {
                    2: pw.Alignment.centerRight,
                    6: pw.Alignment.centerRight
                  },
                  headerAlignments: {
                    2: pw.Alignment.centerRight,
                    6: pw.Alignment.centerRight
                  },
                  headerDecoration: pw.BoxDecoration(color: fundoRelatorio),
                  headerStyle:
                      pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8),
                  cellPadding: const pw.EdgeInsets.all(4)),
          ]));
  return doc.save();
}

const _resultados = {
  'presente': 'Presente',
  'faltante': 'Faltante',
  'avariado': 'Avariado'
};

/// Resultado de uma conferência para a liderança assinar.
Future<Uint8List> gerarConferenciaPatrimonio(Map<String, dynamic> c,
    {required String igreja,
    DateTime? emissao,
    Uint8List? logo,
    String filtros = 'Conferência selecionada; registros autorizados'}) async {
  final itens = (c['itens'] as List).cast<Map<String, dynamic>>();
  int conta(String r) => itens.where((i) => i['resultado'] == r).length;
  String data(Object? iso) {
    final s = '${iso ?? ''}';
    return s.length < 16
        ? ''
        : '${s.substring(8, 10)}/${s.substring(5, 7)}/${s.substring(0, 4)} ${s.substring(11, 16)}';
  }

  final concluida = c['estado'] == 'concluida';
  String observacao(Map<String, dynamic> item) => '${item['observacao'] ?? ''}'
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  bool extensa(Map<String, dynamic> item) =>
      observacao(item).length > 160 || observacao(item).contains('\n');
  final doc = pw.Document(
      title: 'Conferência de patrimônio', author: textoLatin1(igreja));
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: 'Conferência de patrimônio',
      referencia: [
        if ('${c['id'] ?? ''}'.isNotEmpty) '${c['id']}',
        '${c['ministerioNome'] ?? c['ministerioId'] ?? ''}',
        (c['local'] as String? ?? '').isEmpty
            ? 'todos os locais'
            : '${c['local']}'
      ].where((s) => s.isNotEmpty).join(' · '),
      filtros: filtros,
      emissao: emissao,
      logo: logo);
  doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 100,
      margin: const pw.EdgeInsets.all(40),
      header: moldura.cabecalho,
      footer: moldura.rodape,
      build: (_) => [
            pw.Text(
                textoLatin1(
                    'Aberta em ${data(c['criadoEm'])} por ${c['autorNome'] ?? ''}'
                    '${concluida ? ' - concluída em ${data(c['concluidaEm'])}' : ' - ainda aberta'}'),
                style: const pw.TextStyle(fontSize: 9)),
            pw.SizedBox(height: 10),
            pw.Text(
                textoLatin1(
                    '${itens.length} equipamento(s): ${conta('presente')} presente(s), ${conta('avariado')} avariado(s), '
                    '${conta('faltante')} faltante(s), ${itens.where((i) => i['resultado'] == null).length} sem conferir.'),
                style:
                    pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 12),
            if (itens.isEmpty)
              pw.Text('Nenhum equipamento nesta conferência.')
            else
              // Conferência densa mantém 8 pt, sem cortar as observações.
              pw.TableHelper.fromTextArray(
                  headers: [
                    'Código',
                    'Equipamento',
                    'Qtd (un.)',
                    'Local',
                    'Resultado',
                    'Conferido por',
                    'Observação'
                  ],
                  data: [
                    for (final i in itens)
                      [
                        i['codigo'],
                        i['nome'],
                        i['quantidade'] ?? 1,
                        i['localAtual'],
                        _resultados[i['resultado']] ?? 'Sem conferir',
                        i['autorNome'] == null
                            ? ''
                            : '${i['autorNome']} ${data(i['conferidoEm'])}',
                        extensa(i) ? 'Ver observações' : observacao(i),
                      ].map((v) => textoLatin1('${v ?? ''}')).toList()
                  ],
                  headerCount: 1,
                  headerAlignment: pw.Alignment.centerLeft,
                  cellAlignment: pw.Alignment.centerLeft,
                  cellAlignments: {2: pw.Alignment.centerRight},
                  headerAlignments: {2: pw.Alignment.centerRight},
                  headerDecoration: pw.BoxDecoration(color: fundoRelatorio),
                  headerStyle:
                      pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                  cellStyle: const pw.TextStyle(fontSize: 8),
                  cellPadding: const pw.EdgeInsets.all(4)),
            if (itens.any(extensa)) ...[
              pw.SizedBox(height: 16),
              pw.Text('Observações dos equipamentos',
                  style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: verdeEscuroRelatorio)),
              for (final item in itens)
                if (extensa(item)) ...[
                  pw.SizedBox(height: 8),
                  pw.Text(textoLatin1('${item['codigo']} · ${item['nome']}'),
                      style: pw.TextStyle(
                          fontSize: 10, fontWeight: pw.FontWeight.bold)),
                  // Linhas independentes podem continuar nas páginas seguintes;
                  // uma linha de tabela não pode ser dividida entre páginas.
                  for (final linha in observacao(item).split('\n'))
                    pw.Paragraph(
                        text: textoLatin1(linha),
                        margin: const pw.EdgeInsets.only(bottom: 3),
                        style:
                            const pw.TextStyle(fontSize: 10, lineSpacing: 1)),
                ],
            ],
            pw.SizedBox(height: 40),
            pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  for (final papel in [
                    'Responsável pela conferência',
                    'Liderança do ministério'
                  ])
                    pw.Column(children: [
                      pw.Container(
                          width: 200, height: .6, color: PdfColors.grey700),
                      pw.SizedBox(height: 4),
                      pw.Text(papel, style: const pw.TextStyle(fontSize: 9)),
                    ]),
                ]),
          ]));
  return doc.save();
}

String patrimonioCsv(List<Map<String, dynamic>> bens) {
  return '\uFEFF${[
    [
      'Código',
      'Equipamento',
      'Quantidade',
      'Categoria',
      'Proprietário',
      'Local',
      'Situação',
      'Aquisição (centavos)',
      'Etiquetas antigas'
    ],
    for (final b in bens)
      [
        b['codigo'],
        b['nome'],
        b['quantidade'] ?? 1,
        b['categoria'],
        b['ministerioNome'] ?? b['ministerioId'],
        b['localAtual'],
        _estados[b['estado']] ?? b['estado'],
        b['valorCentavos'],
        (b['codigosAntigos'] as List?)?.join('; ') ?? ''
      ],
  ].map((linha) => linha.map((v) => celulaCsv(v, sempreAspas: true)).join(';')).join('\r\n')}\r\n';
}
