import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:diako_core/diako_core.dart';
import 'package:diako_server/app.dart';
import 'package:diako_server/auth.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/cartazes.dart';
import 'package:diako_server/config.dart';
import 'package:diako_server/configuracoes.dart';
import 'package:diako_server/historico.dart';
import 'package:diako_server/holyrics.dart';
import 'package:diako_server/palavras.dart';
import 'package:diako_server/permissoes.dart';
import 'package:diako_server/qr_oracao.dart';
import 'package:diako_server/store.dart';
import 'package:diako_server/usuarios.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Um .docx mínimo: só o word/document.xml, como o Word grava.
List<int> docx(String corpo) {
  final xml = utf8.encode('<?xml version="1.0" encoding="UTF-8"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>$corpo</w:body></w:document>');
  final zip = Archive()..addFile(ArchiveFile('word/document.xml', xml.length, xml));
  return ZipEncoder().encode(zip);
}

void main() {
  group('importar arquivo', () {
    test('Word: títulos viram "#", parágrafos ficam separados, entidades decodificadas', () {
      final texto = textoDoArquivo('Sermão.DOCX', docx(
        '<w:p><w:pPr><w:pStyle w:val="Ttulo1"/></w:pPr><w:r><w:t>A mesa preparada</w:t></w:r></w:p>'
        '<w:p><w:r><w:t xml:space="preserve">Jesus &amp; os </w:t></w:r><w:r><w:t>discípulos.</w:t></w:r></w:p>'
        '<w:p/>'
        '<w:p><w:r><w:t>Leia</w:t><w:tab/><w:t>1Co 11.23-24.</w:t></w:r></w:p>',
      ));
      expect(texto, '# A mesa preparada\n\nJesus & os discípulos.\n\nLeia 1Co 11.23-24.');
    });

    test('texto do Bloco de Notas antigo (Windows-1252) e UTF-8 com BOM', () {
      expect(textoDoArquivo('a.txt', latin1.encode('Pregação em João 3.16')), 'Pregação em João 3.16');
      expect(textoDoArquivo('a.txt', [0xEF, 0xBB, 0xBF, ...utf8.encode('Graça\r\n\r\nPaz')]), 'Graça\n\nPaz');
    });

    test('PDF, .doc e outros formatos explicam o que fazer', () {
      expect(() => textoDoArquivo('a.pdf', [1]), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('cole'))));
      expect(() => textoDoArquivo('a.doc', [1]), throwsFormatException);
      expect(() => textoDoArquivo('a.png', [1]), throwsFormatException);
      expect(() => textoDoArquivo('a.docx', [1, 2, 3]), throwsFormatException);
    });
  });

  group('Google Docs', () {
    const id = '1AbCdEfGhIjKlMnOpQrStUvWxYz012345';
    test('link do documento', () {
      expect(idDocumentoGoogle('https://docs.google.com/document/d/$id/edit?usp=sharing'), id);
      expect(idDocumentoGoogle('https://docs.google.com/document/u/0/d/$id/edit'), id);
      expect(idDocumentoGoogle('https://drive.google.com/file/d/$id/view'), isNull);
      expect(idDocumentoGoogle('qualquer coisa'), isNull);
    });

    test('exporta como texto e separa os parágrafos', () async {
      final pedidos = <Uri>[];
      final docs = DocumentosGoogle(
        emailConta: 'diako@projeto.iam.gserviceaccount.com',
        cliente: () async => MockClient((req) async {
          pedidos.add(req.url);
          return http.Response.bytes(utf8.encode('\uFEFFIntrodução\r\nGraça e paz.\r\n\r\nLeia Jo 3.16.\r\n'), 200);
        }),
      );
      expect(await docs.texto('https://docs.google.com/document/d/$id/edit'), 'Introdução\n\nGraça e paz.\n\nLeia Jo 3.16.');
      expect(pedidos.single.path, '/drive/v3/files/$id/export');
      expect(pedidos.single.queryParameters['mimeType'], 'text/plain');
    });

    test('erros explicam o que fazer', () async {
      DocumentosGoogle com(int status, String corpo) => DocumentosGoogle(
            emailConta: 'diako@projeto.iam.gserviceaccount.com',
            cliente: () async => MockClient((_) async => http.Response(corpo, status)),
          );
      Future<String> erro(DocumentosGoogle d, [String link = 'https://docs.google.com/document/d/$id/edit']) async {
        try {
          await d.texto(link);
          return '';
        } on FormatException catch (e) {
          return e.message;
        }
      }

      expect(await erro(com(404, '{}')), contains('diako@projeto.iam.gserviceaccount.com'));
      expect(await erro(com(403, '{"error":{"message":"Google Drive API has not been used in project 1"}}')), contains('Google Drive API'));
      expect(await erro(com(200, ''), 'https://exemplo.com'), contains('Cole o link'));
    });
  });

  test('QR do PIX: gravado com a chave completa, apagado sem ela, fora da lista de cartazes', () async {
    final pasta = await Directory.systemTemp.createTemp('diako_pix');
    try {
      final f = await gravarQrPix(pasta.path, chave: '12345678000199', nome: 'Igreja Diakonia', cidade: 'Sao Paulo');
      expect(f!.existsSync(), isTrue);
      expect(f.readAsBytesSync().take(4), [0x89, 0x50, 0x4E, 0x47]);
      expect(ehArquivoDeQr(arquivoQrPix), isTrue);
      expect(await gravarQrPix(pasta.path, chave: '', nome: 'Igreja', cidade: 'Sao Paulo'), isNull);
      expect(File(p.join(pasta.path, arquivoQrPix)).existsSync(), isFalse);
    } finally {
      await pasta.delete(recursive: true);
    }
  });

  test('rotas: a do tablet pede projetar; o resto, palavras', () {
    expect(permissaoDaRota('GET', 'api/palavras/hoje'), Permissao.projetar);
    expect(permissaoDaRota('GET', 'api/palavras'), Permissao.palavras);
    expect(permissaoDaRota('PUT', 'api/palavras/x'), Permissao.palavras);
    // Imagem da Palavra: o handler confere (quem edita ou, se pronta, quem projeta).
    expect(permissaoDaRota('GET', 'api/palavras/x/imagens/a.jpg'), Permissao.sessao);
    expect(permissaoDaRota('POST', 'api/palavras/x/imagens'), Permissao.palavras);
    expect(permissaoDaRota('DELETE', 'api/palavras/x/imagens/i'), Permissao.palavras);
    expect(Perfil.pastor.pode(Permissao.palavrasTodas), isTrue);
    expect(Perfil.pregador.pode(Permissao.palavras), isTrue);
    expect(Perfil.pregador.pode(Permissao.palavrasTodas), isFalse);
    expect(Perfil.telao.pode(Permissao.palavras), isFalse);
  });

  group('servidor', () {
    late Directory tmp;
    late Store store;
    late Handler handler;
    late String admin;
    final hoje = diaIso(DateTime.now());

    Future<(int, dynamic)> chamar(String metodo, String caminho, {String? token, Object? json}) async {
      final r = await handler(Request(metodo, Uri.parse('http://x$caminho'),
          headers: {if (token != null) 'authorization': 'Bearer $token', 'content-type': 'application/json'},
          body: json == null ? null : jsonEncode(json)));
      final texto = await r.readAsString();
      return (r.statusCode, texto.startsWith('{') || texto.startsWith('[') ? jsonDecode(texto) : texto);
    }

    Future<String?> entrar(String usuario, String senha) async {
      final (st, j) = await chamar('POST', '/api/login', json: {'usuario': usuario, 'senha': senha});
      return st == 200 ? j['token'] as String : null;
    }

    Future<String> criar(String login, Perfil perfil) async {
      final (st, j) = await chamar('POST', '/api/admin/usuarios',
          token: admin, json: {'nome': 'Pessoa $login', 'login': login, 'perfil': perfil.id});
      expect(st, 201, reason: '$j');
      final token = (await entrar(login, j['senhaTemporaria'] as String))!;
      // Primeiro acesso: a senha temporária só serve para criar a própria.
      await chamar('POST', '/api/eu/senha', token: token, json: {'atual': j['senhaTemporaria'], 'nova': 'senha-propria-1'});
      return token;
    }

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('diako_palavras');
      final config = Config.lerJson('{"senhaAdmin":"senha-principal"}', pastaBase: tmp.path);
      store = Store(config.pastaDados);
      await store.carregar();
      final cfg = await Configuracoes.carregar(config, urlDetectada: 'http://192.168.0.10:8080');
      final usuarios = Usuarios(config.pastaDados);
      final auth = Auth(conferirSenha: cfg.conferirSenha, pastaDados: config.pastaDados, usuarios: usuarios);
      final web = Directory(p.join(tmp.path, 'web'))..createSync();
      handler = Servidor(
        store: store,
        auth: auth,
        holyrics: HolyricsDireto(
            host: 'h', porta: 1, token: 't', cliente: MockClient((_) async => http.Response('{"status":"ok"}', 200))),
        cartazes: Cartazes(config.pastaCartazes),
        backup: Backup(pastaDados: config.pastaDados, configuracoes: cfg.publicas),
        pastaWeb: web.path,
        urlOracao: cfg.urlOracao,
        cartazesNoHolyrics: false,
        historico: Historico(config.pastaDados),
        cfg: cfg,
      ).handler;
      admin = (await entrar('', 'senha-principal'))!;
    });
    tearDown(() async {
      await store.fechar();
      await tmp.delete(recursive: true);
    });

    test('imagens: envio, legenda única, limite, miniatura para o tablet, exclusão com os arquivos', () async {
      final pregador = await criar('pregador-img', Perfil.pregador);
      final outro = await criar('outro-img', Perfil.pregador);
      final telao = await criar('telao-img', Perfil.telao);
      final png = img.encodePng(img.Image(width: 40, height: 30));
      Future<(int, dynamic)> enviar(String id, List<int> bytes, {String legenda = '', String? token}) async {
        final r = await handler(Request('POST', Uri.parse('http://x/api/palavras/$id/imagens?legenda=${Uri.encodeQueryComponent(legenda)}'),
            headers: {'authorization': 'Bearer ${token ?? pregador}'}, body: bytes));
        final texto = await r.readAsString();
        return (r.statusCode, texto.startsWith('{') ? jsonDecode(texto) : texto);
      }

      final (_, nova) = await chamar('POST', '/api/palavras', token: pregador,
          json: {'titulo': 'Caminho', 'data': hoje, 'texto': 'Olhe o mapa.\n\n[Imagem: Mapa de Israel]\n\nSegue [Imagem: Outra].'});
      final id = nova['id'] as String;
      expect(nova['pendencias'], contains('Há marcas de imagem sem imagem enviada com essa legenda.'));

      final (st, comMapa) = await enviar(id, png, legenda: 'Mapa de Israel');
      expect(st, 200, reason: '$comMapa');
      final mapa = (comMapa['imagens'] as List).single as Map;
      expect(mapa['arquivo'], matches(RegExp(r'^[0-9a-f]{20}\.jpg$')));
      expect(((comMapa['trechos'] as List).first['imagens'] as List).single['id'], mapa['id']);
      final pasta = p.join(tmp.path, 'data', 'cartazes', 'palavras');
      expect(File(p.join(pasta, mapa['arquivo'] as String)).existsSync(), isTrue);
      expect(File(p.join(pasta, mapa['miniatura'] as String)).existsSync(), isTrue);

      expect((await enviar(id, png, legenda: 'mapa de ISRAEL')).$1, 400);
      expect((await enviar(id, [1, 2, 3], legenda: 'Ruim')).$1, 400);
      expect((await enviar(id, png, legenda: 'Com [colchete]')).$1, 400);
      expect((await enviar(id, png, legenda: 'X', token: outro)).$1, 404);
      final (_, semLegenda) = await enviar(id, png);
      expect(((semLegenda['imagens'] as List).last as Map)['legenda'], 'Imagem 2');

      // Legenda nova e "legenda no telão" (as marcas do texto o painel troca no editor).
      final (st2, editada) = await chamar('PUT', '/api/palavras/$id/imagens/${(semLegenda['imagens'] as List).last['id']}',
          token: pregador, json: {'legenda': 'Outra', 'legendaNoTelao': true});
      expect(st2, 200, reason: '$editada');
      expect(((editada['imagens'] as List).last as Map)['legendaNoTelao'], isTrue);
      expect(editada['pendencias'], isEmpty);
      expect((await chamar('PUT', '/api/palavras/$id/imagens/${mapa['id']}', token: pregador, json: {'legenda': 'outra'})).$1, 400);

      // Miniatura: quem edita vê; o tablet só depois de pronta.
      Future<int> ver(String caminho, String token) async =>
          (await handler(Request('GET', Uri.parse('http://x$caminho'), headers: {'authorization': 'Bearer $token'}))).statusCode;
      final miniatura = '/api/palavras/$id/imagens/${mapa['miniatura']}';
      expect(await ver(miniatura, pregador), 200);
      expect(await ver(miniatura, telao), 404);
      expect(await ver('/api/palavras/$id/imagens/..%2F..%2Fx.jpg', pregador), isNot(200));
      expect((await chamar('PUT', '/api/palavras/$id', token: pregador, json: {'pronta': true})).$1, 200);
      expect(await ver(miniatura, telao), 200);

      final (_, doDia) = await chamar('GET', '/api/palavras/hoje', token: telao);
      final culto = PalavraDoCulto.fromJson(Map<String, dynamic>.from(doDia['palavra'] as Map));
      expect(culto.trechos.length, 2);
      expect(culto.trechos.first.imagens.single.legenda, 'Mapa de Israel');
      expect(culto.imagem(culto.trechos.last.imagens.single)!.legendaNoTelao, isTrue);
      expect(culto.imagem(culto.trechos.first.imagens.single)!.caminhoHolyrics, 'DiakoHub/palavras/${mapa['arquivo']}');

      // Excluir a imagem apaga os arquivos; a marca volta a ficar sem imagem.
      final (_, semMapa) = await chamar('DELETE', '/api/palavras/$id/imagens/${mapa['id']}', token: pregador);
      expect((semMapa['imagens'] as List).length, 1);
      expect(File(p.join(pasta, mapa['arquivo'] as String)).existsSync(), isFalse);
      expect(((semMapa['trechos'] as List).first['imagens'] as List).single.containsKey('id'), isFalse);

      // Limite por Palavra.
      for (var i = 0; i < ImagemPalavra.maximoPorPalavra - 1; i++) {
        expect((await enviar(id, png, legenda: 'Foto $i')).$1, 200);
      }
      final (st3, erro) = await enviar(id, png, legenda: 'Demais');
      expect(st3, 400);
      expect(erro['erro'], contains('20 imagens'));

      // Excluir a Palavra apaga todas as imagens.
      expect((await chamar('DELETE', '/api/palavras/$id', token: pregador)).$1, 200);
      expect(Directory(pasta).listSync(), isEmpty);
    });

    test('cada pregador só vê as suas; o pastor revisa todas; outros perfis não entram', () async {
      final pastor = await criar('pastor', Perfil.pastor);
      final pregador = await criar('pregador', Perfil.pregador);
      final secretaria = await criar('secretaria', Perfil.secretaria);

      final (st1, minha) = await chamar('POST', '/api/palavras', token: pregador, json: {'titulo': 'Quando a fé espera'});
      expect(st1, 201);
      expect(minha['autorNome'], 'Pessoa pregador');
      final (st2, doPastor) = await chamar('POST', '/api/palavras', token: pastor, json: {'titulo': 'Em memória de mim'});
      expect(st2, 201);

      expect(((await chamar('GET', '/api/palavras', token: pregador)).$2 as List).map((x) => x['titulo']), ['Quando a fé espera']);
      expect(((await chamar('GET', '/api/palavras', token: pastor)).$2 as List).length, 2);
      expect((await chamar('GET', '/api/palavras/${doPastor['id']}', token: pregador)).$1, 404);
      expect((await chamar('PUT', '/api/palavras/${doPastor['id']}', token: pregador, json: {'titulo': 'X'})).$1, 404);
      expect((await chamar('DELETE', '/api/palavras/${doPastor['id']}', token: pregador)).$1, 404);
      expect((await chamar('GET', '/api/palavras/${minha['id']}', token: pastor)).$1, 200);
      expect((await chamar('GET', '/api/palavras', token: secretaria)).$1, 403);
    });

    test('edição guarda a versão anterior; pronta só sem pendências; o tablet recebe a de hoje', () async {
      final telao = await criar('telao', Perfil.telao);
      const texto = '# A mesa\nComo diz Romanos 5.8.\n\nLemos o Salmo 23.';
      final (_, nova) = await chamar('POST', '/api/palavras', token: admin,
          json: {'titulo': 'Em memória de mim', 'data': hoje, 'texto': texto});
      final id = nova['id'];
      expect((nova['trechos'] as List).length, 2);
      expect(nova['pendencias'], contains('Há versículos para conferir.'));

      // Não pode ficar pronta com versículo sem conferir ou incompleto.
      final (st, erro) = await chamar('PUT', '/api/palavras/$id', token: admin, json: {'pronta': true});
      expect(st, 400);
      expect(erro['erro'], contains('conferir'));

      final (st2, editada) = await chamar('PUT', '/api/palavras/$id', token: admin, json: {
        'texto': '$texto\n\nVenha à mesa.',
        'decisoes': {
          'Romanos 5.8': {'status': 'confirmada'},
          'Salmo 23': {'status': 'confirmada', 'ajuste': 'Sl 23.1-6'},
        },
        'pronta': true,
      });
      expect(st2, 200, reason: '$editada');
      expect(editada['situacao'], 'pronta');
      expect((editada['versoes'] as List).single['texto'], texto);

      // Só muda as decisões: não cria versão nova.
      final (_, mesma) = await chamar('PUT', '/api/palavras/$id', token: admin, json: {'minutos': 35});
      expect((mesma['versoes'] as List).length, 1);

      expect((await chamar('GET', '/api/palavras', token: telao)).$1, 403);
      final (st3, doDia) = await chamar('GET', '/api/palavras/hoje', token: telao);
      expect(st3, 200);
      final culto = PalavraDoCulto.fromJson(Map<String, dynamic>.from(doDia['palavra'] as Map));
      expect(culto.minutos, 35);
      expect(culto.topicos.single.$1, 'A mesa');
      expect(culto.trechos.expand((t) => t.referencias).map((r) => r.ref!.abreviada), ['Rm 5.8', 'Sl 23.1-6']);
      expect(culto.trechos.first.referencias.single.ref!.ids, ['45005008']);
    });

    test('tablet escolhe entre Palavras prontas de outra data sem revelar rascunhos', () async {
      final telao = await criar('tablet-futuro', Perfil.telao);
      final amanha = diaIso(DateTime.now().add(const Duration(days: 1)));
      final ids = <String>[];
      for (final titulo in ['Primeira', 'Segunda']) {
        final (_, criada) = await chamar('POST', '/api/palavras',
            token: admin, json: {'titulo': titulo, 'data': amanha, 'texto': 'Mensagem de esperança.', 'pronta': true});
        ids.add(criada['id'] as String);
      }
      await chamar('POST', '/api/palavras', token: admin, json: {'titulo': 'Rascunho', 'data': amanha, 'texto': 'Não mostrar.'});
      final (status, lista) = await chamar('GET', '/api/palavras/hoje?data=$amanha&listar=1', token: telao);
      expect(status, 200);
      expect((lista['palavras'] as List).map((p) => p['titulo']).toSet(), {'Primeira', 'Segunda'});
      final (s2, escolhida) = await chamar('GET', '/api/palavras/hoje?data=$amanha&id=${ids.first}', token: telao);
      expect(s2, 200);
      expect(escolhida['palavra']['titulo'], 'Primeira');
      expect((await chamar('GET', '/api/palavras/hoje?data=2026-99-99', token: telao)).$1, 400);
      expect((await chamar('GET', '/api/palavras/hoje?data=$amanha&id=inexistente', token: telao)).$2['palavra'], isNull);
    });

    test('tablet lista as Palavras prontas por nome e por dia, sem rascunhos nem texto', () async {
      final telao = await criar('tablet-lista', Perfil.telao);
      final pregador = await criar('pregador-lista', Perfil.pregador);
      final ontem = diaIso(DateTime.now().subtract(const Duration(days: 1)));
      for (final (id, titulo, data, pronta) in [
        ('a', 'Quando a fé espera', hoje, true),
        ('b', 'Em memória de mim', ontem, true),
        ('c', 'Rascunho da semana', hoje, false),
      ]) {
        await store.salvar('palavras', {
          'id': id, 'titulo': titulo, 'data': data, 'pronta': pronta, 'serie': 'Fé',
          'autorId': 'x', 'autorNome': 'Pastor', 'texto': 'texto longo', 'minutos': 40,
        });
      }
      final (st, todas) = await chamar('GET', '/api/palavras/prontas', token: telao);
      expect(st, 200);
      expect((todas['palavras'] as List).map((p) => p['id']), ['a', 'b']);
      expect((todas['palavras'] as List).first.containsKey('texto'), isFalse);

      final (_, busca) = await chamar('GET', '/api/palavras/prontas?busca=mem%C3%B3ria', token: telao);
      expect((busca['palavras'] as List).map((p) => p['id']), ['b']);

      final (_, porDia) = await chamar('GET', '/api/palavras/prontas?data=$ontem', token: telao);
      expect((porDia['palavras'] as List).map((p) => p['id']), ['b']);

      // Só quem projeta (o tablet) lista; o pregador não.
      expect((await chamar('GET', '/api/palavras/prontas', token: pregador)).$1, 403);
    });

    test('tablet troca a Palavra do dia; vale para o dia e pode voltar à automática', () async {
      final telao = await criar('tablet-troca', Perfil.telao);
      final ontem = diaIso(DateTime.now().subtract(const Duration(days: 1)));
      await store.salvar('palavras', {
        'id': 'troca-a', 'titulo': 'Automática', 'data': hoje, 'pronta': true, 'texto': 'a', 'autorNome': 'Pastor', 'minutos': 40,
      });
      await store.salvar('palavras', {
        'id': 'troca-b', 'titulo': 'Escolhida', 'data': hoje, 'pronta': true, 'texto': 'b', 'autorNome': 'Pastor', 'minutos': 30,
      });
      await store.salvar('palavras', {
        'id': 'troca-rascunho', 'titulo': 'Rascunho', 'data': hoje, 'pronta': false, 'texto': 'c', 'autorNome': 'Pastor', 'minutos': 30,
      });
      await store.salvar('palavras', {
        'id': 'troca-ontem', 'titulo': 'De ontem', 'data': ontem, 'pronta': true, 'texto': 'd', 'autorNome': 'Pastor', 'minutos': 30,
      });

      // Palavra de outro dia, rascunho ou inexistente: recusada.
      // Pode ser uma Palavra já usada em outra data.
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: telao, json: {'data': hoje, 'id': 'troca-ontem'})).$1, 200);
      final (_, deOntem) = await chamar('GET', '/api/palavras/hoje?data=$hoje', token: telao);
      expect(deOntem['palavra']['titulo'], 'De ontem');
      // O tablet pede pelo id logo após a troca: a de outra data também tem que vir.
      final (_, porId) = await chamar('GET', '/api/palavras/hoje?data=$hoje&id=troca-ontem', token: telao);
      expect(porId['palavra']['titulo'], 'De ontem');
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: telao, json: {'data': hoje, 'id': ''})).$1, 200);
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: telao, json: {'data': hoje, 'id': 'troca-rascunho'})).$1, 400);
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: telao, json: {'data': hoje, 'id': 'nao-existe'})).$1, 400);
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: telao, json: {'data': '2026-99-99', 'id': 'troca-b'})).$1, 400);

      // Troca: o tablet passa a receber a escolhida, mesmo sem ?id (como ao reabrir o Modo Culto).
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: telao, json: {'data': hoje, 'id': 'troca-b'})).$1, 200);
      final (_, depois) = await chamar('GET', '/api/palavras/hoje?data=$hoje', token: telao);
      expect(depois['palavra']['titulo'], 'Escolhida');

      // Voltar à automática: sem escolha salva, a de antes volta.
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: telao, json: {'data': hoje, 'id': ''})).$1, 200);
      final (_, volta) = await chamar('GET', '/api/palavras/hoje?data=$hoje', token: telao);
      expect(volta['palavra']['titulo'], isNot('Escolhida'));

      // Só quem projeta troca a Palavra do dia.
      final pregador = await criar('pregador-troca', Perfil.pregador);
      expect((await chamar('POST', '/api/palavras/escolha-dia', token: pregador, json: {'data': hoje, 'id': 'troca-b'})).$1, 403);
    });

    test('tablet lista cultos futuros da escala em ordem sem incluir passados', () async {
      final telao = await criar('tablet-escala', Perfil.telao);
      final amanha = diaIso(DateTime.now().add(const Duration(days: 1)));
      final distante = diaIso(DateTime.now().add(const Duration(days: 20)));
      final ontem = diaIso(DateTime.now().subtract(const Duration(days: 1)));
      for (final (id, data, hora) in [
        ('passado', ontem, '19:00'),
        ('hoje', hoje, '10:00'),
        ('noite', amanha, '19:00'),
        ('manha', amanha, '09:00'),
        ('distante', distante, '18:00'),
      ]) {
        await store.salvar('escalas', {
          'id': id, 'data': data, 'hora': hora, 'nome': 'Culto',
          'pastoral': <String, dynamic>{}, 'louvor': <String, dynamic>{},
        });
      }
      final (status, resposta) = await chamar('GET', '/api/escalas/hoje?todos=1', token: telao);
      expect(status, 200);
      expect((resposta['cultos'] as List).map((c) => c['id']), ['hoje', 'manha', 'noite', 'distante']);
    });

    test('modelos de roteiro: pastoral edita, o tablet recebe o do culto de hoje', () async {
      final telao = await criar('telao', Perfil.telao);
      const itens = [
        {'chave': 'contagem', 'tipo': 'contagem'},
        {'chave': 'louvor', 'tipo': 'louvor', 'minutos': 25},
        {'chave': 'livre-criancas', 'tipo': 'livre', 'titulo': 'Apresentação de crianças'},
        {'chave': 'palavra', 'tipo': 'palavra'},
      ];
      final (st, domingo) = await chamar('POST', '/api/roteiros', token: admin,
          json: {'nome': 'Domingo', 'cultos': ['Culto da família'], 'itens': itens});
      expect(st, 201, reason: '$domingo');
      final (st2, padrao) = await chamar('POST', '/api/roteiros', token: admin,
          json: {'nome': 'Padrão', 'padrao': true, 'itens': [itens.last]});
      expect(st2, 201);

      // O telão vê, mas não altera; o mesmo culto não pode estar em dois modelos.
      expect((await chamar('GET', '/api/roteiros', token: telao)).$1, 200);
      expect((await chamar('POST', '/api/roteiros', token: telao, json: {'nome': 'X', 'itens': itens})).$1, 403);
      final (st3, conflito) = await chamar('POST', '/api/roteiros', token: admin,
          json: {'nome': 'Outro', 'cultos': ['culto da Família'], 'itens': itens});
      expect(st3, 409);
      expect(conflito['erro'], contains('Domingo'));
      expect((await chamar('POST', '/api/roteiros', token: admin, json: {'nome': 'Vazio', 'itens': []})).$1, 400);

      // Só um padrão por vez.
      await chamar('PUT', '/api/roteiros/${domingo['id']}', token: admin, json: {...domingo, 'padrao': true});
      final lista = (await chamar('GET', '/api/roteiros', token: admin)).$2 as List;
      expect([for (final m in lista) if (m['padrao'] == true) m['nome']], ['Domingo']);

      // A escala de hoje leva o modelo de cada culto.
      await store.salvar('escalas', CultoEscala(id: 'c1', data: diaEscala(DateTime.now()), hora: '19:00', nome: 'Culto da família').toJson());
      await store.salvar('escalas', CultoEscala(id: 'c2', data: diaEscala(DateTime.now()), hora: '09:00', nome: 'Escola Bíblica').toJson());
      final (_, hoje) = await chamar('GET', '/api/escalas/hoje', token: telao);
      final porNome = {for (final c in hoje['cultos'] as List) c['nome']: c['roteiro']};
      expect((porNome['Culto da família'] as List).map((i) => i['chave']), ['contagem', 'louvor', 'livre-criancas', 'palavra']);
      expect((porNome['Escola Bíblica'] as List).length, 4, reason: 'sem modelo próprio: o padrão (agora o Domingo)');
      expect(hoje['roteiroPadrao'], isNotNull);

      expect((await chamar('DELETE', '/api/roteiros/${padrao['id']}', token: admin)).$1, 200);
    });

        test('guarda o último ensaio sem criar versão nova; ensaio inválido é recusado', () async {
      final (_, p) = await chamar('POST', '/api/palavras', token: admin, json: {'titulo': 'T', 'texto': '# A mesa (10 min)\nTexto.'});
      final ensaio = {'em': '2026-10-30T20:00:00.000', 'totalSegundos': 2280, 'topicos': {'A mesa': 640}};
      final (st, salvo) = await chamar('PUT', '/api/palavras/${p['id']}', token: admin, json: {'ultimoEnsaio': ensaio});
      expect(st, 200);
      expect(salvo['ultimoEnsaio']['totalSegundos'], 2280);
      expect(salvo['versoes'], isEmpty);
      expect(((await chamar('GET', '/api/palavras', token: admin)).$2 as List).single['ultimoEnsaio']['topicos'], {'A mesa': 640});
      expect((await chamar('PUT', '/api/palavras/${p['id']}', token: admin, json: {'ultimoEnsaio': {'em': 'ontem', 'totalSegundos': -1}})).$1, 400);
    });

        test('busca, filtro por série e resumo para o WhatsApp', () async {
      Future<void> nova(String titulo, String serie, String texto) =>
          chamar('POST', '/api/palavras', token: admin, json: {'titulo': titulo, 'serie': serie, 'texto': texto});
      await nova('Quando a fé espera', 'Hebreus 11', 'Pela fé, Abraão. Hb 11.8.');
      await nova('A nuvem de testemunhas', 'Hebreus 11', 'Corramos com perseverança.');
      await nova('Em memória de mim', 'Ceia do Senhor', 'A graça chegou primeiro. 1Co 11.23-24.');
      List<String> titulos(dynamic lista) => [for (final p in lista as List) p['titulo'] as String];

      expect(titulos((await chamar('GET', '/api/palavras?serie=hebreus%2011', token: admin)).$2),
          unorderedEquals(['Quando a fé espera', 'A nuvem de testemunhas']));
      expect(titulos((await chamar('GET', '/api/palavras?busca=graca', token: admin)).$2), ['Em memória de mim']);
      expect(titulos((await chamar('GET', '/api/palavras?busca=Hb%2011', token: admin)).$2), ['Quando a fé espera']);
      expect(titulos((await chamar('GET', '/api/palavras?busca=perseveranca&serie=Ceia%20do%20Senhor', token: admin)).$2), isEmpty);

      final (st, resumo) = await chamar('POST', '/api/palavras/resumo', token: admin,
          json: {'titulo': 'Em memória de mim', 'texto': '# A mesa\nTexto com **frase**.'});
      expect(st, 200);
      expect(resumo['texto'], startsWith('*Em memória de mim*\nAdministrador'));
      expect(resumo['texto'], contains('• A mesa'));
      expect(resumo['texto'], contains('“frase”'));
    });

        test('o versículo da Palavra passa pelo servidor e entra no histórico', () async {
      final (st, _) = await chamar('POST', '/api/holyrics/ShowVerse', token: admin, json: {'ids': ['46011023', '46011024']});
      expect(st, 200, reason: 'ShowVerse precisa estar entre as ações permitidas');
      final (_, historico) = await chamar('GET', '/api/historico', token: admin);
      expect(jsonEncode(historico), contains('Versículo: 1 Coríntios 11.23-24'));
    });

        test('prévia no editor e importação pelo painel', () async {
      final (st, previa) = await chamar('POST', '/api/palavras/analisar', token: admin, json: {'texto': 'Leia Jo 3.16.\n\nE Os 6.6.'});
      expect(st, 200);
      expect([for (final t in previa['trechos'] as List) (t['referencias'] as List).single['ref']], ['Jo 3.16', 'Os 6.6']);

      final r = await handler(Request('POST', Uri.parse('http://x/api/palavras/importar?nome=sermao.docx'),
          headers: {'authorization': 'Bearer $admin'}, body: docx('<w:p><w:r><w:t>Graça e paz.</w:t></w:r></w:p>')));
      expect(r.statusCode, 200);
      expect(jsonDecode(await r.readAsString())['texto'], 'Graça e paz.');

      final (stG, google) = await chamar('POST', '/api/palavras/google', token: admin, json: {'link': 'https://docs.google.com/document/d/x'});
      expect(stG, 400);
      expect(google['erro'], contains('Administração › Agenda'));

      final pdf = await handler(Request('POST', Uri.parse('http://x/api/palavras/importar?nome=a.pdf'),
          headers: {'authorization': 'Bearer $admin'}, body: [37, 80, 68, 70]));
      expect(pdf.statusCode, 400);
    });
  });
}
