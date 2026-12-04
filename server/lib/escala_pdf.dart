import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'relatorio_pdf.dart';
export 'relatorio_pdf.dart' show textoLatin1;

/// Culto já resolvido para o PDF: datas e nomes prontos, sem depender do servidor.
class FuncaoEscalaPdf {
  const FuncaoEscalaPdf(this.nome, this.pessoas);
  final String nome;
  final List<String> pessoas;
}

class MusicaEscalaPdf {
  const MusicaEscalaPdf(this.titulo, this.tom, [this.primeiraNota = '']);
  final String titulo;
  final String tom;

  /// Nota em que a voz entra, já no tom do culto.
  final String primeiraNota;

  /// "Santo (G · 1ª nota D)": o que o louvor precisa para começar.
  String get texto {
    final extra = [
      if (tom.isNotEmpty) tom,
      if (primeiraNota.isNotEmpty) '1ª nota $primeiraNota'
    ].join(' · ');
    return extra.isEmpty ? titulo : '$titulo ($extra)';
  }
}

class CultoEscalaPdf {
  const CultoEscalaPdf({
    required this.rotulo,
    required this.hora,
    required this.nome,
    required this.ceia,
    required this.funcoes,
    required this.musicas,
    this.observacao = '',
    this.observacaoDestaque = false,
  });
  final String rotulo;
  final String hora;
  final String nome;
  final bool ceia;
  final List<FuncaoEscalaPdf> funcoes;
  final List<MusicaEscalaPdf> musicas;

  /// Observação da escala para este culto ("Ensaio sábado 17h"); vazia omite.
  final String observacao;

  /// Observação marcada para destaque: sai em negrito e vermelho.
  final bool observacaoDestaque;
}

// Observação em destaque: o mesmo vermelho do site (--perigo) e um fundo rosado claro.
final _alerta = PdfColor.fromHex('b3261e');
final _fundoAlerta = PdfColor.fromHex('fde7e5');

/// Estilo da observação: itálico na cor dada, ou negrito vermelho se estiver em destaque.
pw.TextStyle _estiloObs(CultoEscalaPdf c, double tamanho, PdfColor cor) => c.observacaoDestaque
    ? pw.TextStyle(fontSize: tamanho, fontWeight: pw.FontWeight.bold, color: _alerta)
    : pw.TextStyle(fontSize: tamanho, fontStyle: pw.FontStyle.italic, color: cor);

// Cores do site (estilo.css): o impresso mantém a identidade da igreja.
final _verde = verdeRelatorio;
final _verdeEscuro = verdeEscuroRelatorio;
final _cinza = secundarioRelatorio;
final _borda = linhaRelatorio;
final _bordaClara = linhaRelatorio;
final _fundoCabecalho = fundoRelatorio;
final _linhaAlternada = PdfColor.fromHex('F7F5F0');

const _ordemFuncoes = <String, List<String>>{
  'pastoral': ['Direção', 'Pregação', 'Oração e ofertas', 'Santa Ceia'],
  'louvor': [
    'Ministro',
    'Vocal',
    'Teclado',
    'Violão',
    'Guitarra',
    'Baixo',
    'Bateria',
    'Técnico de som',
    'Projeção'
  ],
  'infantil': ['Professor(a)', 'Auxiliar', 'Berçário'],
  'recepcao': ['Porta', 'Boas-vindas', 'Estacionamento', 'Café'],
};

/// Título no alto do PDF, por escala.
const _titulos = <String, String>{
  'pastoral': 'Escala pastoral',
  'louvor': 'Escala do louvor',
  'infantil': 'Escala do infantil',
  'recepcao': 'Escala da recepção',
};

/// Gera o PDF da escala: paisagem = quadro mensal; retrato = cartões por culto.
/// Só entram cultos com pelo menos uma pessoa escalada (filtro feito pelo chamador).
Future<Uint8List> gerarEscalaPdf({
  required List<CultoEscalaPdf> cultos,
  required String tipo,
  required String formato,
  required String tituloMes,
  required String igreja,
  Uint8List? logo,
  DateTime? emissao,
  String filtros = 'Todos os cultos autorizados com pessoas escaladas',
}) async {
  final ordem = _ordemFuncoes[tipo];
  if (ordem == null || (formato != 'paisagem' && formato != 'retrato')) {
    throw ArgumentError('Escala ou formato inválido.');
  }
  final paisagem = formato == 'paisagem';
  final titulo = _titulos[tipo]!;
  final nomeIgreja = textoLatin1(igreja);
  final mes = textoLatin1(tituloMes);
  final moldura = MolduraRelatorioPdf(
      igreja: igreja,
      titulo: titulo,
      referencia: tituloMes,
      filtros: filtros,
      emissao: emissao,
      logo: logo);
  final limpos = [
    for (final c in cultos)
      CultoEscalaPdf(
        rotulo: textoLatin1(c.rotulo),
        hora: textoLatin1(c.hora),
        nome: textoLatin1(c.nome),
        ceia: c.ceia,
        funcoes: [
          for (final f in c.funcoes)
            FuncaoEscalaPdf(textoLatin1(f.nome),
                [for (final nome in f.pessoas) textoLatin1(nome)]),
        ],
        musicas: [
          for (final m in c.musicas)
            MusicaEscalaPdf(textoLatin1(m.titulo), textoLatin1(m.tom),
                textoLatin1(m.primeiraNota)),
        ],
        observacao: textoLatin1(c.observacao),
        observacaoDestaque: c.observacaoDestaque,
      ),
  ];

  final doc = pw.Document(title: '$titulo · $mes', author: nomeIgreja);
  doc.addPage(pw.MultiPage(
    pageFormat: paisagem ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(40),
    header: moldura.cabecalho,
    footer: moldura.rodape,
    build: (ctx) => [
      pw.Text('${limpos.length} ${limpos.length == 1 ? 'culto' : 'cultos'}',
          style: const pw.TextStyle(fontSize: 10)),
      pw.SizedBox(height: 8),
      if (limpos.isEmpty)
        pw.Text('Nenhum culto neste filtro.')
      else if (paisagem)
        _quadroMensal(limpos, tipo, ordem)
      else ...[
        for (final c in limpos) _cartao(c, comMusicas: tipo == 'louvor')
      ],
      if (limpos.any((c) => _notaExtensa(c.observacao))) ...[
        pw.SizedBox(height: 16),
        pw.Text('Observações dos cultos',
            style: pw.TextStyle(
                fontSize: 12, fontWeight: pw.FontWeight.bold, color: _verde)),
        for (final culto in limpos)
          if (_notaExtensa(culto.observacao)) ...[
            pw.SizedBox(height: 8),
            pw.Text('${culto.rotulo} · ${culto.hora}',
                style:
                    pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            for (final linha in culto.observacao
                .replaceAll('\r\n', '\n')
                .replaceAll('\r', '\n')
                .split('\n'))
              pw.Paragraph(
                  text: linha,
                  margin: const pw.EdgeInsets.only(bottom: 3),
                  style: culto.observacaoDestaque
                      ? pw.TextStyle(fontSize: 10, lineSpacing: 1, fontWeight: pw.FontWeight.bold, color: _alerta)
                      : const pw.TextStyle(fontSize: 10, lineSpacing: 1)),
          ],
      ],
    ],
  ));
  return doc.save();
}

// ---------- Quadro mensal (A4 paisagem) ----------

bool _notaExtensa(String nota) =>
    nota.length > 160 || nota.contains('\n') || nota.contains('\r');
String _notaResumo(String nota) =>
    _notaExtensa(nota) ? 'Ver observações dos cultos.' : nota;

pw.Widget _quadroMensal(
    List<CultoEscalaPdf> cultos, String tipo, List<String> ordem) {
  final usadas = cultos.expand((c) => c.funcoes.map((f) => f.nome)).toSet();
  final colunas = ordem.where(usadas.contains).toList();
  final comMusicas = tipo == 'louvor';
  return pw.Table(
    border: pw.TableBorder.all(color: _borda, width: .6),
    defaultColumnWidth: const pw.FlexColumnWidth(),
    columnWidths: {
      0: const pw.FixedColumnWidth(105),
      if (comMusicas) colunas.length + 1: const pw.FixedColumnWidth(160),
    },
    children: [
      pw.TableRow(repeat: true, children: [
        _celula('Culto',
            fundo: _fundoCabecalho,
            negrito: true,
            alinhamento: pw.Alignment.centerLeft),
        ...colunas
            .map((f) => _celula(f, fundo: _fundoCabecalho, negrito: true)),
        if (comMusicas)
          _celula('Músicas',
              fundo: _fundoCabecalho,
              negrito: true,
              alinhamento: pw.Alignment.centerLeft),
      ]),
      for (final (i, c) in cultos.indexed)
        pw.TableRow(children: [
          _celulaCulto(c, alternada: i.isOdd),
          ...colunas.map((f) {
            final funcao = c.funcoes.where((x) => x.nome == f).firstOrNull;
            return _celula((funcao?.pessoas ?? const []).join(', '),
                alternada: i.isOdd);
          }),
          if (comMusicas) _celulaMusicas(c, alternada: i.isOdd),
        ]),
    ],
  );
}

pw.Widget _celula(String texto,
    {PdfColor? fundo,
    bool negrito = false,
    pw.Alignment alinhamento = pw.Alignment.centerLeft,
    bool alternada = false,
    double tamanho = 10}) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 5),
    color: fundo ?? (alternada ? _linhaAlternada : null),
    alignment: alinhamento,
    child: pw.Text(texto,
        style: pw.TextStyle(
            fontSize: tamanho,
            fontWeight: negrito ? pw.FontWeight.bold : null,
            color: negrito ? _verdeEscuro : null)),
  );
}

pw.Widget _celulaCulto(CultoEscalaPdf c, {required bool alternada}) {
  final detalhe =
      [if (c.nome.isNotEmpty) c.nome, if (c.ceia) 'Santa Ceia'].join(' · ');
  return pw.Container(
    padding: const pw.EdgeInsets.all(6),
    color: alternada ? _linhaAlternada : null,
    alignment: pw.Alignment.centerLeft,
    child:
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('${c.rotulo} · ${c.hora}',
          style: pw.TextStyle(
              fontSize: 10.5,
              fontWeight: pw.FontWeight.bold,
              color: _verdeEscuro)),
      if (detalhe.isNotEmpty)
        pw.Text(detalhe, style: pw.TextStyle(fontSize: 9, color: _cinza)),
      if (c.observacao.isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 3),
          child: pw.Text('Obs.: ${_notaResumo(c.observacao)}',
              style: _estiloObs(c, 8.5, _verde)),
        ),
    ]),
  );
}

pw.Widget _celulaMusicas(CultoEscalaPdf c, {required bool alternada}) =>
    pw.Container(
      padding: const pw.EdgeInsets.all(6),
      color: alternada ? _linhaAlternada : null,
      alignment: pw.Alignment.centerLeft,
      child: c.musicas.isEmpty
          ? pw.SizedBox()
          : pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (final (i, m) in c.musicas.indexed)
                  pw.Text('${i + 1}. ${m.texto}',
                      style: const pw.TextStyle(fontSize: 9.5)),
              ],
            ),
    );

// ---------- Cartões por culto (A4 retrato) ----------

pw.Widget _cartao(CultoEscalaPdf c, {required bool comMusicas}) {
  final detalhe =
      [if (c.nome.isNotEmpty) c.nome, if (c.ceia) 'Santa Ceia'].join(' · ');
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 10),
    padding: const pw.EdgeInsets.all(14),
    decoration: pw.BoxDecoration(
      border: pw.Border(
        left: pw.BorderSide(color: _verde, width: 3),
        top: pw.BorderSide(color: _borda, width: .7),
        right: pw.BorderSide(color: _borda, width: .7),
        bottom: pw.BorderSide(color: _borda, width: .7),
      ),
    ),
    child:
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('${c.rotulo} · ${c.hora}',
              style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: pw.FontWeight.bold,
                  color: _verdeEscuro)),
          if (detalhe.isNotEmpty)
            pw.Text(detalhe, style: pw.TextStyle(fontSize: 10, color: _cinza)),
        ],
      ),
      if (c.funcoes.isNotEmpty)
        pw.Table(
          columnWidths: const {0: pw.FixedColumnWidth(120)},
          children: [
            for (final f in c.funcoes)
              pw.TableRow(children: [
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(vertical: 5),
                  decoration: pw.BoxDecoration(
                      border: pw.Border(
                          bottom:
                              pw.BorderSide(color: _bordaClara, width: .5))),
                  child: pw.Text(f.nome,
                      style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                          color: _verde)),
                ),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(vertical: 5),
                  alignment: pw.Alignment.centerLeft,
                  decoration: pw.BoxDecoration(
                      border: pw.Border(
                          bottom:
                              pw.BorderSide(color: _bordaClara, width: .5))),
                  child: pw.Text(f.pessoas.join(', '),
                      style: const pw.TextStyle(fontSize: 11)),
                ),
              ]),
          ],
        ),
      if (c.observacao.isNotEmpty)
        pw.Container(
          margin: const pw.EdgeInsets.only(top: 8),
          padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
          color: c.observacaoDestaque ? _fundoAlerta : _linhaAlternada,
          child: pw.Text('Obs.: ${_notaResumo(c.observacao)}',
              style: _estiloObs(c, 10.5, _verdeEscuro)),
        ),
      if (comMusicas && c.musicas.isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 8),
          child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Músicas',
                    style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: _verdeEscuro)),
                for (final (i, m) in c.musicas.indexed)
                  pw.Text('${i + 1}. ${m.texto}',
                      style: const pw.TextStyle(fontSize: 11)),
              ]),
        ),
    ]),
  );
}
