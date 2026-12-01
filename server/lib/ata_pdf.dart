import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'atas.dart';
import 'relatorio_pdf.dart';

// Mesmas cores do PDF da escala (identidade do site).
final _verde = verdeRelatorio;
final _verdeEscuro = verdeEscuroRelatorio;
final _cinza = secundarioRelatorio;
final _borda = linhaRelatorio;
final _fundo = fundoRelatorio;

String _dataBr(String? iso) {
  if (iso == null || iso.length < 10) return '';
  return '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';
}

/// PDF da ata em A4 retrato: cabeçalho da igreja, dados da reunião, presença, pauta,
/// encaminhamentos, retificações e linhas de assinatura.
Future<Uint8List> gerarAtaPdf(Map<String, dynamic> ata,
    {required String igreja,
    Uint8List? logo,
    DateTime? emissao,
    String filtros = 'Ata selecionada; registros autorizados'}) async {
  String t(Object? v) => textoLatin1((v as String? ?? '').trim());
  final nomeIgreja = t(igreja);
  final titulo = textoLatin1(Atas.titulo(ata));
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: titulo,
      referencia: [_dataBr(ata['data'] as String?), t(ata['ministerio'])]
          .where((s) => s.isNotEmpty)
          .join(' · '),
      filtros: filtros,
      emissao: emissao,
      logo: logo,
      sigiloso: ata['sigilosa'] == true);
  final presentes = (ata['presentes'] as List? ?? const []).cast<Map>();
  final ausentes = (ata['ausentes'] as List? ?? const []).cast<Map>();
  final pauta = (ata['pauta'] as List? ?? const []).cast<Map>();
  final encaminhamentos =
      (ata['encaminhamentos'] as List? ?? const []).cast<Map>();
  final retificacoes = (ata['retificacoes'] as List? ?? const []).cast<Map>();
  final horario = [t(ata['horaInicio']), t(ata['horaFim'])]
      .where((h) => h.isNotEmpty)
      .join(' às ');
  final situacao = switch (ata['status']) {
    'aprovada' => 'Aprovada em ${_dataBr(ata['aprovadaEm'] as String?)}',
    'finalizada' => Atas.formal(ata) ? 'Aguardando aprovação' : 'Finalizada',
    _ => 'RASCUNHO',
  };

  pw.Widget secao(String nome) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(nome.toUpperCase(),
                  style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: _verde,
                      letterSpacing: 1)),
              pw.Divider(color: _borda, thickness: .6, height: 6),
            ]),
      );
  // Paragraph (e não Text) para um texto longo poder continuar na página seguinte.
  pw.Widget paragrafo(String texto, {double tamanho = 10.5}) => pw.Paragraph(
      text: texto,
      margin: const pw.EdgeInsets.only(bottom: 4),
      style: pw.TextStyle(fontSize: tamanho, lineSpacing: 2));
  String pessoa(Map p) => [
        t(p['nome']),
        if (t(p['justificativa']).isNotEmpty) '(${t(p['justificativa'])})'
      ].join(' ');
  bool extenso(Map item) =>
      t(item['descricao']).length > 160 ||
      t(item['descricao']).contains('\n') ||
      t(item['descricao']).contains('\r');

  final dados = <(String, String)>[
    ('Data', _dataBr(ata['data'] as String?)),
    if (horario.isNotEmpty) ('Horário', horario),
    if (t(ata['local']).isNotEmpty) ('Local', t(ata['local'])),
    if (t(ata['ministerio']).isNotEmpty) ('Ministério', t(ata['ministerio'])),
    if (t(ata['presidente']).isNotEmpty) ('Presidência', t(ata['presidente'])),
    if (t(ata['secretario']).isNotEmpty) ('Secretaria', t(ata['secretario'])),
    ('Situação', situacao),
  ];

  final doc = pw.Document(title: titulo, author: nomeIgreja);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(48, 42, 48, 36),
    header: moldura.cabecalho,
    footer: moldura.rodape,
    build: (ctx) => [
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        color: _fundo,
        child: pw.Table(columnWidths: const {
          0: pw.FixedColumnWidth(90),
          1: pw.FlexColumnWidth()
        }, children: [
          for (final (rotulo, valor) in dados)
            pw.TableRow(children: [
              pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 2),
                  child: pw.Text(rotulo,
                      style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: _verdeEscuro))),
              pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 2),
                  child:
                      pw.Text(valor, style: const pw.TextStyle(fontSize: 10))),
            ]),
        ]),
      ),
      if (presentes.isNotEmpty || ausentes.isNotEmpty) secao('Presença'),
      if (presentes.isNotEmpty)
        paragrafo(
            'Presentes (${presentes.length}): ${presentes.map(pessoa).join('; ')}.'),
      if (ausentes.isNotEmpty)
        paragrafo(
            'Ausentes (${ausentes.length}): ${ausentes.map(pessoa).join('; ')}.'),
      if (pauta.isNotEmpty) secao('Pauta e deliberações'),
      for (final (i, item) in pauta.indexed) ...[
        pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6, bottom: 3),
            child: pw.Text('${i + 1}. ${t(item['titulo'])}',
                style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                    color: _verdeEscuro))),
        for (final linha in t(item['discussao']).split('\n'))
          if (linha.trim().isNotEmpty) paragrafo(linha),
        if (t(item['deliberacao']).isNotEmpty)
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 2, bottom: 4),
            padding: const pw.EdgeInsets.fromLTRB(8, 4, 4, 4),
            decoration: pw.BoxDecoration(
                border:
                    pw.Border(left: pw.BorderSide(color: _verde, width: 2.5))),
            child: pw.Text('Deliberação: ${t(item['deliberacao'])}',
                style: pw.TextStyle(
                    fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
          ),
      ],
      if (encaminhamentos.isNotEmpty) secao('Encaminhamentos'),
      if (encaminhamentos.isNotEmpty)
        pw.Table(
          border: pw.TableBorder.all(color: _borda, width: .6),
          columnWidths: const {
            1: pw.FixedColumnWidth(110),
            2: pw.FixedColumnWidth(62),
            3: pw.FixedColumnWidth(58)
          },
          children: [
            pw.TableRow(
                repeat: true,
                decoration: pw.BoxDecoration(color: _fundo),
                children: [
                  for (final c in ['O que', 'Responsável', 'Prazo', 'Situação'])
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(4),
                        child: pw.Text(c,
                            style: pw.TextStyle(
                                fontSize: 9, fontWeight: pw.FontWeight.bold))),
                ]),
            for (final (indice, e) in encaminhamentos.indexed)
              pw.TableRow(children: [
                for (final c in [
                  extenso(e)
                      ? 'Encaminhamento ${indice + 1} (ver detalhes)'
                      : t(e['descricao']),
                  t(e['responsavel']),
                  _dataBr(e['prazo'] as String?),
                  e['concluido'] == true ? 'Concluído' : 'Pendente'
                ])
                  pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child:
                          pw.Text(c, style: const pw.TextStyle(fontSize: 9.5))),
              ]),
          ],
        ),
      if (encaminhamentos.any(extenso)) secao('Detalhes dos encaminhamentos'),
      for (final (indice, item) in encaminhamentos.indexed)
        if (extenso(item)) ...[
          pw.Text('Encaminhamento ${indice + 1}',
              style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: _verdeEscuro)),
          for (final linha in t(item['descricao'])
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n')
              .split('\n'))
            paragrafo(linha),
        ],
      if (t(ata['observacoes']).isNotEmpty) secao('Observações'),
      for (final linha in t(ata['observacoes']).split('\n'))
        if (linha.trim().isNotEmpty) paragrafo(linha),
      if (retificacoes.isNotEmpty) secao('Retificações'),
      for (final r in retificacoes)
        paragrafo(
            '${_dataBr(r['em'] as String?)} (${t(r['por'])}): ${t(r['texto'])}'),
      pw.SizedBox(height: 42),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceAround, children: [
        for (final (cargo, nome) in [
          ('Presidência', t(ata['presidente'])),
          ('Secretaria', t(ata['secretario']))
        ])
          pw.Column(children: [
            pw.Container(width: 190, height: .8, color: _verdeEscuro),
            pw.SizedBox(height: 4),
            pw.Text(nome.isEmpty ? cargo : nome,
                style: const pw.TextStyle(fontSize: 10)),
            if (nome.isNotEmpty)
              pw.Text(cargo, style: pw.TextStyle(fontSize: 8.5, color: _cinza)),
          ]),
      ]),
    ],
  ));
  return doc.save();
}
