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
import 'package:diako_server/qr_oracao.dart';
import 'package:diako_server/store.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 9, 9]);

late Directory tmp;
late Store store;
late Configuracoes cfg;
late Handler handler;
late List<http.Request> chamadasHolyrics;
late String token;
late String pastaCartazes;
late String pastaBackups;

Future<void> criar() async {
  final config = Config.lerJson(
    '{"senhaAdmin":"senha-inicial","holyrics":{"token":"tk-velho"},"chaveMural":"m1"}',
    pastaBase: tmp.path,
  );
  store = Store(config.pastaDados);
  await store.carregar();
  cfg = await Configuracoes.carregar(config, urlDetectada: 'http://192.168.0.10:8080');
  final auth = Auth(conferirSenha: cfg.conferirSenha, pastaDados: config.pastaDados);
  await auth.carregar();
  pastaCartazes = config.pastaCartazes;
  pastaBackups = p.join(config.pastaDados, 'backups');
  await gravarQr(pastaCartazes, cfg.urlOracao);
  final web = Directory(p.join(tmp.path, 'web'))..createSync(recursive: true);
  for (final f in ['mural.html', 'admin.html']) {
    File(p.join(web.path, f)).writeAsStringSync('<h1>$f</h1>');
  }
  chamadasHolyrics = [];
  final backup = Backup(
    pastaDados: config.pastaDados,
    pastaCartazes: pastaCartazes,
    manter: () => cfg.backupsManter,
    configuracoes: cfg.publicas,
  );
  handler = Servidor(
    store: store,
    auth: auth,
    holyrics: HolyricsDireto(
      host: cfg.holyricsHost,
      porta: cfg.holyricsPorta,
      token: cfg.holyricsToken,
      cliente: MockClient((req) async {
        chamadasHolyrics.add(req);
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      }),
    ),
    cartazes: Cartazes(pastaCartazes),
    backup: backup,
    pastaWeb: web.path,
    urlOracao: cfg.urlOracao,
    cartazesNoHolyrics: false,
    historico: Historico(config.pastaDados),
    cfg: cfg,
    senhaMinima: 10,
    restauracao: Restauracao(
      store: store,
      backup: backup,
      pastaDados: config.pastaDados,
      pastaCartazes: pastaCartazes,
      aplicarConfiguracoes: cfg.restaurarPublicas,
    ),
  ).handler;
}

Future<Response> req(String metodo, String caminho, {Object? json, List<int>? bytes, String? comToken}) {
  final headers = <String, String>{'authorization': 'Bearer ${comToken ?? token}'};
  Object? body;
  if (json != null) {
    body = jsonEncode(json);
    headers['content-type'] = 'application/json';
  } else {
    body = bytes;
  }
  return Future.sync(() => handler(Request(metodo, Uri.parse('http://localhost$caminho'), headers: headers, body: body)));
}

Future<dynamic> corpo(Response r) async => jsonDecode(await r.readAsString());

Future<String> logar(String senha) async {
  final r = await handler(Request('POST', Uri.parse('http://localhost/api/login'), body: jsonEncode({'senha': senha})));
  return r.statusCode == 200 ? (await corpo(r))['token'] as String : '';
}

void main() {
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('diako_admin');
    await criar();
    token = await logar('senha-inicial');
  });
  tearDown(() async {
    await store.fechar();
    await tmp.delete(recursive: true);
  });

  group('configurações', () {
    test('exigem login e não expõem segredos', () async {
      expect((await req('GET', '/api/admin/configuracoes', comToken: 'x')).statusCode, 401);
      final c = await corpo(await req('GET', '/api/admin/configuracoes')) as Map;
      expect(c['nomeIgreja'], 'Igreja Diakonia Tulipas');
      expect(c['holyricsTokenDefinido'], isTrue);
      expect(c.containsKey('holyricsToken'), isFalse);
      expect(c.containsKey('senhaHash'), isFalse);
      expect(c['sessoes'], 1);
    });

    test('modelos de mensagem de Casais: edita, registra quem salvou e volta ao original', () async {
      var m = await corpo(await req('GET', '/api/casais/modelos')) as Map;
      expect(m['campos'], containsPair('nomes', isA<String>()));
      expect(m['modelos']['whatsapp']['texto'], contains('{nomes}'));
      expect(m['modelos']['whatsapp']['personalizado'], isFalse);
      expect(m['modelos']['email']['original'], contains('{igreja}'));

      var r = await req('PUT', '/api/casais/modelos', json: {'whatsapp': 'Oi {nomes}, {tempo}!'});
      expect(r.statusCode, 200);
      m = await corpo(r) as Map;
      expect(m['modelos']['whatsapp']['texto'], 'Oi {nomes}, {tempo}!');
      expect(m['modelos']['whatsapp']['personalizado'], isTrue);
      expect(m['modelos']['whatsapp']['edicao']['por'], 'Administrador');
      expect(cfg.modeloCasaisWhatsapp, 'Oi {nomes}, {tempo}!');

      r = await req('PUT', '/api/casais/modelos', json: {'email': 'Oi {nome}'});
      expect(r.statusCode, 400);
      expect((await corpo(r))['erro'], contains('{nome}'));
      expect((await req('PUT', '/api/casais/modelos', json: {'outro': 'x'})).statusCode, 400);

      // O painel de Casais recebe o modelo salvo para preencher com cada casal.
      final casais = await corpo(await req('GET', '/api/casais?mes=11&ano=2026')) as Map;
      expect(casais['modelos']['whatsapp'], 'Oi {nomes}, {tempo}!');

      r = await req('PUT', '/api/casais/modelos', json: {'whatsapp': ''});
      expect((await corpo(r))['modelos']['whatsapp']['personalizado'], isFalse);
      expect(cfg.modeloCasaisWhatsapp, contains('Feliz aniversário de casamento'));
    });

    test('salvar valida, persiste e aparece no site público', () async {
      final r = await req('PUT', '/api/admin/configuracoes', json: {
        'nomeIgreja': 'Igreja Teste',
        'pedidoIntro': 'Escreva seu pedido.',
        'motivosPorSlide': 5,
        'horaBackup': '04:30',
      });
      expect(r.statusCode, 200);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'motivosPorSlide': 99})).statusCode, 400);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'horaBackup': '25:00'})).statusCode, 400);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'urlPublica': 'ftp://x'})).statusCode, 400);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'campoInventado': 1})).statusCode, 400);

      final site = await corpo(await handler(Request('GET', Uri.parse('http://localhost/api/public/site')))) as Map;
      expect(site['nomeIgreja'], 'Igreja Teste');
      expect(site['pedidoIntro'], 'Escreva seu pedido.');

      // Recarrega do disco.
      await store.fechar();
      await criar();
      expect(cfg.nomeIgreja, 'Igreja Teste');
      expect(cfg.motivosPorSlide, 5);
      expect(cfg.horaBackup, '04:30');
    });

    test('token do Holyrics novo vale na hora; vazio mantém o atual', () async {
      await req('PUT', '/api/admin/configuracoes', json: {'holyricsToken': 'tk-novo', 'holyricsPorta': 9000});
      await req('POST', '/api/admin/testar-holyrics');
      expect(chamadasHolyrics.last.url.toString(), 'http://127.0.0.1:9000/api/GetCPInfo?token=tk-novo');
      await req('PUT', '/api/admin/configuracoes', json: {'holyricsToken': ''});
      await req('POST', '/api/admin/testar-holyrics');
      expect(chamadasHolyrics.last.url.queryParameters['token'], 'tk-novo');
    });

    test('endereço público novo refaz o QR', () async {
      final antes = File(p.join(pastaCartazes, arquivoQr)).readAsBytesSync();
      await req('PUT', '/api/admin/configuracoes', json: {'urlPublica': 'https://diako.exemplo.org/'});
      final estado = await corpo(await req('GET', '/api/estado')) as Map;
      expect(estado['urlOracao'], 'https://diako.exemplo.org/oracao');
      expect(estado['urlMensagens'], 'https://diako.exemplo.org/mensagens');
      expect(File(p.join(pastaCartazes, arquivoQr)).readAsBytesSync(), isNot(equals(antes)));
      expect(File(p.join(pastaCartazes, arquivoQrMensagens)).existsSync(), isTrue);
    });

    test('SMTP valida dados e mantém senha fora do painel e backup', () async {
      expect((await req('PUT', '/api/admin/configuracoes', json: {'smtpDestinatario': 'inválido'})).statusCode, 400);
      final resposta = await req('PUT', '/api/admin/configuracoes', json: {
        'smtpHost': 'smtp.example.org', 'smtpPorta': 587, 'smtpUsuario': 'equipe',
        'smtpSenha': 'senha-de-aplicativo', 'smtpRemetente': 'caixa@example.org',
        'smtpDestinatario': 'equipe@example.org', 'smtpSsl': false,
      });
      final config = await corpo(resposta) as Map;
      expect(config['smtpConfigurado'], true);
      expect(config['smtpSenhaDefinida'], true);
      expect(config.containsKey('smtpSenha'), false);
      await req('PUT', '/api/admin/configuracoes', json: {'smtpSenha': ''});
      expect(cfg.smtpSenha, 'senha-de-aplicativo');
      final zip = await Backup(pastaDados: store.pasta, configuracoes: cfg.publicas).gerarZip();
      expect(utf8.decode(ZipDecoder().decodeBytes(zip).findFile('configuracoes.json')!.content),
          isNot(contains('senha-de-aplicativo')));
    });

    test('chave do mural: gerar nova e desativar', () async {
      final nova = (await corpo(await req('POST', '/api/admin/chave', json: {'tipo': 'mural'})))['chaveMural'] as String;
      expect(nova, isNot('m1'));
      Future<int> mural(String q) async => (await handler(Request('GET', Uri.parse('http://localhost/mural$q')))).statusCode;
      expect(await mural('?chave=m1'), 403);
      expect(await mural('?chave=$nova'), 200);
      await req('POST', '/api/admin/chave', json: {'tipo': 'mural-desativar'});
      expect(await mural(''), 200);
      // Chave do agente só existe no modo agente.
      expect((await req('POST', '/api/admin/chave', json: {'tipo': 'agente'})).statusCode, 400);
    });

    test('sem o texto dos motivos, mural, resumo e app mostram só por quem orar e a categoria', () async {
      await req('POST', '/api/motivos', json: {'para': 'Irmã Maria', 'motivo': 'Cirurgia no joelho', 'tipo': 'saude'});
      Future<String> mural() async =>
          (await handler(Request('GET', Uri.parse('http://localhost/api/public/mural?chave=m1')))).readAsString();
      Future<String> resumo() async => (await corpo(await req('GET', '/api/resumo-semanal')))['texto'] as String;
      Future<Object?> doApp() async => (await corpo(await req('GET', '/api/eu')))['textoMotivos'];

      expect(await mural(), contains('Irmã Maria — Cirurgia no joelho'));
      expect(await resumo(), contains('Irmã Maria — Cirurgia no joelho'));
      expect(await doApp(), isTrue);

      expect((await req('PUT', '/api/admin/configuracoes', json: {'textoMotivos': 'nao'})).statusCode, 400);
      await req('PUT', '/api/admin/configuracoes', json: {'textoMotivos': false});
      expect(await mural(), allOf(contains('Irmã Maria · Saúde'), isNot(contains('Cirurgia'))));
      expect(await resumo(), allOf(contains('Irmã Maria · Saúde'), isNot(contains('Cirurgia'))));
      expect(await doApp(), isFalse);
    });

    test('fundo das TVs: cor, imagem por TV, troca e remoção', () async {
      final foto = Uint8List.fromList(img.encodePng(img.Image(width: 40, height: 24)));
      Future<Map> fundo(String q) async =>
          (await corpo(await handler(Request('GET', Uri.parse('http://localhost/api/public/mural?chave=m1$q')))))['fundo']
              as Map;
      Future<int> baixar(String url) async => (await handler(Request('GET', Uri.parse('http://localhost$url')))).statusCode;

      expect(await fundo(''), {'cor': '#0b1026', 'imagem': null, 'escurecer': 55});
      expect((await req('PUT', '/api/admin/configuracoes', json: {'muralFundoCor': 'azul'})).statusCode, 400);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'boasVindasFundoEscurecer': 95})).statusCode, 400);
      // A imagem só muda pelo envio: o nome nunca vem do painel.
      expect((await req('PUT', '/api/admin/configuracoes', json: {'muralFundoImagem': '../config.json'})).statusCode, 400);
      await req('PUT', '/api/admin/configuracoes', json: {'muralFundoCor': '#F5E6C8', 'boasVindasFundoEscurecer': 30});
      expect((await fundo(''))['cor'], '#f5e6c8');
      expect((await fundo('&tela=boas-vindas'))['escurecer'], 30);

      expect((await req('POST', '/api/admin/fundo-tv?tela=palco', bytes: foto)).statusCode, 400);
      expect((await req('POST', '/api/admin/fundo-tv?tela=mural', bytes: [1, 2, 3])).statusCode, 400);
      expect((await req('POST', '/api/admin/fundo-tv?tela=mural', bytes: foto, comToken: 'x')).statusCode, 401);
      final r1 = await corpo(await req('POST', '/api/admin/fundo-tv?tela=boas-vindas', bytes: foto)) as Map;
      final primeira = r1['imagem'] as String;
      expect(primeira, matches(RegExp(r'^/fundo-tv/boas-vindas-[0-9a-f]{20}\.jpg$')));
      expect((await fundo('&tela=boas-vindas'))['imagem'], primeira);
      expect((await fundo(''))['imagem'], isNull); // cada TV tem o seu
      expect(await baixar(primeira), 200);

      // Trocar apaga a anterior; remover volta a só a cor.
      final segunda = (await corpo(await req('POST', '/api/admin/fundo-tv?tela=boas-vindas', bytes: foto)))['imagem'];
      expect(segunda, isNot(primeira));
      expect(await baixar(primeira), 404);
      expect(await baixar('/fundo-tv/..%2Fconfig.json'), 404);

      // O backup leva a imagem e a restauração a devolve (backup sem dados é recusado: um recado basta).
      await req('POST', '/api/recados', json: {'titulo': 'Culto'});
      final zip = await (await req('GET', '/api/backups/agora/download')).read().expand((b) => b).toList();
      expect(ZipDecoder().decodeBytes(zip).findFile('fundos-tv/${(segunda as String).split('/').last}'), isNotNull);
      await req('DELETE', '/api/admin/fundo-tv?tela=boas-vindas');
      expect((await fundo('&tela=boas-vindas'))['imagem'], isNull);
      expect(await baixar(segunda), 404);
      await req('POST', '/api/backups/restaurar?configuracoes=1', bytes: zip);
      expect((await fundo('&tela=boas-vindas'))['imagem'], segunda);
      expect(await baixar(segunda), 200);
    });

    test('coleções 4:3: cartaz e QR mantêm as dimensões pela API', () async {
      final fundo = img.Image(width: 1440, height: 1080);
      img.fill(fundo, color: img.ColorRgb8(9, 26, 50));
      final bytes = img.encodePng(fundo);
      final cartaz = await req('POST', '/api/cartazes?nome=diakonia-louvor-4x3.png', bytes: bytes);
      expect(cartaz.statusCode, 201);
      final nome = (await corpo(cartaz))['nome'] as String;
      final salvo = img.decodePng(await File(p.join(pastaCartazes, nome)).readAsBytes())!;
      expect([salvo.width, salvo.height], [1440, 1080]);

      final parametros = Uri(queryParameters: {
        'qr': 'oracao', 'modo': 'arte', 'posicao': 'centro-baixo', 'tamanho': 'P',
        'layout': jsonEncode({'formato': 'projetor', 'colecao': 'luz-e-presenca'}),
      }).query;
      expect((await req('POST', '/api/admin/arte-qr?$parametros', bytes: bytes)).statusCode, 200);
      expect(cfg.arteQr('oracao').posicao, 'centro-baixo');
      expect(cfg.arteQr('oracao').tamanho, 'P');
      final nomeFundo = cfg.arteQr('oracao').fundo;
      expect((await req('POST', '/api/admin/arte-qr?qr=oracao&modo=arte&posicao=topo', bytes: bytes)).statusCode, 400);
      expect(cfg.arteQr('oracao').fundo, nomeFundo);
      expect(cfg.arteQr('oracao').posicao, 'centro-baixo');
      expect((await req('POST', '/api/admin/arte-qr?qr=oracao&modo=arte&posicao=direita-meio&tamanho=M', bytes: [1, 2, 3])).statusCode, 400);
      expect(cfg.arteQr('oracao').posicao, 'centro-baixo');
      final previa = await req('GET', '/api/admin/arte-qr/previa?qr=oracao');
      expect(previa.statusCode, 200);
      final projetada = img.decodePng(Uint8List.fromList(await previa.read().expand((b) => b).toList()))!;
      expect([projetada.width, projetada.height], [1440, 1080]);
    });

    test('QR dos devocionais aceita arte e o /qr-devocional.png mostra o que vai ao telão', () async {
      final arte = img.Image(width: 1920, height: 1080);
      img.fill(arte, color: img.ColorRgb8(60, 30, 20));
      Future<img.Image> qrDevocional() async =>
          img.decodePng(Uint8List.fromList(await (await req('GET', '/qr-devocional.png')).read().expand((b) => b).toList()))!;
      bool fundoDaArte(img.Image i) => i.getPixel(5, 5).r == 60 && i.getPixel(5, 5).g == 30;
      expect(fundoDaArte(await qrDevocional()), isFalse, reason: 'sem arte: o QR em fundo branco');
      // O editor do /admin grava posição, tamanho e layout antes de enviar a imagem.
      expect((await req('PUT', '/api/admin/configuracoes', json: {
        'arteQrDevocionalPosicao': 'centro-baixo', 'arteQrDevocionalTamanho': 'P', 'arteQrDevocionalLayout': '{}',
      })).statusCode, 200);
      expect((await req('POST', '/api/admin/arte-qr?qr=devocional&modo=arte&posicao=direita-meio&tamanho=M',
          bytes: img.encodePng(arte))).statusCode, 200);
      expect(cfg.arteQr('devocional').modo, 'arte');
      final comArte = await qrDevocional();
      expect([comArte.width, comArte.height], [1920, 1080]);
      expect(fundoDaArte(comArte), isTrue);
      expect((await req('GET', '/api/admin/arte-qr/previa?qr=devocional')).statusCode, 200);
      expect((await req('DELETE', '/api/admin/arte-qr?qr=devocional')).statusCode, 200);
      expect(cfg.arteQr('devocional').modo, 'padrao');
      expect(fundoDaArte(await qrDevocional()), isFalse);
    });

    test('QR da agenda: arte como os outros, /qr-agenda.png, /agenda abre a página e o estado só projeta com a agenda no site', () async {
      final arte = img.Image(width: 1920, height: 1080);
      img.fill(arte, color: img.ColorRgb8(60, 30, 20));
      Future<img.Image> qrAgenda() async =>
          img.decodePng(Uint8List.fromList(await (await req('GET', '/qr-agenda.png')).read().expand((b) => b).toList()))!;
      bool fundoDaArte(img.Image i) => i.getPixel(5, 5).r == 60 && i.getPixel(5, 5).g == 30;
      expect(fundoDaArte(await qrAgenda()), isFalse, reason: 'sem arte: o QR em fundo branco');
      expect((await req('POST', '/api/admin/arte-qr?qr=agenda&modo=arte&posicao=direita-meio&tamanho=M',
          bytes: img.encodePng(arte))).statusCode, 200);
      expect(cfg.arteQr('agenda').modo, 'arte');
      expect(fundoDaArte(await qrAgenda()), isTrue);
      expect((await req('DELETE', '/api/admin/arte-qr?qr=agenda')).statusCode, 200);
      expect(fundoDaArte(await qrAgenda()), isFalse);
      // Sem agenda publicada no site: o estado não oferece projetar (a assinatura nem existe).
      final estado = await corpo(await req('GET', '/api/estado')) as Map;
      expect(estado['agendaNoSite'], isFalse);
      expect(estado['qrAgendaHolyrics'], isNull);
      expect(estado['urlAgenda'], endsWith('/agenda'));
      expect(estado['urlDevocional'], endsWith('/devocional'));
    });

    test('arte dos QR: envio, posição, troca, volta ao padrão e backup', () async {
      final arte = img.Image(width: 1280, height: 720); // outra proporção de 16:9: vira 1920x1080
      img.fill(arte, color: img.ColorRgb8(20, 40, 90));
      final bytesArte = img.encodePng(arte);
      List<int> projetado(String arquivo) => File(p.join(pastaCartazes, arquivo)).readAsBytesSync();
      final padrao = projetado(arquivoQr);
      String? fundoAtual() => (cfg.publicas()['arteQrOracaoFundo'] as String?);

      // Validações: QR, modo, imagem e login.
      expect((await req('POST', '/api/admin/arte-qr?qr=palco&modo=arte', bytes: bytesArte)).statusCode, 400);
      expect((await req('POST', '/api/admin/arte-qr?qr=oracao&modo=padrao', bytes: bytesArte)).statusCode, 400);
      expect((await req('POST', '/api/admin/arte-qr?qr=oracao&modo=arte', bytes: [1, 2, 3])).statusCode, 400);
      expect((await req('POST', '/api/admin/arte-qr?qr=oracao&modo=arte', bytes: bytesArte, comToken: 'x')).statusCode, 401);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'arteQrOracaoPosicao': 'topo'})).statusCode, 400);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'arteQrPixTamanho': 'XG'})).statusCode, 400);
      expect((await req('PUT', '/api/admin/configuracoes', json: {'arteQrOracaoLayout': '[1,2]'})).statusCode, 400);
      // O arquivo da arte só muda pelo envio, nunca pelo painel.
      expect((await req('PUT', '/api/admin/configuracoes', json: {'arteQrOracaoFundo': '../config.json'})).statusCode, 400);

      final r = await corpo(await req('POST', '/api/admin/arte-qr?qr=oracao&modo=automatico', bytes: bytesArte)) as Map;
      expect(r, {
        'qr': 'oracao', 'modo': 'automatico', 'posicao': 'direita-meio', 'tamanho': 'M', 'temFundo': true, 'temFoto': false,
      });
      final primeira = fundoAtual()!;
      final comArte = projetado(arquivoQr);
      expect(comArte, isNot(equals(padrao)), reason: 'o QR projetado ganhou a arte');
      final png = img.decodePng(Uint8List.fromList(comArte))!;
      expect([png.width, png.height], [1920, 1080]);
      expect(png.getPixel(40, 40).b, greaterThan(70), reason: 'o fundo é a arte, não o branco');
      expect(projetado(arquivoQrMensagens), isNot(equals(comArte)), reason: 'cada QR tem a sua');

      // Prévia (admin) e imagem para o tablet: os dois servem exatamente o arquivo projetado.
      final previa = await (await req('GET', '/api/admin/arte-qr/previa?qr=oracao')).read().expand((b) => b).toList();
      expect(previa, comArte);
      expect(await (await req('GET', '/api/qr-projetado?qr=oracao')).read().expand((b) => b).toList(), comArte);
      expect((await req('GET', '/api/admin/arte-qr/fundo?qr=oracao')).statusCode, 200);
      expect((await req('GET', '/api/admin/arte-qr/previa?qr=pix')).statusCode, 404, reason: 'sem chave PIX');

      // Mudar a posição recompõe; trocar a arte apaga a anterior.
      await req('PUT', '/api/admin/configuracoes', json: {'arteQrOracaoPosicao': 'esquerda-baixo', 'arteQrOracaoTamanho': 'G'});
      expect(projetado(arquivoQr), isNot(equals(comArte)));
      await req('POST', '/api/admin/arte-qr?qr=oracao&modo=arte', bytes: bytesArte);
      final segunda = fundoAtual()!;
      expect(segunda, isNot(primeira));
      expect(File(p.join(tmp.path, 'data', 'artes-qr', primeira)).existsSync(), isFalse);
      expect(cfg.arteQr('oracao').modo, 'arte');

      // Foto do editor automático: guardada à parte, não mexe no telão.
      final antesDaFoto = projetado(arquivoQr);
      final f = await corpo(await req('POST', '/api/admin/arte-qr/foto?qr=oracao', bytes: bytesArte)) as Map;
      expect(f['temFoto'], isTrue);
      final foto = cfg.fotoArteQr('oracao');
      expect(foto, matches(RegExp(r'^oracao-foto-[0-9a-f]{20}\.jpg$')));
      expect(projetado(arquivoQr), antesDaFoto);
      final jpg = await (await req('GET', '/api/admin/arte-qr/foto?qr=oracao')).read().expand((b) => b).toList();
      expect(img.decodeJpg(Uint8List.fromList(jpg))!.width, 1920);

      // Backup leva arte e foto; voltar ao padrão apaga as duas; restaurar devolve.
      await req('POST', '/api/recados', json: {'titulo': 'Culto'});
      final zip = await (await req('GET', '/api/backups/agora/download')).read().expand((b) => b).toList();
      expect(ZipDecoder().decodeBytes(zip).findFile('artes-qr/$segunda'), isNotNull);
      expect(ZipDecoder().decodeBytes(zip).findFile('artes-qr/$foto'), isNotNull);
      final volta = await corpo(await req('DELETE', '/api/admin/arte-qr?qr=oracao')) as Map;
      expect(volta['modo'], 'padrao');
      expect(volta['temFoto'], isFalse);
      expect(projetado(arquivoQr), padrao, reason: 'o QR branco de antes');
      expect(File(p.join(tmp.path, 'data', 'artes-qr', segunda)).existsSync(), isFalse);
      expect(File(p.join(tmp.path, 'data', 'artes-qr', foto)).existsSync(), isFalse);
      await req('POST', '/api/backups/restaurar?configuracoes=1', bytes: zip);
      expect(cfg.arteQr('oracao').modo, 'arte');
      expect(File(p.join(tmp.path, 'data', 'artes-qr', segunda)).existsSync(), isTrue);
      expect(File(p.join(tmp.path, 'data', 'artes-qr', foto)).existsSync(), isTrue);
    });

    test('QR do cadastro de visitante no telão: com arte, para o tablet, e some com o cadastro desligado', () async {
      final arte = img.Image(width: 1920, height: 1080);
      img.fill(arte, color: img.ColorRgb8(90, 30, 60));
      File projetado() => File(p.join(pastaCartazes, arquivoQrVisitante));
      Future<Map> estado() async => await corpo(await req('GET', '/api/estado')) as Map;

      // Com o cadastro ligado (padrão), o QR do telão existe desde já, no modo padrão.
      await req('PUT', '/api/admin/configuracoes', json: {'visitanteQrAtivo': true});
      expect(projetado().existsSync(), isTrue);
      expect((await estado())['qrVisitanteHolyrics'], '${Config.subpastaHolyrics}/$arquivoQrVisitante');
      final padrao = projetado().readAsBytesSync();

      final r = await corpo(await req('POST', '/api/admin/arte-qr?qr=visitante&modo=automatico', bytes: img.encodePng(arte))) as Map;
      expect(r['modo'], 'automatico');
      final comArte = projetado().readAsBytesSync();
      expect(comArte, isNot(equals(padrao)));
      expect(img.decodePng(Uint8List.fromList(comArte))!.getPixel(40, 40).r, greaterThan(70), reason: 'o fundo é a arte');
      expect(await (await req('GET', '/api/qr-projetado?qr=visitante')).read().expand((b) => b).toList(), comArte);
      final download = await req('GET', '/qr-visitante.png');
      expect(download.statusCode, 200);
      expect(download.headers['content-type'], 'image/png');
      expect(download.headers['cache-control'], 'no-cache');
      expect(await download.read().expand((b) => b).toList(), comArte,
          reason: 'Status, download e mural devem mostrar a mesma arte do telão e tablet');
      await req('PUT', '/api/admin/configuracoes', json: {'arteQrVisitantePosicao': 'centro-baixo', 'arteQrVisitanteTamanho': 'P'});
      expect(projetado().readAsBytesSync(), isNot(equals(comArte)), reason: 'posição nova recompõe');
      expect(await (await req('GET', '/qr-visitante.png')).read().expand((b) => b).toList(), projetado().readAsBytesSync(),
          reason: 'a prévia pública não pode ficar presa à arte anterior em cache');

      // Cadastro pela recepção desligado: o QR do telão some (o tablet e o painel deixam de oferecer).
      await req('PUT', '/api/admin/configuracoes', json: {'visitanteQrAtivo': false});
      expect(projetado().existsSync(), isFalse);
      expect((await estado())['qrVisitanteHolyrics'], isNull);
      expect((await req('GET', '/api/admin/arte-qr/previa?qr=visitante')).statusCode, 404);
      expect((await req('GET', '/qr-visitante.png')).statusCode, 404);
      await req('PUT', '/api/admin/configuracoes', json: {'visitanteQrAtivo': true});
      expect(projetado().existsSync(), isTrue, reason: 'religado, volta com a mesma arte');
      expect(ehArquivoDeQr(arquivoQrVisitante), isTrue, reason: 'o agente copia para o PC da igreja');
    });
  });

  group('senha e sessões', () {
    test('trocar senha encerra os outros aparelhos e vale após reiniciar', () async {
      final outro = await logar('senha-inicial');
      expect((await req('POST', '/api/admin/senha', json: {'atual': 'errada', 'nova': 'nova-senha-123'})).statusCode, 403);
      expect((await req('POST', '/api/admin/senha', json: {'atual': 'senha-inicial', 'nova': 'curta'})).statusCode, 400);
      final r = await corpo(await req('POST', '/api/admin/senha', json: {'atual': 'senha-inicial', 'nova': 'nova-senha-123'}));
      expect(r['sessoesEncerradas'], 1);
      expect((await req('GET', '/api/recados')).statusCode, 200); // quem trocou continua
      expect((await req('GET', '/api/recados', comToken: outro)).statusCode, 401);
      expect(await logar('senha-inicial'), isEmpty);

      await store.fechar();
      await criar();
      expect(await logar('nova-senha-123'), isNotEmpty);
      expect(File(p.join(tmp.path, 'data', 'configuracoes.json')).readAsStringSync(), isNot(contains('nova-senha-123')));
    });

    test('desconectar todos os aparelhos', () async {
      final outro = await logar('senha-inicial');
      final r = await corpo(await req('POST', '/api/admin/sessoes/encerrar'));
      expect(r['sessoesEncerradas'], 1);
      expect((await req('GET', '/api/recados', comToken: outro)).statusCode, 401);
      expect((await req('GET', '/api/recados')).statusCode, 200);
    });
  });

  group('backup e restauração', () {
    test('baixar na hora traz dados, cartazes e configurações sem segredos', () async {
      await req('POST', '/api/recados', json: {'titulo': 'Santa Ceia'});
      await req('POST', '/api/cartazes?nome=retiro.png', bytes: png);
      final r = await req('GET', '/api/backups/agora/download');
      expect(r.headers['content-type'], 'application/zip');
      final zip = ZipDecoder().decodeBytes(await r.read().expand((b) => b).toList());
      expect(utf8.decode(zip.findFile('data/recados.json')!.content), contains('Santa Ceia'));
      expect(zip.findFile('cartazes/retiro.png'), isNotNull);
      expect(zip.findFile('cartazes/$arquivoQr'), isNull);
      final cfgZip = utf8.decode(zip.findFile('configuracoes.json')!.content);
      expect(cfgZip, isNot(contains('tk-velho')));
      expect(jsonDecode(utf8.decode(zip.findFile('manifest.json')!.content))['versao'], versaoBackup);
    });

    test('restaurar da lista volta ao estado do backup e guarda um backup de segurança', () async {
      final a = await corpo(await req('POST', '/api/recados', json: {'titulo': 'Antes'}));
      await req('POST', '/api/cartazes?nome=retiro.png', bytes: png);
      final nome = (await corpo(await req('POST', '/api/backup')))['nome'] as String;

      await req('DELETE', '/api/recados/${a['id']}');
      await req('POST', '/api/recados', json: {'titulo': 'Depois'});
      await req('DELETE', '/api/cartazes/retiro.png');
      await req('POST', '/api/cartazes?nome=novo.png', bytes: png);

      final resumo = await corpo(await req('POST', '/api/backups/$nome/restaurar', json: {})) as Map;
      expect(resumo['colecoes']['recados'], 1);
      expect(resumo['cartazes'], 1);
      expect(resumo['backupSeguranca'], contains('antes-restauracao'));

      final recados = await corpo(await req('GET', '/api/recados')) as List;
      expect(recados.map((r) => r['titulo']), ['Antes']);
      expect(File(p.join(pastaCartazes, 'retiro.png')).existsSync(), isTrue);
      expect(File(p.join(pastaCartazes, 'novo.png')).existsSync(), isFalse);
      expect(File(p.join(pastaCartazes, arquivoQr)).existsSync(), isTrue); // QR nunca é apagado

      final lista = (await corpo(await req('GET', '/api/backups')))['backups'] as List;
      expect(lista.map((b) => b['nome']), contains(resumo['backupSeguranca']));
    });

    test('restaurar de arquivo enviado, com e sem configurações', () async {
      await req('PUT', '/api/admin/configuracoes', json: {'nomeIgreja': 'Do backup'});
      await req('POST', '/api/membros', json: {'nome': 'Ana', 'dia': 1, 'mes': 2});
      final zip = await (await req('GET', '/api/backups/agora/download')).read().expand((b) => b).toList();

      await req('PUT', '/api/admin/configuracoes', json: {'nomeIgreja': 'Atual'});
      final membros = await corpo(await req('GET', '/api/membros')) as List;
      await req('DELETE', '/api/membros/${membros.single['id']}');

      await req('POST', '/api/backups/restaurar', bytes: zip);
      expect((await corpo(await req('GET', '/api/membros')) as List).single['nome'], 'Ana');
      expect(cfg.nomeIgreja, 'Atual'); // sem ?configuracoes=1 mantém as atuais

      await req('POST', '/api/backups/restaurar?configuracoes=1', bytes: zip);
      expect(cfg.nomeIgreja, 'Do backup');
      expect(cfg.holyricsToken, 'tk-velho'); // segredos nunca vêm do backup
    });

    test('arquivo inválido ou com dados quebrados não muda nada', () async {
      await req('POST', '/api/recados', json: {'titulo': 'Fica'});
      expect((await req('POST', '/api/backups/restaurar', bytes: utf8.encode('não é zip'))).statusCode, 400);

      final quebrado = Archive()..add(ArchiveFile.string('data/recados.json', '{"isso": "não é lista"}'));
      final r = await req('POST', '/api/backups/restaurar', bytes: ZipEncoder().encodeBytes(quebrado));
      expect(r.statusCode, 400);
      expect((await corpo(r))['erro'], contains('recados.json'));
      expect((await corpo(await req('GET', '/api/recados')) as List).single['titulo'], 'Fica');

      final vazio = Archive()..add(ArchiveFile.string('leia-me.txt', 'oi'));
      expect((await req('POST', '/api/backups/restaurar', bytes: ZipEncoder().encodeBytes(vazio))).statusCode, 400);
    });

    test('backup antigo (sem cartazes/) mantém os cartazes atuais', () async {
      await req('POST', '/api/cartazes?nome=retiro.png', bytes: png);
      final v1 = Archive()..add(ArchiveFile.string('data/recados.json', '[]'));
      final r = await corpo(await req('POST', '/api/backups/restaurar', bytes: ZipEncoder().encodeBytes(v1)));
      expect(r['cartazes'], 0);
      expect(File(p.join(pastaCartazes, 'retiro.png')).existsSync(), isTrue);
    });

    test('baixar, excluir e nomes estranhos', () async {
      final nome = (await corpo(await req('POST', '/api/backup')))['nome'] as String;
      expect((await req('GET', '/api/backups/$nome/download')).statusCode, 200);
      expect((await req('GET', '/api/backups/..%2Fconfiguracoes.json/download')).statusCode, 404);
      expect((await req('GET', '/api/backups/$nome/download', comToken: 'x')).statusCode, 401);
      expect((await req('DELETE', '/api/backups/$nome')).statusCode, 200);
      expect((await corpo(await req('GET', '/api/backups')))['backups'], isEmpty);
    });

    test('quantidade de backups mantidos é configurável', () async {
      await req('PUT', '/api/admin/configuracoes', json: {'backupsManter': 2});
      final b = Backup(pastaDados: p.join(tmp.path, 'data'), manter: () => cfg.backupsManter);
      for (var d = 1; d <= 4; d++) {
        await b.executar(agora: DateTime(2026, 10, d));
      }
      final nomes = (await b.listar()).map((x) => x.nome);
      expect(nomes, ['diako-backup-2026-10-04.zip', 'diako-backup-2026-10-03.zip']);
      expect(Directory(pastaBackups).existsSync(), isTrue);
    });
  });
}
