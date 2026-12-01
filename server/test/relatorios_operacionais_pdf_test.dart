import 'dart:convert';
import 'dart:typed_data';

import 'package:diako_server/ata_pdf.dart';
import 'package:diako_server/bazar_pdf.dart';
import 'package:diako_server/certificado_pdf.dart';
import 'package:diako_server/escala_pdf.dart';
import 'package:diako_server/patrimonio_pdf.dart';
import 'package:diako_server/relatorio_pdf.dart' show MolduraRelatorioPdf;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:image/image.dart' as img;
import 'package:test/test.dart';
import 'apoio/pdf_texto.dart';

final bem = <String, dynamic>{
  'id': 'bem1',
  'codigo': 'PAT-0001',
  'nome': 'Mesa dobrável',
  'ministerioId': 'infantil',
  'ministerioNome': 'Infantil',
  'localAtual': 'Salão',
  'estado': 'disponivel',
  'quantidade': 2,
  'valorCentavos': 123456,
};

Map<String, dynamic> bazar() => {
      'edicao': {
        'nome': 'Natal',
        'inicio': '2026-12-01',
        'fim': '2026-12-02',
        'local': 'Salão'
      },
      'totalCentavos': 123456,
      'vendas': 2,
      'canceladas': 1,
      'ticketMedioCentavos': 61728,
      'pecasVendidas': 3,
      'descontosCentavos': 100,
      'diferencaCaixasCentavos': -50,
      'estoqueHoje': {'pecas': 4, 'valorCentavos': 500},
      'doacoes': {'quantidade': 8},
      'porForma': {'pix': 123456},
      for (final chave in [
        'porCategoria',
        'porDia',
        'maisVendidos',
        'porVendedor',
        'promocoes',
        'caixas',
        'baixas',
        'comparativo'
      ])
        chave: <Map<String, dynamic>>[],
    };

void moldura(String texto) {
  expect(texto, contains('Igreja São João'));
  expect(texto, contains('Filtros:'));
  expect(texto, contains('Emitido em:'));
  expect(texto, contains('UTC'));
  expect(texto, contains('DiakoHub'));
  expect(texto, contains('Página 1 de'));
}

void main() {
  final emissao = DateTime.parse('2026-12-01T12:34:00-03:00');
  final logo =
      Uint8List.fromList(img.encodePng(img.Image(width: 12, height: 20)));

  test(
      'moldura captura emissão única e usa continuidade compacta com referência',
      () async {
    final m = MolduraRelatorioPdf(
        igreja: 'Igreja São João',
        titulo: 'Relatório',
        referencia: 'Dezembro/2026',
        filtros: 'Ministério: Infantil',
        emissao: emissao,
        logo: logo,
        sigiloso: true);
    expect(m.emissao.isUtc, isTrue);
    expect(m.emissaoFormatada, '01/12/2026 15:34 UTC');
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        header: m.cabecalho,
        footer: m.rodape,
        build: (_) => [pw.Text('Primeira'), pw.NewPage(), pw.Text('Última')]));
    final texto = textoPdf(await doc.save());
    expect('Emitido em:'.allMatches(texto).length, 1);
    expect('Dezembro/2026'.allMatches(texto).length, 2);
    expect('Documento sigiloso'.allMatches(texto).length, 2);
    expect(texto, contains('Página 1 de 2'));
    expect(texto, contains('Página 2 de 2'));
    final agora = MolduraRelatorioPdf(igreja: 'Igreja', titulo: 'Teste');
    expect(agora.emissao.isUtc, isTrue);
    expect(agora.emissaoFormatada, agora.emissaoFormatada);
  });

  test('quatro tipos e dois layouts preservam pessoas, observações e músicas',
      () async {
    for (final tipo in ['pastoral', 'louvor', 'infantil', 'recepcao']) {
      for (final formato in ['paisagem', 'retrato']) {
        final funcao = switch (tipo) {
          'pastoral' => 'Direção',
          'infantil' => 'Professor(a)',
          'recepcao' => 'Porta',
          _ => 'Vocal'
        };
        final texto = textoPdf(await gerarEscalaPdf(
            cultos: [
              CultoEscalaPdf(
                  rotulo: 'Dom 06/12',
                  hora: '19h',
                  nome: 'Celebração',
                  ceia: true,
                  funcoes: [
                    FuncaoEscalaPdf(funcao, ['Márcia Gonçalves'])
                  ],
                  musicas: [MusicaEscalaPdf('Santo', 'Bb', 'D')],
                  observacao: 'Ensaio sábado')
            ],
            tipo: tipo,
            formato: formato,
            tituloMes: 'Dezembro/2026',
            igreja: 'Igreja São João',
            emissao: emissao,
            logo: logo,
            filtros: 'Ministério autorizado'));
        moldura(texto);
        for (final valor in [
          'Márcia Gonçalves',
          'Ensaio sábado',
          'Santa Ceia',
          '01/12/2026 15:34 UTC'
        ]) {
          expect(texto, contains(valor));
        }
        if (tipo == 'louvor') expect(texto, contains('Santo (Bb · 1ª nota D)'));
      }
    }
  });

  test(
      'observação multilinha da conferência continua sem travar ou perder o fim',
      () async {
    final observacao =
        '${List.filled(100, 'Linha de observação.').join('\n')}\nÚltimo trecho preservado';
    final texto = textoPdf(await gerarConferenciaPatrimonio({
      'id': 'CONF-LONGA',
      'ministerioNome': 'Infantil',
      'estado': 'aberta',
      'itens': [
        {...bem, 'resultado': 'avariado', 'observacao': observacao}
      ],
    }, igreja: 'Igreja São João', emissao: emissao));
    expect(texto, contains('Último trecho preservado'));
    expect(texto, contains('Responsável pela conferência'));
    expect(texto, contains('PAT-0001'));
  });
  test('observação multilinha válida da escala não prende o cartão ou a tabela',
      () async {
    for (final formato in ['paisagem', 'retrato']) {
      final texto = textoPdf(await gerarEscalaPdf(
          cultos: [
            CultoEscalaPdf(
              rotulo: 'Culto 01',
              hora: '19h',
              nome: 'Celebração',
              ceia: false,
              funcoes: [
                FuncaoEscalaPdf('Vocal', ['Ana'])
              ],
              musicas: [],
              observacao: '${List.filled(100, 'Obs').join('\n')}\nFim da nota',
            )
          ],
          tipo: 'louvor',
          formato: formato,
          tituloMes: 'Dezembro/2026',
          igreja: 'Igreja São João',
          emissao: emissao));
      expect(texto, contains('Fim da nota'));
      expect(texto, contains('Ana'));
    }
  });

  test(
      'encaminhamento multilinha válido da ata continua fora da linha indivisível',
      () async {
    final texto = textoPdf(await gerarAtaPdf({
      'tipo': 'ministerio',
      'data': '2026-12-01',
      'status': 'rascunho',
      'encaminhamentos': [
        {
          'descricao':
              '${List.filled(100, 'a').join('\n')}\nÚltimo encaminhamento',
          'responsavel': 'Ana',
          'prazo': '2026-12-10',
          'concluido': false
        }
      ],
    }, igreja: 'Igreja São João', emissao: emissao));
    expect(texto, contains('Último encaminhamento'));
    expect(texto, contains('Ana'));
    expect(texto, contains('10/12/2026'));
  });

  test('inventário longo repete colunas e preserva última linha e valores',
      () async {
    final bytes = await gerarRelatorioPatrimonio([
      for (var i = 0; i < 160; i++) {...bem, 'codigo': 'PAT-$i'},
    ],
        igreja: 'Igreja São João',
        referencia: 'Infantil',
        filtros: 'Local: Salão',
        emissao: emissao,
        logo: logo);
    final texto = textoPdf(bytes);
    moldura(texto);
    expect('Aquisição (R\$)'.allMatches(texto).length, greaterThan(1));
    expect(texto, contains('PAT-159'));
    expect(texto, contains('R\$ 1.234,56'));
    expect(texto, contains('Disponível'));
    expect(latin1.decode(bytes),
        matches(RegExp(r'/Author\s*\(Igreja São João\)')));
  });

  test('escalas longas mantêm última pessoa e continuidade nos dois layouts',
      () async {
    for (final formato in ['paisagem', 'retrato']) {
      final texto = textoPdf(await gerarEscalaPdf(
          cultos: [
            for (var i = 0; i < 45; i++)
              CultoEscalaPdf(
                  rotulo: 'Culto $i',
                  hora: '19h',
                  nome: 'Celebração',
                  ceia: false,
                  funcoes: [
                    FuncaoEscalaPdf('Vocal', ['Pessoa completa $i'])
                  ],
                  musicas: [])
          ],
          tipo: 'louvor',
          formato: formato,
          tituloMes: 'Dezembro/2026',
          igreja: 'Igreja São João',
          emissao: emissao));
      expect(texto, contains('Pessoa completa 44'));
      expect('Dezembro/2026'.allMatches(texto).length, greaterThan(1));
      if (formato == 'paisagem') {
        expect('Músicas'.allMatches(texto).length, greaterThan(1));
      }
    }
  });

  test(
      'conferência preserva resultados, responsáveis, observações e assinaturas',
      () async {
    for (final estado in ['aberta', 'concluida']) {
      final texto = textoPdf(await gerarConferenciaPatrimonio({
        'id': 'CONF-001',
        'ministerioNome': 'Infantil',
        'local': 'Salão',
        'estado': estado,
        'autorNome': 'José',
        'criadoEm': '2026-11-30T10:00:00Z',
        'concluidaEm': '2026-12-01T10:00:00Z',
        'itens': [
          for (final resultado in ['presente', 'faltante', 'avariado', null])
            {
              ...bem,
              'resultado': resultado,
              'autorNome': 'Maria',
              'observacao': 'Conferir pés'
            }
        ],
      }, igreja: 'Igreja São João', emissao: emissao));
      for (final valor in [
        'CONF-001',
        'José',
        'Maria',
        'Conferir pés',
        'Presente',
        'Faltante',
        'Avariado',
        'Sem conferir',
        '1 sem conferir',
        'Responsável pela conferência',
        'Liderança do ministério',
        estado == 'aberta' ? 'ainda aberta' : 'concluída em'
      ]) {
        expect(texto, contains(valor));
      }
    }
  });

  test('ata longa preserva sigilo, estado, pauta, retificações e assinaturas',
      () async {
    final texto = textoPdf(await gerarAtaPdf({
      'tipo': 'ministerio',
      'numero': 12,
      'data': '2026-12-01',
      'ministerio': 'Infantil',
      'sigilosa': true,
      'status': 'aprovada',
      'aprovadaEm': '2026-12-01',
      'presidente': 'José',
      'secretario': 'Maria',
      'presentes': [
        {'nome': 'Márcia'}
      ],
      'ausentes': [
        {'nome': 'Pedro', 'justificativa': 'Viagem'}
      ],
      'pauta': [
        {
          'titulo': 'Orçamento',
          'discussao': 'Discussão registrada',
          'deliberacao': 'Aprovar despesas'
        }
      ],
      'encaminhamentos': [
        for (var i = 0; i < 80; i++)
          {
            'descricao': 'Tarefa $i',
            'responsavel': 'João',
            'prazo': '2026-12-10',
            'concluido': false
          }
      ],
      'observacoes': 'Observação final',
      'retificacoes': [
        {'em': '2026-12-01', 'por': 'Maria', 'texto': 'Retificação aprovada'}
      ],
    }, igreja: 'Igreja São João', emissao: emissao, logo: logo));
    moldura(texto);
    for (final valor in [
      'Documento sigiloso',
      'Aprovada em',
      'Márcia',
      'Pedro (Viagem)',
      'Discussão registrada',
      'Aprovar despesas',
      'Tarefa 79',
      'Observação final',
      'Retificação aprovada',
      'Presidência',
      'Secretaria'
    ]) {
      expect(texto, contains(valor));
    }
    expect('Responsável'.allMatches(texto).length, greaterThan(1));
  });

  test('bazar mantém todos os indicadores e seções', () async {
    final d = bazar();
    d['promocoes'] = [
      {
        'promocao': 'Natal solidário',
        'quantidade': 2,
        'totalCentavos': 1000,
        'descontoCentavos': 100
      }
    ];
    final texto = textoPdf(await gerarRelatorioBazarPdf(d,
        igreja: 'Igreja São João', emissao: emissao, logo: logo));
    for (final valor in [
      'Natal',
      '01/12/2026 a 02/12/2026',
      'Salão',
      'Arrecadado',
      'canceladas',
      'Ticket médio',
      'Peças vendidas',
      'Descontos de promoções',
      'Diferença de caixa',
      'Por forma de pagamento',
      'Por categoria',
      'Por dia',
      'Mais vendidos',
      'Por vendedor',
      'Promoções',
      'Natal solidário',
      'Caixas',
      'Baixas',
      'Comparativo das edições',
      'Estoque hoje:',
      'Doações recebidas'
    ]) {
      expect(texto, contains(valor));
    }
  });

  test('etiquetas preservam grade cheia/parcial e identificação compacta',
      () async {
    for (final quantidade in [24, 25]) {
      for (final bytes in [
        await gerarEtiquetasPdf([
          for (var i = 0; i < quantidade; i++)
            EtiquetaBazar(codigo: 'BZ-$i', nome: 'Camisa', precoCentavos: 1234)
        ], igreja: 'Igreja São João'),
        await gerarEtiquetasPatrimonio([
          for (var i = 0; i < quantidade; i++) {...bem, 'id': 'bem$i'}
        ], urlBase: 'https://igreja.test', igreja: 'Igreja São João'),
      ]) {
        final texto = textoPdf(bytes);
        expect('Igreja São João'.allMatches(texto).length, quantidade);
        expect(texto, isNot(contains('Página')));
        expect(
            RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length,
            quantidade == 24 ? 1 : 2);
      }
    }
  });

  test('operacionais incluem contexto, emissão com fuso e rodapé institucional',
      () async {
    for (final bytes in [
      await gerarEscalaPdf(
          cultos: [],
          tipo: 'louvor',
          formato: 'paisagem',
          tituloMes: 'Dezembro/2026',
          igreja: 'Igreja São João'),
      await gerarAtaPdf(
          {'tipo': 'ministerio', 'data': '2026-12-01', 'sigilosa': true},
          igreja: 'Igreja São João'),
      await gerarRelatorioBazarPdf(bazar(), igreja: 'Igreja São João'),
      await gerarRelatorioPatrimonio([bem], igreja: 'Igreja São João'),
      await gerarConferenciaPatrimonio({
        'itens': [bem],
        'ministerioNome': 'Infantil',
        'estado': 'aberta'
      }, igreja: 'Igreja São João'),
    ]) {
      moldura(textoPdf(bytes));
    }
  });

  test('certificado sem logo identifica igreja visível e continua cerimonial',
      () async {
    final texto = textoPdf(await gerarCertificadoBatismoPdf(
        nome: 'João da Silva',
        dataBatismo: '2026-12-01',
        igreja: 'Igreja São João',
        emissao: DateTime.utc(2026, 12, 1)));
    expect(texto, contains('Igreja São João'));
    expect(texto, contains('BATISMO'));
    expect(texto, isNot(contains('Uso interno')));
    expect(texto, isNot(contains('Página')));
  });
}
