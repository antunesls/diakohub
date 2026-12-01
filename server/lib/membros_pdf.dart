import 'dart:typed_data';

import 'package:diako_core/diako_core.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'relatorio_pdf.dart';

String _nascimento(Membro membro) => membro.aniversario.isEmpty
    ? ''
    : '${membro.aniversario}${membro.ano == null ? '' : '/${membro.ano}'}';

String _cpf(String valor) => valor.length == 11
    ? '${valor.substring(0, 3)}.${valor.substring(3, 6)}.${valor.substring(6, 9)}-${valor.substring(9)}'
    : valor;

/// Listagem oficial: as mesmas colunas da impressão anterior, sem CPF ou notas privadas.
Future<Uint8List> gerarRelatorioMembrosPdf(
  List<Membro> membros, {
  required String igreja,
  required String filtros,
  required DateTime emissao,
  Uint8List? logo,
}) async {
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: 'Cadastro de membros',
      referencia: '${membros.length} pessoa(s)',
      filtros: filtros,
      emissao: emissao,
      logo: logo);
  final doc =
      pw.Document(title: 'Cadastro de membros', author: textoLatin1(igreja));
  String situacao(Membro m) => m.sexo == 'F' &&
          {
            StatusMembro.congregado,
            StatusMembro.inativo,
            StatusMembro.transferido
          }.contains(m.status)
      ? '${m.status.nome.substring(0, m.status.nome.length - 1)}a'
      : m.status.nome;
  doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(40),
      maxPages: 250,
      header: moldura.cabecalho,
      footer: moldura.rodape,
      build: (_) => [
            if (membros.isEmpty)
              pw.Text('Nenhuma pessoa neste filtro.')
            else
              pw.TableHelper.fromTextArray(
                headers: [
                  'Nome',
                  'Aniversário',
                  'Idade',
                  'Status',
                  'Telefone / WhatsApp',
                  'E-mail',
                  'Ministério / Função',
                  'Cidade'
                ],
                data: [
                  for (final m in membros)
                    [
                      m.nome,
                      _nascimento(m),
                      m.idadeEm(emissao)?.toString() ?? '',
                      situacao(m),
                      [m.telefone, if (m.whatsapp != m.telefone) m.whatsapp]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join(' / '),
                      m.email ?? '',
                      [...m.ministerios, if (m.funcao != null) m.funcao!]
                          .join(' · '),
                      [m.cidade, m.estado]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join('/'),
                    ].map(textoLatin1).toList()
                ],
                headerStyle: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#16443f')),
                headerDecoration:
                    pw.BoxDecoration(color: PdfColor.fromHex('#dceae7')),
                cellStyle: const pw.TextStyle(fontSize: 8.5),
                cellPadding: const pw.EdgeInsets.all(5),
                cellAlignment: pw.Alignment.centerLeft,
                cellAlignments: const {2: pw.Alignment.centerRight},
                columnWidths: const {
                  0: pw.FlexColumnWidth(1.7),
                  2: pw.FixedColumnWidth(40),
                  4: pw.FlexColumnWidth(1.3),
                  5: pw.FlexColumnWidth(1.6)
                },
              ),
          ]));
  return doc.save();
}

/// Termo vigente para assinatura em papel; não altera o texto aprovado nem o aceite.
Future<Uint8List> gerarTermoMembroPdf(
  Membro membro, {
  required String igreja,
  required String texto,
  required int versao,
  required DateTime emissao,
  Uint8List? logo,
}) async {
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: 'Termo de autorização de uso de dados pessoais',
      referencia: 'Versão $versao do termo',
      filtros: 'Documento individual para assinatura',
      emissao: emissao,
      logo: logo);
  final doc = pw.Document(
      title: 'Termo de autorização de uso de dados pessoais',
      author: textoLatin1(igreja));
  final idade = membro.idadeEm(emissao);
  pw.Widget assinatura(String rotulo) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 36),
      child:
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Container(width: 360, height: .6, color: PdfColors.black),
        pw.SizedBox(height: 5),
        pw.Text(textoLatin1(rotulo), style: const pw.TextStyle(fontSize: 10)),
      ]));
  doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      maxPages: 100,
      header: moldura.cabecalho,
      footer: moldura.rodape,
      build: (_) => [
            pw.Text(textoLatin1('Nome: ${membro.nome}')),
            pw.Text(textoLatin1(
                'Data de nascimento: ${_nascimento(membro).isEmpty ? 'não informada' : _nascimento(membro)}')),
            if (membro.cpf != null)
              pw.Text(textoLatin1('CPF: ${_cpf(membro.cpf!)}')),
            pw.SizedBox(height: 16),
            for (final paragrafo in texto.split('\n'))
              pw.Paragraph(
                  text: textoLatin1(paragrafo),
                  style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 2)),
            pw.SizedBox(height: 14),
            pw.Text(
                'Local e data: ______________________________, ____/____/________'),
            assinatura('Assinatura de ${membro.nome}'),
            if (idade == null || idade < 18)
              assinatura(
                  'Nome e assinatura do pai, mãe ou responsável (se menor de 18 anos)'),
          ]));
  return doc.save();
}
