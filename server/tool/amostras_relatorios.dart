import 'dart:io';
import 'dart:typed_data';

import 'package:diako_core/diako_core.dart';
import 'package:diako_server/ata_pdf.dart';
import 'package:diako_server/bazar_pdf.dart';
import 'package:diako_server/certificado_pdf.dart';
import 'package:diako_server/escala_pdf.dart';
import 'package:diako_server/membros_pdf.dart';
import 'package:diako_server/patrimonio_pdf.dart';

/// Amostras sintéticas para homologação visual, sem ler dados/configurações reais.
Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
        'Uso: dart run tool/amostras_relatorios.dart <pasta-de-saida>');
    exitCode = 64;
    return;
  }
  final destino = Directory(args.single)..createSync(recursive: true);
  final logo = File('web/logo.png').readAsBytesSync();
  final emissao = DateTime.utc(2026, 12, 1, 15, 30);
  const igreja = 'Igreja Diakonia Tulipas';
  Future<void> salvar(String nome, Future<Uint8List> dados) async {
    final arquivo = File('${destino.path}/$nome.pdf');
    if (arquivo.existsSync())
      throw StateError('A amostra já existe: ${arquivo.path}');
    await arquivo.writeAsBytes(await dados);
    stdout.writeln(arquivo.path);
  }

  final cultos = [
    for (var i = 0; i < 35; i++)
      CultoEscalaPdf(
        rotulo: 'Culto ${i + 1}',
        hora: '19h',
        nome: 'Celebração',
        ceia: i == 0,
        funcoes: [
          FuncaoEscalaPdf('Ministro', ['Ana Conceição']),
          FuncaoEscalaPdf('Vocal', ['Maria de Albuquerque', 'João Gonçalves'])
        ],
        musicas: [MusicaEscalaPdf('Santo', 'Bb', 'D')],
        observacao: i == 0
            ? '${List.filled(100, 'Obs').join('\n')}\nFim da nota da escala'
            : 'Ensaio no sábado às 17h.',
      )
  ];
  for (final formato in ['paisagem', 'retrato']) {
    await salvar(
        'escala-$formato',
        gerarEscalaPdf(
            cultos: cultos,
            tipo: 'louvor',
            formato: formato,
            tituloMes: 'dezembro de 2026',
            igreja: igreja,
            emissao: emissao,
            logo: logo));
  }
  await salvar(
      'ata',
      gerarAtaPdf({
        'tipo': 'ministerio',
        'ministerio': 'Louvor',
        'data': '2026-12-01',
        'numero': 1,
        'ano': 2026,
        'status': 'aprovada',
        'aprovadaEm': '2026-12-01',
        'sigilosa': true,
        'presidente': 'Ana',
        'secretario': 'João',
        'presentes': [
          {'nome': 'Ana'},
          {'nome': 'João'}
        ],
        'pauta': [
          for (var i = 0; i < 35; i++)
            {
              'titulo': 'Pauta ${i + 1}',
              'discussao':
                  'Planejamento das atividades e cuidados com a equipe.',
              'deliberacao': 'Aprovado o encaminhamento.'
            }
        ],
        'encaminhamentos': [
          {
            'descricao':
                '${List.filled(100, 'a').join('\n')}\nÚltimo encaminhamento',
            'responsavel': 'Ana',
            'prazo': '2026-12-10',
            'concluido': false
          }
        ],
        'retificacoes': [],
      }, igreja: igreja, logo: logo, emissao: emissao));
  final bazar = <String, dynamic>{
    'edicao': {
      'nome': 'Bazar de Natal',
      'inicio': '2026-12-01',
      'fim': '2026-12-02',
      'local': 'Salão'
    },
    'totalCentavos': 120000,
    'vendas': 120,
    'canceladas': 1,
    'ticketMedioCentavos': 1000,
    'pecasVendidas': 120,
    'descontosCentavos': 100,
    'diferencaCaixasCentavos': -50,
    'estoqueHoje': {'pecas': 20, 'valorCentavos': 20000},
    'doacoes': {'quantidade': 10},
    'porForma': {'pix': 120000},
    for (final chave in [
      'porCategoria',
      'porDia',
      'porVendedor',
      'promocoes',
      'caixas',
      'baixas',
      'comparativo'
    ])
      chave: <Map<String, dynamic>>[],
    'maisVendidos': [
      for (var i = 0; i < 120; i++)
        {
          'codigo': 'BZ-$i',
          'nome': 'Livro de amostra $i',
          'quantidade': 1,
          'totalCentavos': 1000
        }
    ],
  };
  await salvar(
      'bazar',
      gerarRelatorioBazarPdf(bazar,
          igreja: igreja, emissao: emissao, logo: logo));
  final bens = [
    for (var i = 0; i < 120; i++)
      <String, dynamic>{
        'id': 'bem$i',
        'codigo': 'PAT-${i.toString().padLeft(4, '0')}',
        'nome': 'Mesa dobrável $i',
        'ministerioId': 'infantil',
        'ministerioNome': 'Infantil',
        'quantidade': 2,
        'localAtual': 'Salão',
        'estado': 'disponivel',
        'valorCentavos': 123456,
      }
  ];
  await salvar(
      'patrimonio',
      gerarRelatorioPatrimonio(bens,
          igreja: igreja,
          filtros: 'Ministério: Infantil · Situação: Disponível',
          emissao: emissao,
          logo: logo));
  await salvar(
      'conferencia',
      gerarConferenciaPatrimonio({
        'id': 'CONF-001',
        'ministerioNome': 'Infantil',
        'local': 'Salão',
        'estado': 'aberta',
        'criadoEm': '2026-12-01T10:00:00Z',
        'autorNome': 'Ana',
        'itens': [
          for (final b in bens)
            {
              ...b,
              'resultado': 'presente',
              'autorNome': 'Ana',
              'conferidoEm': '2026-12-01T11:00:00Z',
              'observacao': b['id'] == 'bem0'
                  ? '${List.filled(100, 'Observação.').join('\n')}\nÚltima observação preservada'
                  : 'Conferido sem avarias.'
            }
        ],
      }, igreja: igreja, emissao: emissao, logo: logo));
  final membros = [
    for (var i = 0; i < 120; i++)
      Membro.fromJson({
        'id': 'm$i',
        'nome': 'Ana Conceição de Albuquerque $i',
        'dia': 18,
        'mes': 11,
        'ano': 1990,
        'status': 'membro',
        'ministerios': ['Louvor'],
        'email': 'ana$i@example.test',
        'telefone': '11999999999',
        'cidade': 'São Paulo',
        'estado': 'SP',
      })
  ];
  await salvar(
      'membros',
      gerarRelatorioMembrosPdf(membros,
          igreja: igreja,
          filtros: 'Todos os registros autorizados',
          emissao: emissao,
          logo: logo));
  await salvar(
      'membros-vazio-sem-logo',
      gerarRelatorioMembrosPdf([],
          igreja: igreja, filtros: 'Busca sem resultados', emissao: emissao));
  await salvar(
      'termo',
      gerarTermoMembroPdf(membros.first,
          igreja: igreja,
          texto: List.filled(45,
                  'Texto de exemplo para homologação. Não é o termo jurídico da igreja.')
              .join('\n'),
          versao: 1,
          emissao: emissao,
          logo: logo));
  await salvar(
      'certificado-sem-logo',
      gerarCertificadoBatismoPdf(
          nome: 'Ana Conceição de Albuquerque',
          dataBatismo: '2026-11-18',
          igreja: igreja,
          emissao: emissao,
          pastor: 'Pr. João',
          fontes: FontesCertificado.carregar('web/fontes-certificado')));
  await salvar(
      'etiquetas-bazar',
      gerarEtiquetasPdf([
        for (var i = 0; i < 25; i++)
          EtiquetaBazar(
              codigo: 'BZ-${i.toString().padLeft(4, '0')}',
              nome: 'Livro de amostra $i',
              precoCentavos: 1250)
      ], igreja: igreja, rodape: 'Bazar de Natal'));
  await salvar(
      'etiquetas-patrimonio',
      gerarEtiquetasPatrimonio(bens.take(25).toList(),
          urlBase: 'https://igreja.example', igreja: igreja));
}
