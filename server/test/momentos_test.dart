import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:diako_server/app.dart';
import 'package:diako_server/auth.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/cartazes.dart';
import 'package:diako_server/config.dart';
import 'package:diako_server/configuracoes.dart';
import 'package:diako_server/historico.dart';
import 'package:diako_server/holyrics.dart';
import 'package:diako_server/momentos.dart';
import 'package:diako_server/permissoes.dart';
import 'package:diako_server/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

Uint8List jpeg(int largura, int altura) {
  final imagem = img.Image(width: largura, height: altura);
  img.fill(imagem, color: img.ColorRgb8(30, 95, 91));
  return img.encodeJpg(imagem);
}

/// Começo de um MP4 (caixa ftyp) seguido de [tamanho] bytes de enchimento.
Uint8List mp4([int tamanho = 3000]) => Uint8List.fromList([
      0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D, // ....ftypisom
      for (var i = 0; i < tamanho; i++) i % 251,
    ]);

void main() {
  test('tipo de vídeo pelo começo do arquivo', () {
    expect(Momentos.tipoVideo(mp4(0)), 'mp4');
    expect(Momentos.tipoVideo([0x1A, 0x45, 0xDF, 0xA3, 1, 2]), 'webm');
    expect(Momentos.tipoVideo(jpeg(10, 10)), isNull);
  });

  test('nomes de arquivo aceitos', () {
    expect(Momentos.nomeValido('0123456789abcdef0123.jpg'), isTrue);
    expect(Momentos.nomeValido('0123456789abcdef0123-m.jpg'), isTrue);
    expect(Momentos.nomeValido('0123456789abcdef0123.mp4'), isTrue);
    expect(Momentos.nomeValido('0123456789abcdef0123.webm'), isTrue);
    expect(Momentos.nomeValido('0123456789abcdef0123.mp4.parcial'), isFalse);
    expect(Momentos.nomeValido('../momentos.json'), isFalse);
  });

  test('faixa: só ativos com mídia, dos últimos 30 dias, mais recentes primeiro', () {
    final midia = [{'id': 'x'}];
    final todos = [
      {'id': 'velho', 'data': '2026-11-12', 'midias': midia},
      {'id': 'limite', 'data': '2026-11-13', 'midias': midia},
      {'id': 'hoje', 'data': '2026-12-13', 'midias': midia},
      {'id': 'futuro', 'data': '2026-12-14', 'midias': midia},
      {'id': 'vazio', 'data': '2026-12-10', 'midias': []},
      {'id': 'oculto', 'data': '2026-12-10', 'ativo': false, 'midias': midia},
      {'id': 'meio', 'data': '2026-12-01', 'midias': midia},
    ];
    expect(momentosDaFaixa(todos, DateTime(2026, 12, 13, 22)).map((m) => m['id']), ['hoje', 'meio', 'limite']);
  });

  test('perfis de fábrica com galeria ganham momentos', () {
    expect(PerfilPadrao.midia.permissoes, contains(Permissao.momentos));
    expect(permissaoDaRota('POST', 'api/momentos/abc/midias'), Permissao.momentos);
  });

  group('servidor', () {
    late Directory tmp;
    late Store store;
    late Handler handler;
    late String token;
    late String pastaDados;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('diako_momentos');
      final config = Config.lerJson('{"senhaAdmin":"senha-teste"}', pastaBase: tmp.path);
      pastaDados = config.pastaDados;
      store = Store(config.pastaDados);
      await store.carregar();
      final cfg = await Configuracoes.carregar(config, urlDetectada: 'http://192.168.0.10:8080');
      final auth = Auth(conferirSenha: cfg.conferirSenha, pastaDados: config.pastaDados);
      final backup = Backup(pastaDados: config.pastaDados, configuracoes: cfg.publicas);
      final web = Directory(p.join(tmp.path, 'web'))..createSync();
      handler = Servidor(
        store: store,
        auth: auth,
        holyrics: HolyricsDireto(host: 'h', porta: 1, token: 't', cliente: MockClient((_) async => http.Response('{}', 200))),
        cartazes: Cartazes(config.pastaCartazes),
        backup: backup,
        pastaWeb: web.path,
        urlOracao: cfg.urlOracao,
        cartazesNoHolyrics: false,
        historico: Historico(config.pastaDados),
        cfg: cfg,
        relogio: () => DateTime(2026, 12, 13, 10),
        restauracao: Restauracao(
            store: store, backup: backup, pastaDados: config.pastaDados, pastaCartazes: config.pastaCartazes),
      ).handler;
      final r = await handler(Request('POST', Uri.parse('http://x/api/login'), body: jsonEncode({'senha': 'senha-teste'})));
      token = (jsonDecode(await r.readAsString()) as Map)['token'] as String;
    });
    tearDown(() async {
      await store.fechar();
      await tmp.delete(recursive: true);
    });

    Future<(int, dynamic, Map<String, String>)> chamar(String metodo, String caminho,
        {Object? json, List<int>? bytes, bool login = true, Map<String, String> headers = const {}}) async {
      final r = await handler(Request(metodo, Uri.parse('http://x$caminho'),
          headers: {
            if (login) 'authorization': 'Bearer $token',
            if (json != null) 'content-type': 'application/json',
            ...headers,
          },
          body: bytes ?? (json == null ? null : jsonEncode(json))));
      final corpo = await r.read().expand((b) => b).toList();
      final texto = utf8.decode(corpo, allowMalformed: true);
      return (r.statusCode, texto.startsWith('{') || texto.startsWith('[') ? jsonDecode(texto) : corpo, r.headers);
    }

    Future<List> faixa() async => (await chamar('GET', '/api/public/inicio', login: false)).$2['momentos'] as List;

    test('criar, enviar foto e vídeo, legendar, ordenar, ocultar e excluir', () async {
      expect((await chamar('POST', '/api/momentos', json: {'titulo': 'X', 'data': '2026-12-13'}, login: false)).$1, 401);
      expect((await chamar('POST', '/api/momentos', json: {'titulo': ' ', 'data': '2026-12-13'})).$1, 400);
      expect((await chamar('POST', '/api/momentos', json: {'titulo': 'Batismo', 'data': '2026-02-30'})).$1, 400);

      var (st, m, _) = await chamar('POST', '/api/momentos', json: {'titulo': ' Batismo ', 'data': '2026-12-13'});
      expect(st, 201);
      expect(m['titulo'], 'Batismo');
      final id = m['id'];
      expect(await faixa(), isEmpty, reason: 'sem mídia não aparece');

      expect((await chamar('POST', '/api/momentos/$id/midias', bytes: utf8.encode('não é nada'))).$1, 400);

      final (stFoto, foto, _) = await chamar('POST', '/api/momentos/$id/midias?legenda=Nas%20%C3%A1guas', bytes: jpeg(2400, 1600));
      expect(stFoto, 201);
      expect(foto['tipo'], 'foto');
      expect(foto['largura'], 1920);
      expect(foto['legenda'], 'Nas águas');

      final (stVideo, video, _) = await chamar('POST', '/api/momentos/$id/midias?duracao=12.34', bytes: mp4());
      expect(stVideo, 201, reason: '$video');
      expect(video['tipo'], 'video');
      expect(video['duracao'], 12.3);
      expect(video['arquivo'], endsWith('.mp4'));

      // Capa do vídeo (quadro tirado no navegador); foto não tem capa.
      expect((await chamar('PUT', '/api/momentos/$id/midias/${foto['id']}/capa', bytes: jpeg(100, 100))).$1, 400);
      final (stCapa, comCapa, _) = await chamar('PUT', '/api/momentos/$id/midias/${video['id']}/capa', bytes: jpeg(1280, 720));
      expect(stCapa, 200);
      final capa1 = comCapa['capa'] as String;
      final (_, comCapa2, _) = await chamar('PUT', '/api/momentos/$id/midias/${video['id']}/capa', bytes: jpeg(1280, 720));
      expect(File(p.join(pastaDados, 'momentos', capa1)).existsSync(), isFalse, reason: 'a capa antiga sai');

      var publico = await faixa();
      expect(publico.single['titulo'], 'Batismo');
      expect((publico.single['midias'] as List).map((x) => x['tipo']), ['foto', 'video']);
      expect(publico.single['midias'][1]['capa'], '/momentos/${comCapa2['capa']}');
      expect(publico.single['midias'][0].containsKey('arquivo'), isFalse);

      expect((await chamar('PUT', '/api/momentos/$id/midias/${foto['id']}', json: {'legenda': 'Oração'})).$1, 200);
      await chamar('PUT', '/api/momentos/$id/ordem', json: [video['id'], foto['id']]);
      publico = await faixa();
      expect((publico.single['midias'] as List).map((x) => x['legenda']), ['', 'Oração']);

      await chamar('PUT', '/api/momentos/$id', json: {'ativo': false});
      expect(await faixa(), isEmpty);
      final (_, lista, _) = await chamar('GET', '/api/momentos');
      expect((lista as List).single['naFaixa'], isFalse);
      await chamar('PUT', '/api/momentos/$id', json: {'ativo': true, 'data': '2026-10-01'});
      expect(await faixa(), isEmpty, reason: 'mais de 30 dias: só no arquivo do painel');

      (st, _, _) = await chamar('DELETE', '/api/momentos/$id/midias/${foto['id']}');
      expect(st, 200);
      expect(File(p.join(pastaDados, 'momentos', foto['arquivo'] as String)).existsSync(), isFalse);
      expect(File(p.join(pastaDados, 'momentos', foto['miniatura'] as String)).existsSync(), isFalse);

      (st, _, _) = await chamar('DELETE', '/api/momentos/$id');
      expect(st, 200);
      expect(File(p.join(pastaDados, 'momentos', video['arquivo'] as String)).existsSync(), isFalse);
      expect(File(p.join(pastaDados, 'momentos', comCapa2['capa'] as String)).existsSync(), isFalse);
    });

    test('vídeo é servido com Range (Safari)', () async {
      final (_, m, _) = await chamar('POST', '/api/momentos', json: {'titulo': 'Culto', 'data': '2026-12-13'});
      final bytes = mp4(5000);
      final (_, v, _) = await chamar('POST', '/api/momentos/${m['id']}/midias', bytes: bytes);
      final url = v['url'] as String;

      final (st, tudo, h) = await chamar('GET', url, login: false);
      expect(st, 200);
      expect(h['content-type'], 'video/mp4');
      expect(h['accept-ranges'], 'bytes');
      expect((tudo as List<int>).length, bytes.length);

      final (st2, parte, h2) = await chamar('GET', url, login: false, headers: {'range': 'bytes=0-1'});
      expect(st2, 206);
      expect(parte, [0, 0]);
      expect(h2['content-range'], 'bytes 0-1/${bytes.length}');

      final (st3, fim, _) = await chamar('GET', url, login: false, headers: {'range': 'bytes=-3'});
      expect(st3, 206);
      expect(fim, bytes.sublist(bytes.length - 3));

      expect((await chamar('GET', url, login: false, headers: {'range': 'bytes=999999-'})).$1, 416);
      expect((await chamar('GET', '/momentos/..%2Fmomentos.json', login: false)).$1, 404);
    });

    test('link compartilhado traz a prévia (Open Graph) do momento', () async {
      File(p.join(tmp.path, 'web', 'inicio.html'))
          .writeAsStringSync('<!doctype html><html><head><title>Igreja</title></head><body></body></html>');
      final (_, m, _) = await chamar('POST', '/api/momentos', json: {'titulo': 'Café & "comunhão"', 'data': '2026-12-13'});
      await chamar('POST', '/api/momentos/${m['id']}/midias', bytes: jpeg(1600, 1200));
      await chamar('POST', '/api/momentos/${m['id']}/midias', bytes: jpeg(800, 600));

      final (st, html, h) = await chamar('GET', '/?momento=${m['id']}', login: false);
      expect(st, 200);
      expect(h['content-type'], startsWith('text/html'));
      final texto = utf8.decode(html as List<int>);
      expect(texto, contains('<meta property="og:title" content="Café &amp; &quot;comunhão&quot;">'));
      expect(texto, contains('2 fotos · 13/12/2026'));
      expect(texto, contains('og:image" content="http://192.168.0.10:8080/momentos/${m['id']}/previa.jpg"'));
      expect(texto, contains('<title>Café &amp; &quot;comunhão&quot; · '));
      // No começo do <head>: o WhatsApp no celular só lê o início da página.
      expect(texto.indexOf('og:image'), lessThan(texto.indexOf('<title>')));

      final (stImg, previa, hImg) = await chamar('GET', '/momentos/${m['id']}/previa.jpg', login: false);
      expect(stImg, 200);
      expect(hImg['content-type'], 'image/jpeg');
      final imagem = img.decodeJpg(Uint8List.fromList(previa as List<int>))!;
      expect((imagem.width, imagem.height), (larguraPrevia, alturaPrevia));

      // Sem momento (ou momento oculto): prévia da igreja, sem o título do momento.
      await chamar('PUT', '/api/momentos/${m['id']}', json: {'ativo': false});
      final (_, semMomento, _) = await chamar('GET', '/?momento=${m['id']}', login: false);
      expect(utf8.decode(semMomento as List<int>), isNot(contains('Café')));
      expect(utf8.decode(semMomento), contains('og:title'));
      expect((await chamar('GET', '/momentos/${m['id']}/previa.jpg', login: false)).$1, 404);
    });

    test('páginas públicas têm prévia genérica com a imagem padrão (logo ou carrossel)', () async {
      final web = p.join(tmp.path, 'web');
      File(p.join(web, 'oracao.html')).writeAsStringSync('<html><head><title>Pedido — X</title></head></html>');
      File(p.join(web, 'ajuda-x.html')).writeAsStringSync('<html><head><title>Ajuda nova — DiakoHub</title></head></html>');
      final logo = img.Image(width: 400, height: 80, numChannels: 4);
      img.fill(logo, color: img.ColorRgba8(255, 255, 255, 255));
      File(p.join(web, 'logo-claro.png')).writeAsBytesSync(img.encodePng(logo));

      final oracao = utf8.decode((await chamar('GET', '/oracao', login: false)).$2 as List<int>);
      expect(oracao, contains('<meta property="og:title" content="Pedido de oração">'));
      expect(oracao, contains('og:image" content="http://192.168.0.10:8080/previa.jpg"'));
      expect(oracao, contains('<meta property="og:image:width" content="1200">'));
      expect(oracao, contains('summary_large_image'));

      // Sem carrossel: o logo sobre o fundo escuro.
      final (st, logoPrevia, h) = await chamar('GET', '/previa.jpg', login: false);
      expect(st, 200);
      expect(h['content-type'], 'image/jpeg');
      final imagem = img.decodeJpg(Uint8List.fromList(logoPrevia as List<int>))!;
      expect((imagem.width, imagem.height), (larguraPrevia, alturaPrevia));
      expect(imagem.getPixel(5, 5).r, lessThan(40));
      expect(imagem.getPixel(600, 315).r, greaterThan(200));

      // Com carrossel: a primeira foto.
      final foto = img.Image(width: 1600, height: 900);
      img.fill(foto, color: img.ColorRgb8(200, 30, 30));
      expect((await chamar('POST', '/api/galeria', bytes: img.encodeJpg(foto))).$1, anyOf(200, 201));
      final carrossel = img.decodeJpg(Uint8List.fromList((await chamar('GET', '/previa.jpg', login: false)).$2 as List<int>))!;
      expect(carrossel.getPixel(5, 5).r, greaterThan(150));
      expect(carrossel.getPixel(5, 5).g, lessThan(80));

      expect(utf8.decode((await chamar('GET', '/ajuda-x-inexistente', login: false)).$2 as List<int>), isNot(contains('og:')));
      expect(tituloDaPagina(File(p.join(web, 'ajuda-x.html')).readAsStringSync()), 'Ajuda nova');
    });

    test('devocional publicado e inscrição aberta têm prévia própria', () async {
      final web = p.join(tmp.path, 'web');
      File(p.join(web, 'devocional.html')).writeAsStringSync('<html><head><title>Devocionais</title></head></html>');
      File(p.join(web, 'inscricao.html')).writeAsStringSync('<html><head><title>Inscrição</title></head></html>');

      final (st, d, _) = await chamar('POST', '/api/devocionais', json: {
        'titulo': 'Caminhar juntos', 'autorNome': 'Ana', 'data': '2026-12-10', 'tema': 'casais', 'referencia': 'Ec 4:9',
        'texto': 'Reflexão', 'aplicacao': 'Conversar', 'oracao': 'Senhor, guia-nos.', 'status': 'rascunho',
      });
      expect(st, 201, reason: '$d');
      final id = d['id'] as String;
      expect((await chamar('POST', '/api/devocionais/$id/foto', bytes: jpeg(1200, 1200))).$1, 200);

      String pagina(List<int> b) => utf8.decode(b);
      // Rascunho: só a prévia genérica.
      var html = pagina((await chamar('GET', '/devocional?id=$id', login: false)).$2 as List<int>);
      expect(html, isNot(contains('Caminhar juntos')));
      expect((await chamar('GET', '/devocional/$id/previa.jpg', login: false)).$1, 404);

      expect((await chamar('PUT', '/api/devocionais/$id', json: {'status': 'publicado'})).$1, 200);
      html = pagina((await chamar('GET', '/devocional?id=$id', login: false)).$2 as List<int>);
      expect(html, contains('<meta property="og:title" content="Caminhar juntos">'));
      expect(html, contains('Ec 4:9 · Devocional por Ana · '));
      expect(html, contains('og:image" content="http://192.168.0.10:8080/devocional/$id/previa.jpg"'));
      final (stImg, previa, _) = await chamar('GET', '/devocional/$id/previa.jpg', login: false);
      expect(stImg, 200);
      final imagem = img.decodeJpg(Uint8List.fromList(previa as List<int>))!;
      expect((imagem.width, imagem.height), (larguraPrevia, alturaPrevia));

      await store.salvar('encontros', {
        'id': 'e1', 'titulo': 'Retiro de Casais', 'tipo': 'retiro', 'inicio': '2026-12-20T08:30', 'fim': '2026-12-20T17:00',
        'local': 'Chácara Betel', 'estado': 'aberto', 'linkInscricao': {'codigo': 'abcdefghijkl1234', 'ativo': true},
      });
      html = pagina((await chamar('GET', '/inscricao/abcdefghijkl1234', login: false)).$2 as List<int>);
      expect(html, contains('<meta property="og:title" content="Retiro de Casais">'));
      expect(html, contains('Inscrições abertas · 20/12 às 8h30 · Chácara Betel'));
      expect(html, contains('og:image" content="http://192.168.0.10:8080/previa.jpg"'));

      // Rascunho ou link desligado: não expõe o nome do encontro.
      await store.salvar('encontros', {...store.buscar('encontros', 'e1')!, 'estado': 'rascunho'});
      html = pagina((await chamar('GET', '/inscricao/abcdefghijkl1234', login: false)).$2 as List<int>);
      expect(html, isNot(contains('Retiro')));
      expect(html, contains('<meta property="og:title" content="Inscrição">'));
    });

    test('limite de mídias por momento', () async {
      final (_, m, _) = await chamar('POST', '/api/momentos', json: {'titulo': 'Retiro', 'data': '2026-12-13'});
      await store.salvar('momentos', {
        ...store.buscar('momentos', m['id'] as String)!,
        'midias': [for (var i = 0; i < Momentos.midiasPorMomento; i++) {'id': 'm$i', 'tipo': 'video', 'arquivo': 'x'}],
      });
      final (st, r, _) = await chamar('POST', '/api/momentos/${m['id']}/midias', bytes: jpeg(100, 100));
      expect(st, 400);
      expect(r['erro'], contains('${Momentos.midiasPorMomento}'));
    });

    test('envios simultâneos não se perdem', () async {
      final (_, m, _) = await chamar('POST', '/api/momentos', json: {'titulo': 'Cantata', 'data': '2026-12-13'});
      await Future.wait([
        for (var i = 0; i < 4; i++) chamar('POST', '/api/momentos/${m['id']}/midias', bytes: i.isEven ? mp4(100 + i) : jpeg(50, 50)),
      ]);
      expect((store.buscar('momentos', m['id'] as String)!['midias'] as List).length, 4);
    });

    test('backup leva as fotos e o registro, sem os vídeos', () async {
      final (_, m, _) = await chamar('POST', '/api/momentos', json: {'titulo': 'Jovens', 'data': '2026-12-13'});
      final (_, foto, _) = await chamar('POST', '/api/momentos/${m['id']}/midias', bytes: jpeg(800, 600));
      final (_, video, _) = await chamar('POST', '/api/momentos/${m['id']}/midias', bytes: mp4());
      final (_, zipBytes, _) = await chamar('GET', '/api/backups/agora/download');
      final zip = ZipDecoder().decodeBytes(zipBytes as List<int>);
      expect(zip.findFile('data/momentos.json'), isNotNull);
      expect(zip.findFile('momentos/${foto['arquivo']}'), isNotNull);
      expect(zip.findFile('momentos/${video['arquivo']}'), isNull);

      File(p.join(pastaDados, 'momentos', foto['arquivo'] as String)).deleteSync();
      await chamar('PUT', '/api/momentos/${m['id']}', json: {'titulo': 'Outro'});
      final (st, r, _) = await chamar('POST', '/api/backups/restaurar', bytes: zipBytes);
      expect(st, 200, reason: '$r');
      expect((await faixa()).single['titulo'], 'Jovens');
      expect((await chamar('GET', '/momentos/${foto['arquivo']}', login: false)).$1, 200);
      expect((await chamar('GET', '/momentos/${video['arquivo']}', login: false)).$1, 200, reason: 'o vídeo do servidor fica');
    });
  });
}
