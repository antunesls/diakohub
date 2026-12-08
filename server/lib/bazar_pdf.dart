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

/// Prestação de contas de uma edição (dados de `Bazar.prestacaoContas`): vendas
/// somadas por forma, vales, dinheiro em espécie, parte do Bazar e assinaturas.
Future<Uint8List> gerarPrestacaoBazarPdf(Map<String, dynamic> d,
    {required String igreja, DateTime? emissao, Uint8List? logo}) async {
  final doc = pw.Document(
      title: 'Prestação de contas do Bazar', author: textoLatin1(igreja));
  final e = d['edicao'] as Map<String, dynamic>;
  String t(Object? v) => textoLatin1('${v ?? ''}');
  final periodo = e['inicio'] == e['fim']
      ? _dataBr(e['inicio'] as String)
      : '${_dataBr(e['inicio'] as String)} a ${_dataBr(e['fim'] as String)}';
  final caixas = (d['caixas'] as List).cast<Map<String, dynamic>>();
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: 'Prestação de contas do Bazar',
      referencia:
          '${e['nome']} · $periodo${(e['local'] as String? ?? '').isNotEmpty ? ' · ${e['local']}' : ''}',
      filtros: caixas.isEmpty
          ? 'Nenhum caixa aberto nesta edição'
          : 'Caixas: ${caixas.map((c) => c['nome']).join(', ')}',
      emissao: emissao,
      logo: logo);
  const formas = {'dinheiro': 'Dinheiro', 'pix': 'PIX', 'cartao': 'Cartão'};
  final porForma = (d['porForma'] as Map).cast<String, dynamic>();
  final dinheiro = (d['dinheiro'] as Map).cast<String, dynamic>();
  final destino = (d['destino'] as Map).cast<String, dynamic>();
  final parte = (d['parte'] as Map).cast<String, dynamic>();
  final vales = (d['vales'] as List).cast<Map<String, dynamic>>();
  final semEtiqueta = (d['semEtiqueta'] as Map).cast<String, dynamic>();
  final abertos = (d['caixasAbertos'] as List).cast<String>();
  final simples = d['modo'] == 'simples';
  final assinaturas = (d['assinaturas'] as Map).cast<String, dynamic>();
  String neg(int c) => c == 0 ? reais(0) : '-${reais(c)}';

  final estiloCab = pw.TextStyle(
      fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _verdeEscuro);
  const estiloCel = pw.TextStyle(fontSize: 9);
  final estiloTotal = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);
  final estiloSub = pw.TextStyle(fontSize: 8.5, color: _cinza);

  pw.Widget titulo(String texto) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Text(t(texto),
            style: pw.TextStyle(
                fontSize: 11.5,
                fontWeight: pw.FontWeight.bold,
                color: _verdeEscuro)),
      );
  pw.Widget linha(List<String> celulas,
      {Set<int> direita = const {},
      List<int>? flex,
      pw.TextStyle? estilo,
      bool cabecalho = false,
      bool total = false}) {
    final f = flex ?? List.filled(celulas.length, 1);
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 2),
      decoration: pw.BoxDecoration(
          border: total
              ? const pw.Border(top: pw.BorderSide(width: 1))
              : pw.Border(
                  bottom: pw.BorderSide(
                      color: cabecalho ? _verdeEscuro : _corte,
                      width: cabecalho ? 1 : .4))),
      child: pw.Row(children: [
        for (final (i, c) in celulas.indexed)
          pw.Expanded(
              flex: f[i],
              child: pw.Text(t(c),
                  textAlign: direita.contains(i)
                      ? pw.TextAlign.right
                      : pw.TextAlign.left,
                  style: cabecalho
                      ? estiloCab
                      : total
                          ? estiloTotal
                          : (estilo ?? estiloCel))),
      ]),
    );
  }

  pw.Widget quadro(String rotulo, String valor, {PdfColor? fundo}) =>
      pw.Expanded(
          child: pw.Container(
        padding: const pw.EdgeInsets.all(7),
        decoration: pw.BoxDecoration(
            color: fundo,
            border: pw.Border.all(color: _corte, width: .6),
            borderRadius: pw.BorderRadius.circular(4)),
        child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(t(rotulo),
                  style: pw.TextStyle(fontSize: 7.5, color: _cinza)),
              pw.SizedBox(height: 2),
              pw.Text(t(valor),
                  style: pw.TextStyle(
                      fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
            ]),
      ));

  pw.Widget assinatura(String nome, String papel) => pw.Expanded(
          child: pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.SizedBox(height: 34),
        pw.Container(
            decoration: const pw.BoxDecoration(
                border: pw.Border(top: pw.BorderSide(width: .8)))),
        pw.SizedBox(height: 3),
        pw.SizedBox(
            height: 13,
            child: pw.Text(t(nome), style: const pw.TextStyle(fontSize: 9.5))),
        pw.Text(t(papel), style: pw.TextStyle(fontSize: 8, color: _cinza)),
      ]));

  final apurado = destino['apuradoCentavos'] as int;
  final vermelho = PdfColor.fromHex('#b3261e');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(40),
    header: moldura.cabecalho,
    footer: moldura.rodape,
    build: (_) => [
      if (abertos.isNotEmpty)
        pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 8),
          padding: const pw.EdgeInsets.all(6),
          decoration:
              pw.BoxDecoration(border: pw.Border.all(color: vermelho, width: .8)),
          child: pw.Text(
              t('Parcial: ${abertos.join(', ')} ainda aberto(s). O dinheiro desses caixas entra pelo valor esperado, sem contagem.'),
              style: pw.TextStyle(fontSize: 8.5, color: vermelho)),
        ),
      titulo('1. Resultado'),
      pw.Row(children: [
        quadro('Total vendido', reais(d['vendidoCentavos'] as int)),
        pw.SizedBox(width: 6),
        quadro('Despesas (vales)', neg(d['valesCentavos'] as int)),
        pw.SizedBox(width: 6),
        quadro('Resultado líquido', reais(d['liquidoCentavos'] as int)),
        pw.SizedBox(width: 6),
        quadro('Caixa do Bazar (${parte['percentual']}%)',
            neg(parte['valorCentavos'] as int),
            fundo: PdfColor.fromHex('#fbefd6')),
        pw.SizedBox(width: 6),
        quadro('Repasse à igreja', reais(d['repasseIgrejaCentavos'] as int),
            fundo: PdfColor.fromHex('#dceae7')),
      ]),
      pw.SizedBox(height: 5),
      pw.Text(
          t('O Bazar fica com ${parte['percentual']}% ${parte['baseTexto']}: '
              '${parte['percentual']}% de ${reais(parte['baseCentavos'] as int)} = ${reais(parte['valorCentavos'] as int)}, '
              'guardado no caixa próprio do Bazar.'),
          style: estiloSub),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
              titulo('2. Vendas por forma de pagamento'),
              linha(['Forma', simples ? 'Lançamentos' : 'Vendas', 'Total'],
                  direita: {1, 2}, flex: [3, 2, 3], cabecalho: true),
              for (final MapEntry(:key, :value) in porForma.entries)
                linha([
                  formas[key] ?? key,
                  '${(value as Map)['vendas']}',
                  reais(value['totalCentavos'] as int)
                ], direita: {1, 2}, flex: [3, 2, 3]),
              if (!simples && (semEtiqueta['vendas'] as int) > 0)
                linha([
                  'inclui ${semEtiqueta['vendas']} sem etiqueta (só valor)',
                  reais(semEtiqueta['totalCentavos'] as int)
                ], direita: {1}, flex: [5, 3], estilo: estiloSub),
              linha([
                'Total',
                '${d['vendas']}',
                reais(d['vendidoCentavos'] as int)
              ], direita: {1, 2}, flex: [3, 2, 3], total: true),
              if ((d['canceladas'] as int) > 0)
                pw.Text(
                    t('${d['canceladas']} venda(s) cancelada(s), fora do total.'),
                    style: estiloSub),
            ])),
        pw.SizedBox(width: 18),
        pw.Expanded(
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
              titulo('3. Dinheiro em espécie'),
              for (final (r, v) in [
                ('Troco inicial', reais(dinheiro['trocoCentavos'] as int)),
                ('+ Vendas em dinheiro', reais(dinheiro['vendasCentavos'] as int)),
                ('+ Suprimentos', reais(dinheiro['suprimentosCentavos'] as int)),
                ('- Vales (despesas)', neg(dinheiro['valesCentavos'] as int)),
                ('- Sangrias', neg(dinheiro['sangriasCentavos'] as int)),
              ])
                linha([r, v], direita: {1}, flex: [3, 2]),
              linha(['Deveria haver', reais(dinheiro['esperadoCentavos'] as int)],
                  direita: {1}, flex: [3, 2], total: true),
              linha([
                abertos.isEmpty ? 'Contado no fechamento' : 'Contado / esperado',
                reais(dinheiro['contadoCentavos'] as int)
              ], direita: {1}, flex: [3, 2]),
              linha(['Diferença', reais(dinheiro['diferencaCentavos'] as int)],
                  direita: {1}, flex: [3, 2], estilo: estiloTotal),
            ])),
      ]),
      titulo('4. Despesas pagas com o dinheiro do caixa (vales)'),
      if (vales.isEmpty)
        pw.Text(t('Nenhum vale nesta edição.'), style: estiloSub)
      else ...[
        linha(['Nº', 'Data', 'Categoria', 'Descrição', 'Recebido por', 'Comprov.', 'Valor'],
            direita: {6}, flex: [1, 3, 3, 7, 4, 2, 3], cabecalho: true),
        for (final v in vales)
          linha([
            '${v['numero']}',
            '${(v['em'] as String).substring(8, 10)}/${(v['em'] as String).substring(5, 7)} ${(v['em'] as String).substring(11, 16)}',
            '${v['categoriaNome']}',
            '${v['descricao']}',
            '${v['recebidoPor']}',
            v['comprovante'] != null ? 'Sim' : 'Não',
            reais(v['valorCentavos'] as int),
          ], direita: {6}, flex: [1, 3, 3, 7, 4, 2, 3]),
        linha(['Total de despesas', reais(d['valesCentavos'] as int)],
            direita: {1}, flex: [20, 3], total: true),
      ],
      if ((d['valesAnulados'] as int) > 0)
        pw.Text(t('${d['valesAnulados']} vale(s) anulado(s), fora do total.'),
            style: estiloSub),
      titulo('5. Destino do dinheiro'),
      linha(['Dinheiro apurado (sangrias + gaveta no fim, menos o troco)', reais(apurado)],
          direita: {1}, flex: [5, 2]),
      linha(['    separado para o caixa do Bazar', reais(destino['parteBazarCentavos'] as int)],
          direita: {1}, flex: [5, 2], estilo: estiloSub),
      linha(['    entregue ao tesoureiro da igreja', reais(destino['tesoureiroCentavos'] as int)],
          direita: {1}, flex: [5, 2], estilo: estiloSub),
      linha(['Troco devolvido ao cofre', reais(destino['trocoCentavos'] as int)],
          direita: {1}, flex: [5, 2]),
      if ((destino['trocoFaltaCentavos'] as int) > 0)
        linha([
          'Troco que não voltou ao cofre (usado nas despesas)',
          reais(destino['trocoFaltaCentavos'] as int)
        ], direita: {1}, flex: [5, 2], estilo: estiloTotal),
      linha(['PIX recebido direto na conta da igreja', reais(destino['pixCentavos'] as int)],
          direita: {1}, flex: [5, 2]),
      linha(['Cartão (a receber da maquininha)', reais(destino['cartaoCentavos'] as int)],
          direita: {1}, flex: [5, 2]),
      if ((destino['parteFaltaCentavos'] as int) > 0)
        linha([
          'Parte do Bazar que o dinheiro em espécie não cobre (transferir da conta)',
          reais(destino['parteFaltaCentavos'] as int)
        ], direita: {1}, flex: [5, 2], estilo: estiloTotal),
      titulo('6. Caixa do Bazar'),
      linha(['Parte desta edição', reais(parte['valorCentavos'] as int)],
          direita: {1}, flex: [5, 2]),
      linha(['Saldo do caixa do Bazar (com esta edição)', reais(d['saldoFundoCentavos'] as int)],
          direita: {1}, flex: [5, 2], total: true),
      // Declaração e assinaturas juntas: se não couberem, vão inteiras para a página seguinte.
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(height: 16),
        pw.Text(
            t('Declaramos que conferimos os valores acima, as despesas e os comprovantes apresentados, '
                'e que o dinheiro foi entregue conforme descrito.'),
            style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 6),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          assinatura('${assinaturas['pastor1'] ?? ''}', 'Pastor'),
          pw.SizedBox(width: 30),
          assinatura('${assinaturas['pastor2'] ?? ''}', 'Pastor'),
        ]),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          assinatura('${assinaturas['lider1'] ?? ''}', 'Liderança do Bazar'),
          pw.SizedBox(width: 30),
          assinatura('${assinaturas['lider2'] ?? ''}', 'Liderança do Bazar'),
        ]),
      ]),
    ],
  ));
  return doc.save();
}
