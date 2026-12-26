import 'dart:convert';
import 'dart:io';

import 'package:diako_core/diako_core.dart';
import 'package:diako_news/app_scope.dart';
import 'package:diako_news/data/agenda_repo.dart';
import 'package:diako_news/data/conta_repo.dart';
import 'package:diako_news/data/conversa_repo.dart';
import 'package:diako_news/data/escala_repo.dart';
import 'package:diako_news/data/mensagem_repo.dart';
import 'package:diako_news/data/motivo_repo.dart';
import 'package:diako_news/data/palavra_repo.dart';
import 'package:diako_news/data/recado_repo.dart';
import 'package:diako_news/data/settings.dart';
import 'package:diako_news/data/visita_repo.dart';
import 'package:diako_news/holyrics/agente_local.dart';
import 'package:diako_news/holyrics/holyrics_client.dart';
import 'package:diako_news/holyrics/status_controller.dart';
import 'package:diako_news/sync/server_api.dart';
import 'package:diako_news/sync/tempo_real.dart';
import 'package:flutter/material.dart';
import 'package:diako_news/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Servidor DiakoHub falso com um domingo típico: escala com Santa Ceia daqui a 30 min,
/// recados, motivos, visitantes de hoje e um evento na agenda. Holyrics sempre aceita.
class ServidorFalso {
  ServidorFalso(this.agora);

  final DateTime agora;

  /// Ações recebidas pelo Holyrics, na ordem (ex: "ShowQuickPresentation"), com o corpo de cada uma.
  final holyrics = <String>[];
  final corpos = <Map<String, dynamic>>[];

  /// Palavra escolhida no Modo Culto para cada dia (POST /api/palavras/escolha-dia).
  final escolhasPalavra = <String, String>{};

  /// Ações que o Holyrics recusa, como faz quando a imagem não está na pasta dele.
  final recusar = <String>{};

  /// O que o GetCurrentPresentation responde (null = nada no ar).
  Map<String, dynamic>? noAr;

  /// Simula o Holyrics confirmar que o slide em branco entrou no ar.
  bool confirmarSlide = false;

  /// Palavra pronta de hoje (null = o pastor não preparou texto).
  Palavra? palavra;

  /// Cultos extras de outras datas (respondem no /api/escalas/hoje?todos=1).
  List<Map<String, dynamic>> cultosExtras = [];

  /// Palavras prontas extras de outras datas (respondem no /api/palavras/hoje?data=...).
  List<Palavra> palavrasExtras = [];

  late final hoje = diaIso(agora);

  /// Escritas da área de Gestão (método + caminho) e seus corpos.
  final gestao = <String>[];
  final corposGestao = <Map<String, dynamic>>[];
  final bensCasa = <Map<String, dynamic>>[
    {'id': 'ar', 'codigo': 'PAT-0001', 'nome': 'Ar-condicionado', 'localAtual': 'Salão'},
  ];

  late final membros = [
    Membro(id: 'p1', nome: 'Ana Paula Souza', status: StatusMembro.membro, whatsapp: '11987654321',
        dia: 30, mes: 10, ministerios: ['Louvor'], cpf: '12345678900', conjugeId: 'p2',
        dataBatismo: '2019-08-11'),
    Membro(id: 'p2', nome: 'Jorge Souza', status: StatusMembro.membro, conjugeId: 'p1'),
    Membro(id: 'p3', nome: 'Caio Torres', status: StatusMembro.visitante),
  ];

  late final tarefasCasa = <Map<String, dynamic>>[
    {'id': 't1', 'registro': 'tarefa', 'tipo': 'pendencia', 'titulo': 'Trocar lâmpada do salão', 'local': 'Salão',
      'prazo': diaIso(agora.subtract(const Duration(days: 2))), 'prioridade': 'alta', 'responsavel': 'Sérgio',
      'estado': 'aberta', 'historico': []},
    {'id': 't2', 'registro': 'tarefa', 'tipo': 'compra', 'titulo': 'Café', 'local': '', 'prazo': diaIso(agora.add(const Duration(days: 20))),
      'prioridade': 'normal', 'responsavel': '', 'estado': 'aberta', 'historico': []},
  ];

  late final atasGestao = <Map<String, dynamic>>[
    {'id': 'a1', 'tipo': 'conselho', 'titulo': '', 'data': diaIso(agora.subtract(const Duration(days: 3))), 'numero': 4, 'ano': agora.year,
      'status': 'finalizada', 'sigilosa': false, 'presidente': 'Pr. Marcos', 'secretario': 'Ana Paula Souza',
      'presentes': [{'nome': 'Pr. Marcos'}, {'nome': 'Ana Paula Souza'}], 'ausentes': [],
      'pauta': [{'titulo': 'Reforma do telhado', 'discussao': 'Três orçamentos.', 'deliberacao': 'Aprovado o orçamento B.'}],
      'encaminhamentos': [{'id': 'e1', 'descricao': 'Contratar a empresa B', 'responsavel': 'Sérgio',
        'prazo': diaIso(agora.subtract(const Duration(days: 1))), 'concluido': false}],
      'anexos': [], 'retificacoes': []},
  ];

  late final recados = [
    Recado(id: 'r1', titulo: 'Aniversariantes da semana', texto: 'Ana Paula (30/10), Jorge (31/10), Débora (2/11)', categoria: Categoria.aniversario, fixo: true),
    Recado(id: 'r2', titulo: 'Retiro de Jovens 2026', texto: 'De 14 a 16/11 no Sítio Boa Esperança. Inscrições com a Larissa até 7/11.', categoria: Categoria.evento, ordem: 1),
    Recado(id: 'r3', titulo: 'Campanha do Quilo', texto: 'Traga 1 kg de alimento não perecível. Doações vão para 18 famílias do bairro.', ordem: 2),
    Recado(id: 'r4', titulo: 'Ensaio geral do louvor', texto: 'Sábado às 16h00. Todos os escalados para a Santa Ceia.', categoria: Categoria.evento, ordem: 3),
    Recado(id: 'r5', titulo: 'Escola Bíblica Dominical', texto: 'Nova classe de casais começa domingo às 9h00, na sala 3.', ordem: 4),
  ];

  late final motivos = [
    Motivo(id: 'm1', para: 'Sr. Antônio', motivo: 'Cirurgia do joelho na terça', status: StatusMotivo.aguardando),
    Motivo(id: 'm2', para: 'Família Duarte', motivo: 'Consolo pelo falecimento da avó'),
    Motivo(id: 'm3', para: 'Rafael', motivo: 'Emprego novo'),
    Motivo(id: 'm4', para: 'Igreja', motivo: 'Retiro de jovens'),
    Motivo(id: 'm5', para: 'Márcia', motivo: 'Saúde e recuperação'),
    Motivo(id: 'm6', para: 'Lúcia', motivo: 'Curada da pneumonia', status: StatusMotivo.atendido, atendidoEm: agora.subtract(const Duration(days: 3)), testemunho: 'Recebeu alta no sábado.'),
  ];

  Visita _visita(String id, String nome, {bool mencionar = true}) => Visita(
        id: id,
        membroId: 'p-$id',
        nome: nome,
        data: hoje,
        criadoEm: agora.subtract(const Duration(minutes: 10)),
        origem: OrigemVisita.recepcao,
        mencionar: mencionar,
      );

  late final visitas = [_visita('v1', 'Família Oliveira'), _visita('v2', 'Renata Campos'), _visita('v3', 'Caio Torres', mencionar: false)];

  late final culto = {
    'id': 'c1',
    'data': hoje,
    // Daqui a 30 min, mas sem passar da meia-noite: "00:10 de hoje" já ficou no passado
    // (o CI roda em UTC e falhava à noite). Perto da virada, o culto começa agora.
    'hora': _hhmm(agora.add(const Duration(minutes: 30)).day == agora.day ? agora.add(const Duration(minutes: 30)) : agora),
    'rotulo': 'Dom 02/11',
    'horaTexto': '19h',
    'nome': 'Culto da família',
    'ceia': true,
    'tema': 'Em memória de mim',
    'funcoes': {
      'pastoral': ['Direção', 'Pregação', 'Oração e ofertas', 'Santa Ceia'],
      'louvor': ['Ministro', 'Vocal', 'Teclado', 'Violão', 'Bateria', 'Técnico de som'],
    },
    'pastoral': {
      'Direção': [{'nome': 'Pra. Elaine'}],
      'Pregação': [{'nome': 'Pr. Marcos'}],
      'Oração e ofertas': [{'nome': 'Diác. Paulo'}],
      'Santa Ceia': [{'nome': 'Pr. Marcos'}, {'nome': 'Diác. Paulo'}],
    },
    'louvor': {
      'Ministro': [{'nome': 'Lucas'}],
      'Vocal': [{'nome': 'Júlia'}, {'nome': 'Thaís'}],
      'Teclado': [{'nome': 'Pedro'}],
      'Violão': [{'nome': 'André'}],
      'Bateria': [{'nome': 'Bruno'}],
      'Técnico de som': [{'nome': 'Sérgio'}],
    },
    'musicas': [
      {'titulo': 'Bondade de Deus', 'tom': 'G'},
      {'titulo': 'Grande é o Senhor', 'tom': 'D'},
      {'titulo': 'Ousado Amor', 'tom': 'A'},
      {'titulo': 'Tu és Santo', 'tom': 'E'},
    ],
  };

  late final evento = Evento(
    id: 'e1',
    titulo: 'Retiro de Jovens',
    inicio: DateTime(agora.year, agora.month, agora.day).add(const Duration(days: 12, hours: 8)),
    fim: DateTime(agora.year, agora.month, agora.day).add(const Duration(days: 14, hours: 18)),
    local: 'Sítio Boa Esperança',
  );

  /// Conversa com a equipe (GET/POST /api/conversa-pastor); [conversaForaDoAr] recusa os envios.
  final conversa = <Map<String, dynamic>>[];
  bool conversaForaDoAr = false;

  void equipeEscreve(String id, String texto, {bool urgente = false}) => conversa.add({
        'id': id, 'texto': texto, 'criadoEm': agora.toIso8601String(), 'autorNome': 'Marcos', 'urgente': urgente,
      });

  /// PNG que GET /api/qr-projetado devolve (null = 404, como sem o QR no servidor).
  List<int>? qrPng;

  http.Client get cliente => MockClient((req) async {
        final caminho = req.url.path;
        if (caminho == '/api/qr-projetado') {
          return qrPng == null ? http.Response('', 404) : http.Response.bytes(qrPng!, 200, headers: {'content-type': 'image/png'});
        }
        final Object? resposta = switch (caminho) {
          '/api/recados' => [for (final r in recados) r.toJson()],
          '/api/motivos' => [for (final m in motivos) m.toJson()],
          '/api/visitas' => [for (final v in visitas) v.toJson()],
          '/api/mensagens' => const [],
          '/api/conversa-pastor' when req.method == 'GET' => {'tabletConectado': true, 'mensagens': conversa},
          '/api/conversa-pastor' when !conversaForaDoAr => () {
              final c = Map<String, dynamic>.from(jsonDecode(req.body) as Map);
              final m = {'id': 'r${conversa.length}', 'criadoEm': agora.toIso8601String(), ...c};
              conversa.add(m);
              return m;
            }(),
          '/api/conversa-pastor/recebidas' => () {
              final ids = (jsonDecode(req.body) as Map)['ids'] as List;
              for (final m in conversa) {
                if (ids.contains(m['id'])) m['entregueEm'] = agora.toIso8601String();
              }
              return {'ok': true};
            }(),
          _ when caminho.startsWith('/api/conversa-pastor/') && !conversaForaDoAr => () {
              final m = conversa.firstWhere((m) => m['id'] == caminho.split('/')[3]);
              m['vistaEm'] = agora.toIso8601String();
              return m;
            }(),
          '/api/agenda' => {'configurada': true, 'eventos': [evento.toJson()]},
          '/api/escalas/hoje' => {
              'hoje': true,
              'cultos': req.url.queryParameters['todos'] == '1' ? [culto, ...cultosExtras] : [culto],
            },
          '/api/palavras/hoje' => () {
              final dia = req.url.queryParameters['data'] ?? hoje;
              final todasProntas = [if (palavra != null) palavra!, ...palavrasExtras].where((p) => p.pronta).toList();
              final prontas = todasProntas.where((p) => p.data == dia).toList();
              if (req.url.queryParameters['listar'] == '1') {
                return {'palavras': [for (final p in prontas) {'id': p.id, 'titulo': p.titulo}]};
              }
              final id = req.url.queryParameters['id'];
              final salva = id == null ? escolhasPalavra[dia] : null;
              final p = id == null
                  ? (todasProntas.where((p) => p.id == salva).firstOrNull ?? prontas.firstOrNull)
                  : todasProntas.where((p) => p.id == id).firstOrNull;
              return {'palavra': p == null ? null : PalavraDoCulto.de(p).toJson()};
            }(),
          '/api/palavras/prontas' => () {
              final busca = (req.url.queryParameters['busca'] ?? '').toLowerCase();
              final todas = [if (palavra != null) palavra!, ...palavrasExtras].where((p) => p.pronta);
              return {
                'palavras': [
                  for (final p in todas.where((p) => p.titulo.toLowerCase().contains(busca)))
                    {'id': p.id, 'titulo': p.titulo, 'data': p.data, 'serie': '', 'autorNome': p.autorNome, 'minutos': p.minutos},
                ],
              };
            }(),
          '/api/palavras/escolha-dia' => () {
              final c = Map<String, dynamic>.from(jsonDecode(req.body) as Map);
              final dia = c['data'] as String;
              final id = c['id'] as String;
              if (id.isEmpty) {
                escolhasPalavra.remove(dia);
              } else {
                escolhasPalavra[dia] = id;
              }
              return {'data': dia, 'palavraId': id};
            }(),
          '/api/estado' => {'qrHolyrics': 'DiakoNews/qr.png', 'qrMensagensHolyrics': 'DiakoNews/qr-mensagens.png', 'qrPixHolyrics': 'DiakoNews/qr-pix.png'},
          '/api/projetar/boas-vindas' => {'status': 'ok'},
          '/api/membros' => [for (final m in membros) m.toJson()],
          '/api/certificado/config' when req.method == 'GET' =>
            {'pastor': 'Pr. Marcos', 'cargo': 'Pastor', 'assinatura': false, 'carimbo': false},
          _ when caminho.startsWith('/api/certificado/') => () {
              gestao.add('${req.method} $caminho');
              corposGestao.add(req.body.isEmpty ? {} : Map<String, dynamic>.from(jsonDecode(req.body) as Map));
              return <String, dynamic>{'ok': true};
            }(),
          '/api/casa' when req.method == 'GET' => {'tarefas': tarefasCasa, 'rotinas': const []},
          '/api/casa/responsaveis' => const ['Administrador', 'Sérgio'],
          '/api/casa/bens' => bensCasa,
          '/api/atas' when req.method == 'GET' => atasGestao,
          _ when caminho.startsWith('/api/casa/') || caminho.startsWith('/api/atas/') => () {
              gestao.add('${req.method} $caminho');
              corposGestao.add(req.body.isEmpty ? {} : Map<String, dynamic>.from(jsonDecode(req.body) as Map));
              return <String, dynamic>{'ok': true};
            }(),
          _ when caminho.startsWith('/api/holyrics/') => () {
              holyrics.add(caminho.substring('/api/holyrics/'.length));
              corpos.add(req.body.isEmpty ? {} : Map<String, dynamic>.from(jsonDecode(req.body) as Map));
              if (recusar.contains(holyrics.last)) return {'status': 'error', 'error': 'file not found'};
              if (confirmarSlide && holyrics.last == 'ShowQuickPresentation') {
                noAr = {'type': 'quick_presentation', 'name': ''};
              }
              return {'status': 'ok', 'data': holyrics.last == 'GetCurrentPresentation' ? noAr : null};
            }(),
          _ => null,
        };
        if (resposta == null) return http.Response('{"erro":"não encontrado"}', 404);
        return http.Response.bytes(utf8.encode(jsonEncode(resposta)), 200);
      });
}

/// Monta o AppScope de verdade sobre o [ServidorFalso], já sincronizado. Rodar dentro de `tester.runAsync`.
Future<AppScope> montarApp(ServidorFalso servidor, Directory pasta, Widget home) async {
  SharedPreferences.setMockInitialValues({'servidor': 'http://srv:8080', 'sessao': 's'});
  final settings = AppSettings(await SharedPreferences.getInstance());
  final projecao = ValueNotifier<bool>(true);
  final api = ServerApi(() => ServidorConfig(base: settings.servidor, sessao: settings.sessao),
      httpClient: servidor.cliente, projecaoAtiva: () => projecao.value);
  Future<File> arquivo(String nome) async => File('${pasta.path}/$nome');
  final repo = RecadoRepo(api: api, cache: () => arquivo('recados.json'));
  final motivos = MotivoRepo(api: api, cache: () => arquivo('motivos.json'));
  final agenda = AgendaRepo(api: api, cache: () => arquivo('agenda.json'));
  final escalas = EscalaRepo(api: api, cache: () => arquivo('escala.json'));
  final mensagens = MensagemRepo(api: api, cache: () => arquivo('mensagens.json'));
  final visitas = VisitaRepo(api: api, cache: () => arquivo('visitas.json'));
  final conta = ContaRepo(api: api, cache: () => arquivo('conta.json'));
  final palavra = PalavraRepo(api: api, cache: () => arquivo('palavra.json'));
  final conversa = ConversaRepo(api: api);
  await Future.wait([repo.sincronizar(), motivos.sincronizar(), agenda.sincronizar(), escalas.sincronizar(), mensagens.sincronizar(), visitas.sincronizar(), palavra.sincronizar(), conversa.sincronizar()]);
  final client = HolyricsClient(api, local: AgenteLocal(() => (base: '', token: '')), projecao: projecao);
  final status = StatusController(client);
  await status.atualizar();
  return AppScope(
    repo: repo,
    motivos: motivos,
    agenda: agenda,
    escalas: escalas,
    palavra: palavra,
    mensagens: mensagens,
    visitas: visitas,
    conta: conta,
    conversa: conversa,
    settings: settings,
    api: api,
    client: client,
    agenteLocal: AgenteLocal(() => (base: '', token: '')),
    status: status,
    tempoReal: TempoReal(api, aoMudar: (_) {}, aoReconectar: () {}),
    projecao: projecao,
    // O mesmo MaterialApp do app (tema e o desconto da barra de navegação).
    child: DiakoNewsApp(home: home),
  );
}
