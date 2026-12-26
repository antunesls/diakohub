import 'dart:convert';
import 'dart:io';

import 'package:diako_server/app.dart';
import 'package:diako_server/auth.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/cartazes.dart';
import 'package:diako_server/conversa_pastor.dart';
import 'package:diako_server/historico.dart';
import 'package:diako_server/holyrics.dart';
import 'package:diako_server/permissoes.dart';
import 'package:diako_server/store.dart';
import 'package:diako_server/usuarios.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Store store;
  late DateTime agora;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('diako_pastor');
    store = Store(p.join(tmp.path, 'data'));
    await store.carregar();
    agora = DateTime(2026, 12, 27, 19, 30);
  });
  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException {
      // Windows: pasta temporária ainda em uso.
    }
  });

  Future<Map<String, dynamic>> enviar(ConversaPastor c, String texto, {bool doTablet = false, bool urgente = false}) =>
      c.enviar(texto: texto, doTablet: doTablet, urgente: urgente, autorId: 'u1', autorNome: 'Marcos');

  group('conversa', () {
    test('chegou ao tablet e vista não se atropelam', () async {
      final c = ConversaPastor(store, () => agora);
      final m = await enviar(c, '  Faltam   5 minutos ', urgente: true);
      expect(m['texto'], 'Faltam 5 minutos');
      expect(m['urgente'], isTrue);
      await Future.wait([c.marcarVista(m['id'] as String), c.marcarRecebidas([m['id'] as String])]);
      final salva = store.buscar(ConversaPastor.colecao, m['id'] as String)!;
      expect(salva['entregueEm'], isNotNull);
      expect(salva['vistaEm'], isNotNull);
    });

    test('mensagem do tablet não é urgente nem pode ser marcada como vista', () async {
      final c = ConversaPastor(store, () => agora);
      final m = await enviar(c, 'Ok', doTablet: true, urgente: true);
      expect(m['urgente'], isFalse);
      await expectLater(c.marcarVista(m['id'] as String), throwsA(isA<NaoEncontrado>()));
    });

    test('recusa texto vazio ou longo demais', () async {
      final c = ConversaPastor(store, () => agora);
      await expectLater(enviar(c, '   '), throwsFormatException);
      await expectLater(enviar(c, 'a' * 121), throwsFormatException);
    });

    test('mostra só a do dia, mas não some na virada da meia-noite', () async {
      final c = ConversaPastor(store, () => agora);
      agora = DateTime(2026, 12, 31, 10);
      await enviar(c, 'de manhã');
      agora = DateTime(2026, 12, 31, 23, 50);
      await enviar(c, 'antes da virada');
      List<Object?> textos() => [for (final m in c.estado()['mensagens'] as List) (m as Map)['texto']];
      agora = DateTime(2027, 1, 1, 0, 10);
      expect(textos(), ['antes da virada']);
      agora = DateTime(2027, 1, 1, 9);
      expect(textos(), isEmpty);
    });

    test('apaga depois de 30 dias', () async {
      final c = ConversaPastor(store, () => agora);
      await enviar(c, 'velha');
      agora = agora.add(const Duration(days: 29));
      await enviar(c, 'nova');
      await c.apagarAntigas();
      expect(store.listar(ConversaPastor.colecao), hasLength(2));
      agora = agora.add(const Duration(days: 2));
      await c.apagarAntigas();
      expect([for (final m in store.listar(ConversaPastor.colecao)) m['texto']], ['nova']);
    });

    test('frases: sem repetidas; lista vazia volta às de fábrica', () async {
      final c = ConversaPastor(store, () => agora);
      expect(c.frases, ConversaPastor.frasesPadrao);
      expect(await c.salvarFrases(['Um', ' Um ', '', 'Dois']), ['Um', 'Dois']);
      expect(await c.salvarFrases([]), ConversaPastor.frasesPadrao);
    });

    test('o backup leva e valida a conversa', () async {
      final c = ConversaPastor(store, () => agora);
      await enviar(c, 'Faltam 5 minutos');
      final backup = Backup(pastaDados: store.pasta);
      expect(await backup.gerarZip(), isNotEmpty);
    });
  });

  test('só Administrador e Pastor têm a permissão de fábrica', () {
    expect([for (final x in PerfilPadrao.values) if (x.permissoes.contains(Permissao.falarComPastor)) x],
        [PerfilPadrao.administrador, PerfilPadrao.pastor]);
    for (final (metodo, rota) in [('GET', ''), ('POST', ''), ('POST', '/recebidas'), ('POST', '/x/vista'), ('PUT', '/frases')]) {
      expect(permissaoDaRota(metodo, 'api/conversa-pastor$rota'), Permissao.falarComPastor);
    }
  });

  group('API', () {
    late Handler handler;
    late HttpServer http;
    late String admin, midia;
    late Servidor servidor;

    Future<(int, dynamic)> chamar(String metodo, String caminho, {Object? json, String? token}) async {
      final r = await handler(Request(metodo, Uri.parse('http://localhost$caminho'),
          headers: {if (token != null) 'authorization': 'Bearer $token'}, body: json == null ? null : jsonEncode(json)));
      final texto = await r.readAsString();
      return (r.statusCode, texto.startsWith('{') ? jsonDecode(texto) : null);
    }

    setUp(() async {
      final usuarios = Usuarios(store.pasta);
      await usuarios.carregar();
      await usuarios.criar(nome: 'Mídia', login: 'midia', senha: 'senha-da-midia', perfil: Perfil.midia);
      final auth = Auth(senha: 'senha-forte', pastaDados: store.pasta, usuarios: usuarios);
      await auth.carregar();
      final web = Directory(p.join(tmp.path, 'web'))..createSync();
      servidor = Servidor(
        store: store,
        auth: auth,
        holyrics: HolyricsDireto(host: '127.0.0.1', porta: 1, token: 't'),
        cartazes: Cartazes(p.join(tmp.path, 'cartazes')),
        backup: Backup(pastaDados: store.pasta, pastaDestino: p.join(tmp.path, 'backup')),
        pastaWeb: web.path,
        urlOracao: 'http://localhost/oracao',
        cartazesNoHolyrics: false,
        historico: Historico(store.pasta),
        relogio: () => agora,
      );
      handler = servidor.handler;
      http = await io.serve(handler, '127.0.0.1', 0);
      Future<String> entrar(Map<String, String> dados) async =>
          (await chamar('POST', '/api/login', json: dados)).$2['token'] as String;
      admin = await entrar({'senha': 'senha-forte'});
      midia = await entrar({'usuario': 'midia', 'senha': 'senha-da-midia'});
    });
    tearDown(() => http.close(force: true));

    test('exige login e a permissão', () async {
      expect((await chamar('GET', '/api/conversa-pastor')).$1, 401);
      expect((await chamar('GET', '/api/conversa-pastor', token: midia)).$1, 403);
      expect((await chamar('POST', '/api/conversa-pastor', json: {'texto': 'Oi'}, token: midia)).$1, 403);
    });

    test('envia, recebe, vê e responde', () async {
      final (st, m) = await chamar('POST', '/api/conversa-pastor', json: {'texto': 'Faltam 5 minutos', 'urgente': true}, token: admin);
      expect(st, 201);
      expect((await chamar('POST', '/api/conversa-pastor/recebidas', json: {'ids': [m['id'], 'nao-existe']}, token: admin)).$1, 200);
      expect((await chamar('POST', '/api/conversa-pastor/${m['id']}/vista', token: admin)).$2['vistaEm'], isNotNull);
      await chamar('POST', '/api/conversa-pastor', json: {'texto': 'Ok', 'doTablet': true}, token: admin);
      final (_, estado) = await chamar('GET', '/api/conversa-pastor', token: admin);
      expect([for (final x in estado['mensagens'] as List) x['texto']], ['Faltam 5 minutos', 'Ok']);
      expect((await chamar('POST', '/api/conversa-pastor/nao-existe/vista', token: admin)).$1, 404);
      final (erro, corpo) = await chamar('POST', '/api/conversa-pastor', json: {'texto': ' '}, token: admin);
      expect((erro, corpo['erro']), (400, 'Escreva a mensagem.'));
    });

    test('mostra quando o tablet entra e sai; conta sem permissão não conta', () async {
      Future<WebSocket> abrir(String t, {bool tablet = true}) =>
          WebSocket.connect('ws://127.0.0.1:${http.port}/ws?token=$t${tablet ? '&cliente=tablet' : ''}');
      Future<void> esperar(bool valor) async {
        for (var i = 0; i < 100 && servidor.conversaPastor.tabletConectado != valor; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(servidor.conversaPastor.tabletConectado, valor);
      }

      final painel = await abrir(admin, tablet: false);
      final semPermissao = await abrir(midia);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(servidor.conversaPastor.tabletConectado, isFalse);
      final tablet = await abrir(admin);
      await esperar(true);
      await tablet.close();
      await esperar(false);
      await painel.close();
      await semPermissao.close();
    });
  });
}
