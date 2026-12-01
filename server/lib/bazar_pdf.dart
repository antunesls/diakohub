import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'relatorio_pdf.dart';

/// Uma etiqueta já pronta para imprimir.
class EtiquetaBazar {
  const EtiquetaBazar(
      {required this.codigo, required this.nome, required this.precoCentavos});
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
Future<Uint8List> gerarEtiquetasPdf(List<EtiquetaBazar> etiquetas,
    {String rodape = '', String igreja = ''}) async {
  if (etiquetas.isEmpty) throw ArgumentError('Nenhuma etiqueta para imprimir.');
  final doc = pw.Document(
      title: 'Etiquetas do Bazar',
      author: textoLatin1(igreja.isEmpty ? 'DiakoHub' : igreja));
  const margem = 10 * PdfPageFormat.mm;
  final formato = PdfPageFormat.a4.copyWith(
      marginLeft: margem,
      marginRight: margem,
      marginTop: margem,
      marginBottom: margem);
  final largura = formato.availableWidth / colunasEtiqueta;
  final altura = formato.availableHeight / linhasEtiqueta;
  final textoRodape = textoLatin1([
    igreja.isEmpty ? 'DiakoHub · Bazar' : igreja,
    if (rodape.isNotEmpty) rodape
  ].join(' · '));
  const porPagina = colunasEtiqueta * linhasEtiqueta;

  for (var inicio = 0; inicio < etiquetas.length; inicio += porPagina) {
    final pagina = etiquetas.sublist(
        inicio, (inicio + porPagina).clamp(0, etiquetas.length));
    doc.addPage(pw.Page(
      pageFormat: formato,
      build: (_) => pw.Wrap(children: [
        for (final e in pagina)
          pw.Container(
            width: largura,
            height: altura,
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(
                    color: _corte, width: .5, style: pw.BorderStyle.dashed)),
            child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: e.codigo,
                      drawText: false,
                      width: altura - 14,
                      height: altura - 14),
                  pw.SizedBox(width: 6),
                  pw.Expanded(
                      child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      pw.Text(textoLatin1(e.nome),
                          maxLines: 2,
                          overflow: pw.TextOverflow.clip,
                          style:
                              const pw.TextStyle(fontSize: 8, lineSpacing: 1)),
                      pw.SizedBox(height: 3),
                      pw.Text(reais(e.precoCentavos),
                          style: pw.TextStyle(
                              fontSize: 15,
                              fontWeight: pw.FontWeight.bold,
                              color: _verdeEscuro)),
                      pw.SizedBox(height: 2),
                      pw.Text(e.codigo,
                          style: pw.TextStyle(
                              fontSize: 8,
                              font: pw.Font.courierBold(),
                              color: _cinza)),
                      if (textoRodape.isNotEmpty)
                        pw.Text(textoRodape,
                            maxLines: 1,
                            overflow: pw.TextOverflow.clip,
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

String _dataBr(String iso) => iso.length >= 10
    ? '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}'
    : iso;

/// Relatório de uma edição para a tesouraria (dados de `Bazar.relatorio`).
Future<Uint8List> gerarRelatorioBazarPdf(Map<String, dynamic> d,
    {required String igreja,
    DateTime? emissao,
    Uint8List? logo,
    String filtros = 'Edição selecionada; registros autorizados'}) async {
  final doc =
      pw.Document(title: 'Relatório do Bazar', author: textoLatin1(igreja));
  final e = d['edicao'] as Map<String, dynamic>;
  String t(Object? v) => textoLatin1('${v ?? ''}');
  final periodo = e['inicio'] == e['fim']
      ? _dataBr(e['inicio'] as String)
      : '${_dataBr(e['inicio'] as String)} a ${_dataBr(e['fim'] as String)}';
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: 'Relatório do Bazar',
      referencia:
          '${e['nome']} · $periodo${(e['local'] as String? ?? '').isNotEmpty ? ' · ${e['local']}' : ''}',
      filtros: filtros,
      emissao: emissao,
      logo: logo);
  const formas = {'dinheiro': 'Dinheiro', 'pix': 'PIX', 'cartao': 'Cartão'};

  pw.Widget titulo(String texto) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Text(t(texto),
            style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: _verdeEscuro)),
      );
  pw.Widget tabela(List<String> cabecalho, List<List<String>> linhas,
          {Set<int> direita = const {}}) =>
      linhas.isEmpty
          ? pw.Text(t('Nada registrado.'),
              style: pw.TextStyle(fontSize: 9, color: _cinza))
          : pw.TableHelper.fromTextArray(
              headerCount: 1,
              headers: [for (final c in cabecalho) t(c)],
              data: [
                for (final l in linhas) [for (final c in l) t(c)]
              ],
              headerStyle: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _verdeEscuro),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              headerDecoration: pw.BoxDecoration(
                  border: pw.Border(
                      bottom: pw.BorderSide(color: _verdeEscuro, width: 1))),
              border: null,
              rowDecoration: pw.BoxDecoration(
                  border: pw.Border(
                      bottom: pw.BorderSide(color: _corte, width: .4))),
              headerAlignment: pw.Alignment.centerLeft,
              cellAlignment: pw.Alignment.centerLeft,
              cellAlignments: {
                for (final i in direita) i: pw.Alignment.centerRight
              },
              headerAlignments: {
                for (final i in direita) i: pw.Alignment.centerRight
              },
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            );
  List<Map<String, dynamic>> lista(String chave) =>
      (d[chave] as List).cast<Map<String, dynamic>>();
  final indicadores = [
    ['Arrecadado', reais(d['totalCentavos'] as int)],
    [
      'Vendas',
      '${d['vendas']}${(d['canceladas'] as int) > 0 ? ' (+${d['canceladas']} canceladas)' : ''}'
    ],
    ['Ticket médio', reais(d['ticketMedioCentavos'] as int)],
    ['Peças vendidas', '${d['pecasVendidas']}'],
    ['Descontos de promoções', reais(d['descontosCentavos'] as int)],
    ['Diferença de caixa', reais(d['diferencaCaixasCentavos'] as int)],
  ];
  final estoque = d['estoqueHoje'] as Map;

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(40),
    header: moldura.cabecalho,
    footer: moldura.rodape,
    build: (_) => [
      pw.Wrap(spacing: 8, runSpacing: 8, children: [
        for (final [rotulo, valor] in indicadores)
          pw.Container(
            width: 168,
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _corte, width: .6),
                borderRadius: pw.BorderRadius.circular(4)),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(t(rotulo),
                      style: pw.TextStyle(fontSize: 8, color: _cinza)),
                  pw.Text(t(valor),
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold)),
                ]),
          ),
      ]),
      titulo('Por forma de pagamento'),
      tabela([
        'Forma',
        'Total'
      ], [
        for (final MapEntry(:key, :value) in (d['porForma'] as Map).entries)
          [formas[key] ?? '$key', reais(value as int)],
      ], direita: {
        1
      }),
      titulo('Por categoria'),
      tabela([
        'Categoria',
        'Peças',
        'Total'
      ], [
        for (final c in lista('porCategoria'))
          [
            '${c['categoria']}',
            '${c['quantidade']}',
            reais(c['totalCentavos'] as int)
          ],
      ], direita: {
        1,
        2
      }),
      titulo('Por dia'),
      tabela([
        'Dia',
        'Vendas',
        'Total'
      ], [
        for (final c in lista('porDia'))
          [
            _dataBr(c['dia'] as String),
            '${c['quantidade']}',
            reais(c['totalCentavos'] as int)
          ],
      ], direita: {
        1,
        2
      }),
      titulo('Mais vendidos'),
      tabela([
        'Código',
        'Item',
        'Qtd',
        'Total'
      ], [
        for (final c in lista('maisVendidos'))
          [
            '${c['codigo']}',
            '${c['nome']}',
            '${c['quantidade']}',
            reais(c['totalCentavos'] as int)
          ],
      ], direita: {
        2,
        3
      }),
      titulo('Por vendedor'),
      tabela([
        'Vendedor',
        'Vendas',
        'Total'
      ], [
        for (final c in lista('porVendedor'))
          [
            '${c['vendedor']}',
            '${c['quantidade']}',
            reais(c['totalCentavos'] as int)
          ],
      ], direita: {
        1,
        2
      }),
      if (lista('promocoes').isNotEmpty) ...[
        titulo('Promoções'),
        tabela([
          'Promoção',
          'Peças',
          'Vendido',
          'Desconto dado'
        ], [
          for (final c in lista('promocoes'))
            [
              '${c['promocao']}',
              '${c['quantidade']}',
              reais(c['totalCentavos'] as int),
              reais(c['descontoCentavos'] as int)
            ],
        ], direita: {
          1,
          2,
          3
        }),
      ],
      titulo('Caixas'),
      tabela([
        'Caixa',
        'Aberto por',
        'Fechado por',
        'Vendido',
        'Contado',
        'Diferença'
      ], [
        for (final c in lista('caixas'))
          [
            '${c['nome']}',
            '${c['abertoPor']}',
            '${c['fechadoPor'] ?? 'ainda aberto'}',
            reais(c['totalCentavos'] as int),
            c['contadoCentavos'] == null
                ? '-'
                : reais(c['contadoCentavos'] as int),
            c['diferencaCentavos'] == null
                ? '-'
                : reais(c['diferencaCentavos'] as int),
          ],
      ], direita: {
        3,
        4,
        5
      }),
      titulo('Baixas (saídas sem venda)'),
      tabela([
        'Motivo',
        'Peças',
        'Valor de etiqueta'
      ], [
        for (final c in lista('baixas'))
          [
            '${c['motivo']}',
            '${c['quantidade']}',
            reais(c['totalCentavos'] as int)
          ],
      ], direita: {
        1,
        2
      }),
      titulo('Comparativo das edições'),
      tabela([
        'Edição',
        'Início',
        'Vendas',
        'Ticket médio',
        'Arrecadado'
      ], [
        for (final c in lista('comparativo'))
          [
            '${c['nome']}',
            _dataBr(c['inicio'] as String),
            '${c['vendas']}',
            reais(c['ticketMedioCentavos'] as int),
            reais(c['totalCentavos'] as int)
          ],
      ], direita: {
        2,
        3,
        4
      }),
      pw.SizedBox(height: 12),
      pw.Text(
          t('Estoque hoje: ${estoque['pecas']} peças, ${reais(estoque['valorCentavos'] as int)} pelo preço de etiqueta. '
              'Doações recebidas para esta edição: ${(d['doacoes'] as Map)['quantidade']}.'),
          style: pw.TextStyle(fontSize: 9, color: _cinza)),
    ],
  ));
  return doc.save();
}
