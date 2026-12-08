import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:diako_server/app.dart';
import 'package:diako_server/auth.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/cartazes.dart';
import 'package:diako_server/config.dart';
import 'package:diako_server/configuracoes.dart';
import 'package:diako_server/historico.dart';
import 'package:diako_server/holyrics.dart';
import 'package:diako_server/limpeza_escalas.dart';
import 'package:diako_server/permissoes.dart';
import 'package:diako_server/store.dart';
import 'package:diako_server/usuarios.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('rotas e perfis das escalas', () {
    expect(permissaoDaRota('GET', 'api/escalas'), Permissao.escalasVer);
    expect(permissaoDaRota('PUT', 'api/escalas/x'), Permissao.escalasVer); // o handler confere a escala
    expect(Perfil.comissaoLouvor.toJson()['id'], 'comissao-louvor');
    expect(Perfil.comissaoLouvor.permissoes, containsAll([Permissao.escalasVer, Permissao.escalaLouvor]));
    expect(Perfil.comissaoLouvor.pode(Permissao.escalaPastoral), isFalse);
    expect(Perfil.comissaoLouvor.pode(Permissao.membros), isFalse);
    // Visão geral, Histórico e Status não são da comissão, da gestão da casa nem do pregador.
    for (final p in [Perfil.comissaoLouvor, Perfil.gestaoCasa, Perfil.pregador]) {
      expect(p.pode(Permissao.painel), isFalse, reason: p.id);
    }
    expect(Perfil.secretaria.pode(Permissao.painel), isTrue);
    expect(Perfil.porNome('louvor'), Perfil.louvor);
    expect(Usuario.fromJson({'id': 'x', 'login': 'x', 'perfil': 'louvor'}).toJson()['perfil'], 'louvor');
    expect(Perfil.louvor.permissoes, {Permissao.sessao, Permissao.minhaEscala});
    expect(Perfil.ministro.pode(Permissao.minhaEscala), isTrue);
    expect(Perfil.ministro.pode(Permissao.escalasVer), isFalse);
    expect(Perfil.ministro.pode(Permissao.escalaLouvor), isFalse);
    expect(Perfil.telao.pode(Permissao.escalasVer), isTrue);
    expect(Perfil.telao.pode(Permissao.escalaLouvor), isFalse);
    // DiakoPlayer: só lê escalas e repertório; não edita, não projeta, não entra no painel.
    expect(Perfil.porNome('player'), Perfil.player);
    expect(Perfil.player.permissoes, {Permissao.sessao, Permissao.escalasVer, Permissao.verPastoral, Permissao.verLouvor});
    expect(permissaoDaRota('GET', 'api/escalas/hoje'), Permissao.escalasVer);
    expect(permissaoDaRota('GET', 'api/repertorio'), Permissao.escalasVer);
    expect(Perfil.secretaria.pode(Permissao.escalaLouvor), isFalse);
    expect(Perfil.secretaria.pode(Permissao.escalaPastoral), isFalse);
    expect(Perfil.secretaria.pode(Permissao.acessosEscala), isTrue);
    for (final p in [Perfil.administrador, Perfil.pastor]) {
      expect(p.permissoes, containsAll([Permissao.escalaPastoral, Permissao.escalaLouvor]));
    }
  });

  group('servidor', () {
    late Directory tmp;
    late Store store;
    late Backup backup;
    late Handler handler;
    late Servidor servidor;
    late String admin;
    final avisosLouvor = <Map<String, dynamic>>[];
    final retornosLouvor = <Map<String, dynamic>>[];
    var falharAvisoLouvor = false;
    var falharRetornoLouvor = false;
    Completer<void>? retornoIniciado;
    Completer<void>? liberarRetorno;
    // Quarta-feira, 28/10/2026.
    var agora = DateTime(2026, 10, 28, 10);

    Future<(int, dynamic)> chamar(String metodo, String caminho, {String? token, Object? json}) async {
      final r = await handler(Request(metodo, Uri.parse('http://x$caminho'),
          headers: {if (token != null) 'authorization': 'Bearer $token', 'content-type': 'application/json'},
          body: json == null ? null : jsonEncode(json)));
      final texto = await r.readAsString();
      return (r.statusCode, texto.startsWith('{') || texto.startsWith('[') ? jsonDecode(texto) : texto);
    }

    Future<String> criarUsuario(String login, Perfil perfil) async {
      final (_, j) = await chamar('POST', '/api/admin/usuarios',
          token: admin, json: {'nome': 'Usuário $login', 'login': login, 'perfil': perfil.id});
      final (_, l) = await chamar('POST', '/api/login', json: {'usuario': login, 'senha': j['senhaTemporaria']});
      // Primeiro acesso: a senha temporária só serve para criar a própria.
      await chamar('POST', '/api/eu/senha', token: l['token'] as String, json: {'atual': j['senhaTemporaria'], 'nova': 'senha-propria-1'});
      return l['token'] as String;
    }

    Future<String> membro(String nome, {List<String> ministerios = const [], String? funcao, String? email}) async {
      final (st, m) = await chamar('POST', '/api/membros',
           token: admin, json: {'nome': nome, 'dia': 1, 'mes': 1, 'ministerios': ministerios,
             if (funcao != null) 'funcao': funcao, if (email != null) 'email': email});
      expect(st, 201, reason: '$m');
      return m['id'] as String;
    }

    Future<String> musica(String titulo, {String tom = ''}) async {
      final (st, m) = await chamar('POST', '/api/repertorio', token: admin,
          json: {'titulo': titulo, 'cantor': 'Cantor', 'tomDiakonia': tom});
      expect(st, 201);
      return m['id'] as String;
    }

    Future<Map> mes(String m, {String? token}) async => (await chamar('GET', '/api/escalas?mes=$m', token: token ?? admin)).$2 as Map;
    Map culto(Map escalas, String data) => (escalas['cultos'] as List).firstWhere((c) => c['data'] == data) as Map;
    // Semanas geradas começam em elaboração: libera todas do mês (como quem monta faria na grade).
    Future<void> liberarMes(String m) async {
      final semanas = (await mes(m))['semanas'] as Map;
      for (final MapEntry(key: tipo, value: porSemana) in semanas.entries) {
        for (final semana in (porSemana as Map).keys) {
          await chamar('POST', '/api/escalas/semana', token: admin, json: {'tipo': tipo, 'semana': semana, 'estado': 'firme'});
        }
      }
    }

    setUp(() async {
      avisosLouvor.clear(); falharAvisoLouvor = false;
      retornosLouvor.clear(); falharRetornoLouvor = false;
      retornoIniciado = null; liberarRetorno = null;
      agora = DateTime(2026, 10, 28, 10);
      tmp = await Directory.systemTemp.createTemp('diako_escalas');
      final config = Config.lerJson('{"senhaAdmin":"senha-principal"}', pastaBase: tmp.path);
      store = Store(config.pastaDados);
      await store.carregar();
      final cfg = await Configuracoes.carregar(config, urlDetectada: 'http://192.168.0.10:8080');
      final usuarios = Usuarios(config.pastaDados);
      final auth = Auth(conferirSenha: cfg.conferirSenha, pastaDados: config.pastaDados, usuarios: usuarios);
      backup = Backup(pastaDados: config.pastaDados, configuracoes: cfg.publicas);
      servidor = Servidor(
        store: store,
        auth: auth,
        holyrics: HolyricsDireto(host: 'h', porta: 1, token: 't', cliente: MockClient((_) async => http.Response('{}', 200))),
        cartazes: Cartazes(config.pastaCartazes),
        backup: backup,
        pastaWeb: (Directory(p.join(tmp.path, 'web'))..createSync()).path,
        urlOracao: cfg.urlOracao,
        cartazesNoHolyrics: false,
        historico: Historico(config.pastaDados),
        cfg: cfg,
        enviarAvisoSugestaoLouvor: (resumo, destinatarios, url) async {
          avisosLouvor.add({'resumo': resumo, 'destinatarios': destinatarios, 'url': url});
          if (falharAvisoLouvor) throw StateError('SMTP indisponível');
        },
        enviarRetornoSugestaoLouvor: (resumo, destinatario, url) async {
          retornosLouvor.add({'resumo': resumo, 'destinatario': destinatario, 'url': url});
          retornoIniciado?.complete();
          await liberarRetorno?.future;
          if (falharRetornoLouvor) throw StateError('SMTP indisponível');
        },
        relogio: () => agora,
        clienteYoutube: MockClient((req) async => req.url.queryParameters['url']!.endsWith('PrivAdoXyz1')
            ? http.Response('Unauthorized', 401)
            : http.Response.bytes(utf8.encode(jsonEncode({'title': 'Isaias Saad - Bondade de Deus (Ao Vivo)', 'author_name': 'Isaias Saad'})), 200)),
      );
      handler = servidor.handler;
      final (_, l) = await chamar('POST', '/api/login', json: {'senha': 'senha-principal'});
      admin = l['token'] as String;
    });
    tearDown(() async {
      await store.fechar();
      await tmp.delete(recursive: true);
    });

    test('histórico de tons usa escalas até hoje, por vínculo, com ministros e permissão de consulta', () async {
      final id = await musica('Canção', tom: 'G');
      final ana = await membro('Ana', ministerios: ['Louvor']);
      final bia = await membro('Bia', ministerios: ['Louvor']);
      Future<void> salvar(String cultoId, String data, String hora, String tom,
          {List<String> ministros = const [], bool louvor = true, String? vinculo}) async {
        await store.salvar('escalas', {
          'id': cultoId, 'data': data, 'hora': hora, 'nome': 'Culto', 'escalaLouvor': louvor,
          'louvor': {'Ministro': ministros},
          'musicas': [{'titulo': 'Canção', 'repertorioId': vinculo ?? id, 'tom': tom}],
        });
      }
      await salvar('antigo', '2024-01-01', '19:00', 'D', ministros: [ana]);
      await salvar('hoje-manha', '2026-10-28', '09:00', 'A', ministros: [ana, bia]);
      await salvar('hoje-noite', '2026-10-28', '19:00', '');
      await salvar('futuro', '2026-10-29', '19:00', 'F');
      await salvar('sem-louvor', '2026-10-27', '19:00', 'F', louvor: false);
      await salvar('outra', '2026-10-27', '19:00', 'F', vinculo: 'outro-id');
      final url = '/api/repertorio/$id/historico';
      var resultado = (await chamar('GET', url, token: admin)).$2 as List;
      expect(resultado.map((r) => r['cultoId']), ['hoje-noite', 'hoje-manha', 'antigo']);
      expect(resultado.map((r) => r['tom']), ['', 'A', 'D']);
      expect(resultado.first['ministros'], isEmpty);
      expect(resultado[1]['ministros'], [{'id': ana, 'nome': 'Ana'}, {'id': bia, 'nome': 'Bia'}]);
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Inativo'});
      final secretaria = await criarUsuario('consulta-tons', Perfil.secretaria);
      expect((await chamar('GET', url, token: secretaria)).$1, 200);
      expect((await chamar('GET', url)).$1, 401);
      final integrante = await criarUsuario('sem-repertorio', Perfil.integrante);
      expect((await chamar('GET', url, token: integrante)).$1, 403);
      expect((await chamar('GET', '/api/repertorio/inexistente/historico', token: admin)).$1, 404);
      final vazio = await musica('Sem uso');
      expect((await chamar('GET', '/api/repertorio/$vazio/historico', token: admin)).$2, isEmpty);
      await salvar('antigo', '2024-01-01', '19:00', 'E', ministros: [bia]);
      resultado = (await chamar('GET', url, token: admin)).$2 as List;
      expect(resultado.last['tom'], 'E');
    });

    test('tom do ministro e histórico chegam a quem monta a escala e ao ministro na Minha Escala', () async {
      final id = await musica('Canção', tom: 'G');
      final outra = await musica('Outra', tom: 'C');
      final ana = await membro('Ana', ministerios: ['Louvor']);
      final bia = await membro('Bia', ministerios: ['Louvor']);
      Future<void> salvar(String cultoId, String data, String tom, List<String> ministros, {String? vinculo}) =>
          store.salvar('escalas', {
            'id': cultoId, 'data': data, 'hora': '19:00', 'nome': 'Culto', 'escalaLouvor': true,
            'louvor': {'Ministro': ministros},
            'musicas': [{'titulo': 'Canção', 'repertorioId': vinculo ?? id, 'tom': tom}],
          });
      await salvar('antigo', '2026-01-04', 'D', [ana]);
      await salvar('recente', '2026-10-25', 'A', [ana, bia]);
      await salvar('sem-tom', '2026-10-27', '', [ana]);
      await salvar('futuro', '2026-11-01', 'F', [ana]);
      await salvar('da-bia', '2026-10-26', 'E', [bia], vinculo: outra);
      // O último tom preenchido, só até hoje; vale para quem tinha a pessoa entre os ministros.
      expect((await chamar('GET', '/api/repertorio/tons?ministro=$ana', token: admin)).$2, {id: {'tom': 'A', 'data': '2026-10-25'}});
      expect((await chamar('GET', '/api/repertorio/tons?ministro=$bia', token: admin)).$2,
          {id: {'tom': 'A', 'data': '2026-10-25'}, outra: {'tom': 'E', 'data': '2026-10-26'}});
      expect((await chamar('GET', '/api/repertorio/tons', token: admin)).$2, isEmpty);
      expect((await chamar('GET', '/api/repertorio/tons?ministro=$ana')).$1, 401);

      final ministro = await criarUsuario('ana.tons', Perfil.ministro);
      final usuarios = (await chamar('GET', '/api/acessos-escala', token: admin)).$2['usuarios'] as List;
      expect((await chamar('POST', '/api/acessos-escala/vincular', token: admin,
          json: {'usuarioId': usuarios.firstWhere((u) => u['login'] == 'ana.tons')['id'], 'membroId': ana})).$1, 200);
      final minha = (await chamar('GET', '/api/minha-escala', token: ministro)).$2 as Map;
      expect(minha['membroId'], ana);
      final cancao = (minha['repertorio'] as List).firstWhere((m) => m['id'] == id) as Map;
      expect(cancao['tomMinistro'], 'A');
      expect(cancao['dataTomMinistro'], '2026-10-25');
      expect((minha['repertorio'] as List).firstWhere((m) => m['id'] == outra).containsKey('tomMinistro'), false);
      final (st, historico) = await chamar('GET', '/api/minha-escala/repertorio/$id/historico', token: ministro);
      expect(st, 200);
      expect((historico as List).map((r) => r['cultoId']), ['sem-tom', 'recente', 'antigo']);
      expect((await chamar('GET', '/api/minha-escala/repertorio/inexistente/historico', token: ministro)).$1, 404);
      // Sem a permissão de escolher músicas, nem o histórico nem o membroId.
      final integrante = await criarUsuario('integrante.tons', Perfil.integrante);
      expect((await chamar('GET', '/api/minha-escala/repertorio/$id/historico', token: integrante)).$1, 403);
      expect((await chamar('GET', '/api/minha-escala/repertorio/$id/historico')).$1, 401);
    });

    Future<String> contaLouvor(String login, {bool louvor = true, String? email}) async {
      final pessoa = await membro(login, ministerios: [louvor ? 'Louvor' : 'Recepção'], email: email);
      final token = await criarUsuario(login, Perfil.integrante);
      final usuarios = (await chamar('GET', '/api/acessos-escala', token: admin)).$2['usuarios'] as List;
      await chamar('POST', '/api/acessos-escala/vincular', token: admin,
          json: {'usuarioId': usuarios.firstWhere((u) => u['login'] == login)['id'], 'membroId': pessoa});
      return token;
    }

    test('solicitante recebe confirmação e decisão no e-mail da ficha sem dados internos nem duplicação', () async {
      final token = await contaLouvor('retorno.sugere', email: 'ana@example.com');
      final corpo = {'titulo': 'Canção de retorno', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK',
        'email': 'forjado@example.com'};
      final (st, nova) = await chamar('POST', '/api/minha-escala/sugestoes', token: token, json: corpo);
      expect(st, 201);
      final id = nova['id'] as String;
      expect(retornosLouvor, hasLength(1));
      expect(retornosLouvor.single['destinatario'], 'ana@example.com');
      expect(retornosLouvor.single['resumo']['situacao'], 'Em análise');
      expect(retornosLouvor.single['url'], endsWith('/minha-escala'));
      expect(avisosLouvor, isEmpty, reason: 'Sem destinatários da comissão, ainda confirma ao solicitante.');
      expect((await chamar('POST', '/api/minha-escala/sugestoes', token: token, json: corpo)).$1, 409);
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'observacoesInternas': 'Somente comissão'});
      expect(retornosLouvor, hasLength(1));
      final resultados = await Future.wait([for (var i = 0; i < 2; i++)
        chamar('PUT', '/api/repertorio/$id', token: admin,
          json: {'status': 'OK', 'justificativaSugestao': 'Aprovada para o próximo mês.'})]);
      expect(resultados.every((r) => r.$1 == 200), true);
      expect(retornosLouvor, hasLength(2));
      final retorno = retornosLouvor.last['resumo'];
      expect(retorno['situacao'], 'Aprovada');
      expect(retorno['justificativa'], 'Aprovada para o próximo mês.');
      expect(jsonEncode(retornosLouvor), isNot(contains('Somente comissão')));
      expect(retorno.containsKey('observacoesInternas'), false);
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'justificativaSugestao': 'Texto revisado.'});
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Inativo'});
      expect(retornosLouvor, hasLength(2), reason: 'Edição comum ou inativação de música aprovada não são nova decisão.');
      final minhas = (await chamar('GET', '/api/minha-escala/sugestoes', token: token)).$2;
      expect(jsonEncode(minhas), isNot(contains('Somente comissão')));
      expect(jsonEncode(minhas), isNot(contains('notificacao')));
    });

    test('solicitante é avisado da não aprovação com resposta e de uma nova decisão após reabertura', () async {
      final token = await contaLouvor('recusa.sugere', email: 'bia@example.com');
      final (_, nova) = await chamar('POST', '/api/minha-escala/sugestoes', token: token,
        json: {'titulo': 'Sugestão avaliada', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'});
      final id = nova['id'];
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Inativo'})).$1, 400);
      expect(retornosLouvor, hasLength(1));
      await chamar('PUT', '/api/repertorio/$id', token: admin,
        json: {'status': 'Inativo', 'justificativaSugestao': 'Não se encaixa neste momento.', 'observacoesInternas': 'Reservado'});
      expect(retornosLouvor.last['resumo']['situacao'], 'Não aprovada');
      expect(retornosLouvor.last['resumo']['justificativa'], 'Não se encaixa neste momento.');
      expect(jsonEncode(retornosLouvor), isNot(contains('Reservado')));
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Sugestão'});
      expect(retornosLouvor, hasLength(2));
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'});
      expect(retornosLouvor, hasLength(3));
      expect(retornosLouvor.last['resumo']['situacao'], 'Aprovada');
    });

    test('sem e-mail válido na ficha não envia retorno e usa cadastro atualizado na deliberação', () async {
      final token = await contaLouvor('sememail.sugere');
      final (_, nova) = await chamar('POST', '/api/minha-escala/sugestoes', token: token,
        json: {'titulo': 'Sem email', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'});
      expect(retornosLouvor, isEmpty);
      final id = nova['id'] as String;
      final pessoaId = store.buscar('repertorio', id)!['sugestao']['membroId'] as String;
      final pessoa = store.buscar('membros', pessoaId)!;
      await store.salvar('membros', {...pessoa, 'email': 'invalido'});
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'});
      expect(retornosLouvor, isEmpty);
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Sugestão'});
      await store.salvar('membros', {...pessoa, 'email': 'novo@example.com'});
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'});
      expect(retornosLouvor.single['destinatario'], 'novo@example.com');
    });

    test('falha de e-mail ao solicitante não perde envio nem decisão e não reenvia ao salvar novamente', () async {
      final token = await contaLouvor('falharetorno.sugere', email: 'ana@example.com');
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'emailSugestoesLouvor': 'lider@example.com'});
      falharRetornoLouvor = true;
      final (st, nova) = await chamar('POST', '/api/minha-escala/sugestoes', token: token,
        json: {'titulo': 'Falha retorno', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'});
      expect(st, 201);
      expect(avisosLouvor, hasLength(1));
      final id = nova['id'] as String;
      expect(store.buscar('repertorio', id)!['sugestao']['notificacaoRecebimento'], 'falha');
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'})).$1, 200);
      expect(store.buscar('repertorio', id)!['sugestao']['situacao'], 'Aprovada');
      expect(store.buscar('repertorio', id)!['sugestao']['notificacaoDecisao'], 'falha');
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'});
      expect(retornosLouvor, hasLength(2));
    });

    test('SMTP lento não bloqueia outras músicas nem sobrescreve uma deliberação mais recente', () async {
      final token = await contaLouvor('lentoretorno.sugere', email: 'ana@example.com');
      final (_, nova) = await chamar('POST', '/api/minha-escala/sugestoes', token: token,
        json: {'titulo': 'Envio lento', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'});
      final id = nova['id'] as String;
      retornoIniciado = Completer<void>(); liberarRetorno = Completer<void>();
      final decisao = chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'});
      await retornoIniciado!.future;
      final outra = musica('Outra música durante SMTP');
      try {
        await outra.timeout(const Duration(seconds: 2));
        await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Sugestão'}).timeout(const Duration(seconds: 2));
      } finally {
        liberarRetorno!.complete();
        await decisao;
        await outra;
      }
      expect(store.buscar('repertorio', id)!['sugestao']['situacao'], 'Em análise');
      expect(store.buscar('repertorio', id)!['sugestao']['notificacaoDecisao'], 'nao_aplicavel');
    });

    test('retorno exige apenas SMTP de saída e não depende de destinatários administrativos', () async {
      expect(servidor.cfg!.retornoSugestaoLouvorConfigurado, false);
      expect((await chamar('PUT', '/api/admin/configuracoes', token: admin,
        json: {'smtpHost': 'smtp.example.com', 'smtpRemetente': 'diako@example.com'})).$1, 200);
      expect(servidor.cfg!.retornoSugestaoLouvorConfigurado, true);
      expect(servidor.cfg!.avisoSugestaoLouvorConfigurado, false);
      expect(servidor.cfg!.smtpConfigurado, false);
    });

    test('sem SMTP configurado o recebimento e a decisão continuam registrados', () async {
      final token = await contaLouvor('semsmtp.sugere', email: 'ana@example.com');
      handler = Servidor(store: store, auth: servidor.auth, holyrics: servidor.holyrics,
        cartazes: servidor.cartazes, backup: backup, pastaWeb: servidor.pastaWeb,
        urlOracao: servidor.cfg!.urlOracao, cartazesNoHolyrics: false,
        historico: servidor.historico, cfg: servidor.cfg).handler;
      final (st, nova) = await chamar('POST', '/api/minha-escala/sugestoes', token: token,
        json: {'titulo': 'Sem SMTP', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'});
      expect(st, 201);
      final id = nova['id'] as String;
      expect(store.buscar('repertorio', id)!['sugestao']['notificacaoRecebimento'], 'nao_configurado');
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'})).$1, 200);
      expect(store.buscar('repertorio', id)!['sugestao']['notificacaoDecisao'], 'nao_configurado');
      expect(store.buscar('repertorio', id)!['sugestao']['situacao'], 'Aprovada');
    });

    test('integrante sugere louvor em análise e acompanha só os próprios envios', () async {
      final ana = await contaLouvor('ana.sugere');
      final bia = await contaLouvor('bia.sugere');
      expect((await chamar('GET', '/api/minha-escala', token: ana)).$2['podeSugerirLouvor'], true);
      final (st, sugestao) = await chamar('POST', '/api/minha-escala/sugestoes', token: ana, json: {
        'titulo': 'Nova canção', 'cantor': 'Cantora', 'referencia': 'https://youtu.be/AbCdEfGhIjK',
        'compositor': 'Compositora', 'tomOriginal': 'G', 'observacoes': 'Para o próximo mês',
        'status': 'OK', 'ativo': true, 'usuarioId': 'outra-pessoa', 'observacoesInternas': 'Não deve entrar',
      });
      expect(st, 201, reason: '$sugestao');
      final id = sugestao['id'] as String;
      final doc = store.buscar('repertorio', id)!;
      expect(doc['status'], 'Sugestão'); expect(doc['ativo'], false);
      expect(doc['observacoesInternas'], isNot('Não deve entrar'));
      expect(doc['sugestao']['nome'], 'ana.sugere');
      expect(doc['sugestao']['usuarioId'], isNot('outra-pessoa'));
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'ativo': true});
      expect(store.buscar('repertorio', id)!['ativo'], false, reason: 'Sem aprovação não pode ser liberada por clientes antigos.');
      final minhas = (await chamar('GET', '/api/minha-escala/sugestoes', token: ana)).$2 as List;
      expect(minhas.single['situacao'], 'Em análise');
      expect(minhas.single.containsKey('sugestao'), false);
      expect((await chamar('GET', '/api/minha-escala/sugestoes', token: bia)).$2, isEmpty);
      expect((await chamar('PUT', '/api/repertorio/$id', token: ana, json: {'status': 'OK'})).$1, 403);
      expect((await chamar('POST', '/api/minha-escala/sugestoes', token: bia, json: {
        'titulo': 'Outra versão', 'cantor': 'Outro', 'referencia': 'https://www.youtube.com/watch?v=AbCdEfGhIjK',
      })).$1, 409);
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Inativo'})).$1, 400);
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin,
          json: {'status': 'Inativo', 'justificativaSugestao': 'Não se encaixa no repertório atual.'})).$1, 200);
      final resultado = (await chamar('GET', '/api/minha-escala/sugestoes', token: ana)).$2 as List;
      expect(resultado.single['situacao'], 'Não aprovada');
      expect(resultado.single['justificativa'], 'Não se encaixa no repertório atual.');
      await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'justificativaSugestao': 'Resposta revisada.'});
      expect((await chamar('GET', '/api/minha-escala/sugestoes', token: ana)).$2.single['justificativa'], 'Resposta revisada.');
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'})).$1, 200);
      expect((await chamar('GET', '/api/minha-escala/sugestoes', token: ana)).$2.single['situacao'], 'Aprovada');
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Sugestão'})).$1, 200);
      expect(store.buscar('repertorio', id)!['ativo'], false);
      expect((await chamar('GET', '/api/minha-escala/sugestoes', token: ana)).$2.single['situacao'], 'Em análise');
    });

    test('sugestões exigem vínculo no louvor e vídeo válido, sem acesso ao cadastro interno', () async {
      final recepcao = await contaLouvor('recepcao.sugere', louvor: false);
      final integrante = await contaLouvor('louvor.sugere');
      final corpo = {'titulo': 'Canção', 'cantor': 'Cantor', 'referencia': 'https://example.com/video'};
      expect((await chamar('POST', '/api/minha-escala/sugestoes', token: integrante, json: corpo)).$1, 400);
      expect((await chamar('POST', '/api/minha-escala/sugestoes', token: recepcao, json: corpo)).$1, 403);
      expect((await chamar('POST', '/api/minha-escala/sugestoes', json: corpo)).$1, 401);
      final (yst, infoVideo) = await chamar('GET',
          '/api/minha-escala/sugestoes/youtube?link=${Uri.encodeQueryComponent('https://youtu.be/AbCdEfGhIjK')}', token: integrante);
      expect(yst, 200);
      expect(infoVideo['titulo'], 'Bondade de Deus');
      expect(infoVideo['cantor'], 'Isaias Saad');
      expect((await chamar('GET', '/api/minha-escala/sugestoes/youtube?link=https://example.com/x', token: integrante)).$1, 400);
      expect((await chamar('GET', '/api/minha-escala/sugestoes/youtube?link=https://youtu.be/PrivAdoXyz1', token: integrante)).$1, 404);
      expect((await chamar('GET', '/api/minha-escala/sugestoes/youtube?link=https://youtu.be/AbCdEfGhIjK', token: recepcao)).$1, 403);
      expect((await chamar('GET', '/api/minha-escala/sugestoes/youtube?link=https://youtu.be/AbCdEfGhIjK')).$1, 401);
      expect((await chamar('GET', '/api/minha-escala', token: recepcao)).$2['podeSugerirLouvor'], false);
      expect(store.listar('repertorio'), isEmpty);
    });

    test('só a Administração exclui música, sugestão e artista do repertório', () async {
      final (_, artista) = await chamar('POST', '/api/repertorio/artistas', token: admin, json: {'nome': 'Perfil excluível'});
      final musicaId = await musica('Música para excluir');
      expect((await chamar('PUT', '/api/repertorio/$musicaId', token: admin,
          json: {'cantorIds': [artista['id']]})).$1, 200);
      final integrante = await contaLouvor('exclusao.sugere');
      final (_, sugestao) = await chamar('POST', '/api/minha-escala/sugestoes', token: integrante,
          json: {'titulo': 'Sugestão excluível', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'});
      final sugestaoId = sugestao['id'] as String;
      expect((await chamar('DELETE', '/api/repertorio/$musicaId', token: integrante)).$1, 403);
      expect((await chamar('DELETE', '/api/repertorio/artistas/${artista['id']}', token: integrante)).$1, 403);
      expect((await chamar('DELETE', '/api/repertorio/$sugestaoId', token: integrante)).$1, 403);
      await store.salvar('escalas', {'id': 'culto-exclusao', 'musicas': [{'repertorioId': musicaId, 'titulo': 'Música para excluir'}]});
      final (emUso, aviso) = await chamar('DELETE', '/api/repertorio/$musicaId', token: admin);
      expect(emUso, 409);
      expect(jsonEncode(aviso), contains('Inativo'));
      await store.excluir('escalas', 'culto-exclusao');
      final (artistaOk, artistaAviso) = await chamar('DELETE', '/api/repertorio/artistas/${artista['id']}', token: admin);
      expect(artistaOk, 200);
      expect(artistaAviso['musicas'], 1);
      expect(store.buscar('artistasRepertorio', artista['id'] as String), isNull);
      expect(store.buscar('repertorio', musicaId)!.containsKey('cantorIds'), false);
      expect((await chamar('DELETE', '/api/repertorio/$musicaId', token: admin)).$1, 200);
      expect(store.buscar('repertorio', musicaId), isNull);
      expect((await chamar('DELETE', '/api/repertorio/$sugestaoId', token: admin)).$1, 200);
      expect(store.buscar('repertorio', sugestaoId), isNull);
    });

    test('destinatários de sugestões são configuráveis, validados e sem repetição', () async {
      expect((await chamar('PUT', '/api/admin/configuracoes', token: admin,
          json: {'emailSugestoesLouvor': 'lider@example.com; EQUIPE@example.com, lider@example.com'})).$1, 200);
      final cfg = (await chamar('GET', '/api/admin/configuracoes', token: admin)).$2;
      expect(cfg['emailSugestoesLouvor'], 'lider@example.com, equipe@example.com');
      expect((await chamar('PUT', '/api/admin/configuracoes', token: admin,
          json: {'emailSugestoesLouvor': 'invalido'})).$1, 400);
    });

    test('nova sugestão notifica todos os destinatários uma vez, sem reenviar duplicata concorrente', () async {
      final token = await contaLouvor('email.sugere');
      await chamar('PUT', '/api/admin/configuracoes', token: admin,
          json: {'emailSugestoesLouvor': 'lider@example.com, equipe@example.com'});
      final corpo = {'titulo': 'Canção do email', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'};
      final resultados = await Future.wait([
        chamar('POST', '/api/minha-escala/sugestoes', token: token, json: corpo),
        chamar('POST', '/api/minha-escala/sugestoes', token: token, json: corpo),
      ]);
      expect(resultados.map((r) => r.$1), containsAll([201, 409]));
      expect(avisosLouvor, hasLength(1));
      expect(avisosLouvor.single['destinatarios'], ['lider@example.com', 'equipe@example.com']);
      expect(avisosLouvor.single['resumo']['titulo'], 'Canção do email');
      expect(avisosLouvor.single['url'], contains('/painel?aba=repertorio&musica='));
      expect(store.listar('repertorio').single['sugestao']['notificacao'], 'enviado');
      expect(resultados.firstWhere((r) => r.$1 == 201).$2.containsKey('notificacao'), false);
    });

    test('falha no SMTP e falta de configuração não impedem registrar sugestões', () async {
      final token = await contaLouvor('falha.sugere');
      final corpo = {'titulo': 'Sem email', 'cantor': 'Cantor', 'referencia': 'https://youtu.be/AbCdEfGhIjK'};
      final (st, primeira) = await chamar('POST', '/api/minha-escala/sugestoes', token: token, json: corpo);
      expect(st, 201);
      expect(store.buscar('repertorio', primeira['id'])!['sugestao']['notificacao'], 'nao_configurado');
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'emailSugestoesLouvor': 'lider@example.com'});
      falharAvisoLouvor = true;
      final (st2, segunda) = await chamar('POST', '/api/minha-escala/sugestoes', token: token,
          json: {...corpo, 'titulo': 'Falha no email', 'referencia': 'https://youtu.be/ZyXwVuTsRqP'});
      expect(st2, 201);
      final atual = store.buscar('repertorio', segunda['id'])!;
      expect(atual['status'], 'Sugestão');
      expect(atual['sugestao']['notificacao'], 'falha');
      await chamar('PUT', '/api/repertorio/${segunda['id']}', token: admin,
          json: {'observacoesInternas': 'Não pode aparecer', 'sugestao': {'usuarioId': 'adulterado'}});
      final minhas = (await chamar('GET', '/api/minha-escala/sugestoes', token: token)).$2 as List;
      expect(minhas, hasLength(2));
      expect(jsonEncode(minhas), isNot(contains('Não pode aparecer')));
      expect(jsonEncode(minhas), isNot(contains('lider@example.com')));
      final leitor = await criarUsuario('telao.sugestoes', Perfil.telao);
      final lista = (await chamar('GET', '/api/repertorio', token: leitor)).$2 as List;
      expect(lista.every((m) => !m.containsKey('sugestao')), true);
      final zip = await backup.gerarZip();
      await store.substituir('repertorio', []);
      await Restauracao(store: store, backup: backup, pastaDados: store.pasta,
          pastaCartazes: p.join(tmp.path, 'cartazes')).restaurar(zip);
      expect(store.buscar('repertorio', segunda['id'])!['sugestao']['notificacao'], 'falha');
    });

    test('artistas internos reutilizáveis com vários vínculos por música', () async {
      final (status, artista) = await chamar('POST', '/api/repertorio/artistas', token: admin,
          json: {'nome': 'Ana', 'biografia': 'História da Ana', 'origem': 'Brasil', 'links': ['https://example.com/ana']});
      expect(status, 201);
      final id = artista['id'];
      final (_, outro) = await chamar('POST', '/api/repertorio/artistas', token: admin, json: {'nome': 'Bia'});
      final musicaId = await musica('Com artistas');
      expect((await chamar('PUT', '/api/repertorio/$musicaId', token: admin,
          json: {'biografiaCantor': 'Texto novo no lugar errado'})).$1, 400);
      await store.salvar('repertorio', {...store.buscar('repertorio', musicaId)!, 'biografiaCantor': 'Texto antigo'});
      final (st, vinculada) = await chamar('PUT', '/api/repertorio/$musicaId', token: admin,
          json: {'cantorIds': [id, outro['id']], 'compositorIds': [id]});
      expect(st, 200);
      expect(vinculada['cantorIds'], [id, outro['id']]);
      expect(vinculada['compositorIds'], [id]);
      await chamar('PUT', '/api/repertorio/artistas/$id', token: admin, json: {'biografia': 'Atualizada'});
      final artistas = (await chamar('GET', '/api/repertorio/artistas', token: admin)).$2 as List;
      expect(artistas.firstWhere((a) => a['id'] == id)['biografia'], 'Atualizada');
      expect(store.buscar('repertorio', musicaId)!['biografiaCantor'], 'Texto antigo');
      expect((await chamar('PUT', '/api/repertorio/$musicaId', token: admin,
          json: {'cantorIds': ['inexistente']})).$1, 400);
      expect((await chamar('PUT', '/api/repertorio/$musicaId', token: admin,
          json: {'cantorIds': [id, id]})).$1, 400);
      expect((await chamar('POST', '/api/repertorio/artistas', token: admin,
          json: {'nome': 'Inseguro', 'foto': 'javascript:alert(1)'})).$1, 400);
      final leitor = await criarUsuario('artistas.leitor', Perfil.telao);
      expect((await chamar('GET', '/api/repertorio/artistas', token: leitor)).$1, 403);
      expect((await chamar('POST', '/api/repertorio/artistas', token: leitor, json: {'nome': 'Não'})).$1, 403);
      expect((await chamar('PUT', '/api/repertorio/artistas/$id', token: leitor, json: {'nome': 'Não'})).$1, 403);
      final lista = (await chamar('GET', '/api/repertorio', token: leitor)).$2 as List;
      final semDadosInternos = lista.firstWhere((m) => m['id'] == musicaId) as Map;
      for (final campo in ['cantorIds', 'compositorIds', 'biografiaCantor', 'biografiaCompositor']) {
        expect(semDadosInternos.containsKey(campo), isFalse, reason: campo);
      }
      expect((await chamar('GET', '/api/repertorio/artistas')).$1, 401);
    });

    test('CSV antigo carrega biografias no artista, sem reintroduzir os campos na música', () async {
      const csv = 'Louvor,Cantor,Compositor,Resumo Biografia Cantor,Resumo Biografia Compositor\n'
          'Carga de biografias,Ana,Ana,História da Ana,História da Ana';
      final (st, carga) = await chamar('POST', '/api/repertorio/importar', token: admin, json: {'csv': csv});
      expect(st, 200); expect(carga['importadas'], 1);
      final m = store.listar('repertorio').singleWhere((m) => m['titulo'] == 'Carga de biografias');
      expect(m.containsKey('biografiaCantor'), isFalse);
      expect(m.containsKey('biografiaCompositor'), isFalse);
      expect(m['cantorIds'], m['compositorIds']);
      expect(store.listar('artistasRepertorio').single['biografia'], 'História da Ana');
      await chamar('POST', '/api/repertorio/importar', token: admin, json: {'csv': csv});
      expect(store.listar('artistasRepertorio'), hasLength(1));
      expect((await chamar('POST', '/api/repertorio', token: admin,
          json: {'titulo': 'Nova', 'cantor': 'Ana', 'biografiaCompositor': 'Lugar errado'})).$1, 400);
    });

    test('ficha da música sugere título e cantor pelo link do YouTube, só para quem edita o louvor', () async {
      final (st, info) = await chamar('GET', '/api/repertorio/youtube?link=${Uri.encodeQueryComponent('https://youtu.be/AbCdEfGhIjK')}', token: admin);
      expect(st, 200);
      expect(info, {'titulo': 'Bondade de Deus', 'cantor': 'Isaias Saad', 'tituloVideo': 'Isaias Saad - Bondade de Deus (Ao Vivo)', 'canal': 'Isaias Saad'});
      expect((await chamar('GET', '/api/repertorio/youtube?link=https://example.com/x', token: admin)).$1, 400);
      expect((await chamar('GET', '/api/repertorio/youtube?link=https://youtu.be/PrivAdoXyz1', token: admin)).$1, 404);
      final secretaria = await criarUsuario('secretaria-yt', Perfil.secretaria);
      expect((await chamar('GET', '/api/repertorio/youtube?link=https://youtu.be/AbCdEfGhIjK', token: secretaria)).$1, 403);
      expect((await chamar('GET', '/api/repertorio/youtube?link=https://youtu.be/AbCdEfGhIjK')).$1, 401);
    });

    test('horários do site têm participação independente e reversível nas escalas', () async {
      const horarios = 'Domingo — 19h\nQuarta — 20h — Culto de oração';
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': horarios});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final quarta = culto(await mes('2026-11'), '2026-11-04');
      final id = quarta['id'];
      final pessoa = await membro('Ana', ministerios: ['Louvor']);
      await chamar('PUT', '/api/escalas/$id', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [pessoa]});
      final (st, _) = await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {
        'cultosEscalas': {'3@20:00': {'pastoral': true, 'louvor': false}},
      });
      expect(st, 200);
      final (stExtra, extra) = await chamar('POST', '/api/escalas', token: admin,
          json: {'data': '2027-01-06', 'hora': '20h', 'nome': 'Culto extra'});
      expect(stExtra, 201);
      expect(extra['funcoes']['louvor'], isEmpty);
      var nov = await mes('2026-11');
      expect(culto(nov, '2026-11-04')['funcoes']['pastoral'], isNotEmpty);
      expect(culto(nov, '2026-11-04')['funcoes']['louvor'], isEmpty);
      expect(culto(nov, '2026-11-04')['louvor'], isEmpty);
      expect(nov['whatsapp']['louvor'], isNot(contains('04/11')));
      expect(nov['avisos']['louvor'].toString(), isNot(contains('04/11')));
      expect((await chamar('PUT', '/api/escalas/$id', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [pessoa]})).$1, 400);
      expect((await chamar('PUT', '/api/escalas/$id', token: admin, json: {'musicas': []})).$1, 400);
      final publico = (await chamar('GET', '/api/public/inicio')).$2;
      expect(publico['cultos'].toString(), contains('Quarta'));
      expect((await chamar('GET', '/api/escalas/pdf?mes=2026-11&tipo=louvor&formato=paisagem', token: admin)).$1, 400);
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {
        'cultosEscalas': {'3@20:00': {'pastoral': false, 'louvor': false, 'infantil': false, 'recepcao': false}},
      });
      nov = await mes('2026-11');
      expect((nov['cultos'] as List).length, 5);
      final futuros = (await chamar('GET', '/api/escalas/hoje?todos=1', token: admin)).$2['cultos'] as List;
      expect(futuros.any((c) => c['data'] == '2026-11-04'), isFalse);
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-12'});
      expect(((await mes('2026-12'))['cultos'] as List).length, 4);
      agora = DateTime(2026, 11, 5, 10);
      expect((await mes('2026-11'))['cultos'].any((c) => c['id'] == id), isFalse,
          reason: 'Ao passar o dia, o culto desativado não reaparece no histórico.');
      agora = DateTime(2026, 10, 28, 10);
      // Não apaga alocações: reativar recupera o que já estava salvo.
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'cultosEscalas': {}});
      expect(culto(await mes('2026-11'), '2026-11-04')['louvor']['Vocal'].single['nome'], 'Ana');
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-12'});
      expect(((await mes('2026-12'))['cultos'] as List).length, 9);
    });

    test('desativação reconhece culto gerado antes da mudança de horário', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin,
          json: {'siteCultos': 'Domingo — 09h\nQuarta — 19h\nSábado — 16h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final antes = await mes('2026-11');
      final idQuarta = culto(antes, '2026-11-04')['id'];
      final pessoa = await membro('Ana', ministerios: ['Louvor']);
      await chamar('PUT', '/api/escalas/$idQuarta', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [pessoa]});
      final (_, extra) = await chamar('POST', '/api/escalas', token: admin,
          json: {'data': '2026-11-04', 'hora': '10h', 'nome': 'Encontro especial'});
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {
        'siteCultos': 'Domingo — 09h\nQuarta — 19h30\nSábado — 17h',
        'cultosEscalas': {
          '7@09:00': {'pastoral': true, 'louvor': true},
          '3@19:30': {'pastoral': false, 'louvor': false, 'infantil': false, 'recepcao': false},
          '6@17:00': {'pastoral': false, 'louvor': false, 'infantil': false, 'recepcao': false},
        },
      });
      final depois = await mes('2026-11');
      expect((depois['cultos'] as List).length, 6); // domingos + encontro especial
      expect((depois['cultos'] as List).any((c) => c['id'] == extra['id']), isTrue);
      expect((await chamar('GET', '/api/escalas/hoje?todos=1', token: admin)).$2['cultos'].any((c) => c['id'] == idQuarta), isFalse);
      expect(store.buscar('escalas', idQuarta)!['louvor']['Vocal'], [pessoa]);
      // Instalação sobre dados antigos: a configuração já existe, mas os flags não.
      final registroAntigo = {...store.buscar('escalas', idQuarta)!}
        ..remove('escalaPastoral')
        ..remove('escalaLouvor');
      await store.salvar('escalas', registroAntigo);
      await servidor.sincronizarParticipacaoCultos();
      expect(store.buscar('escalas', idQuarta)!['escalaLouvor'], isFalse);
      expect(store.buscar('escalas', idQuarta)!['escalaPastoral'], isFalse);
      agora = DateTime(2026, 11, 5);
      expect((await mes('2026-11'))['cultos'].any((c) => c['id'] == idQuarta), isFalse,
          reason: 'O culto desativado permanece fora após passar a data.');
    });

    test('não associa horário antigo quando há dois cultos no mesmo dia da semana', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 20h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {
        'siteCultos': 'Domingo — 09h\nDomingo — 19h',
        'cultosEscalas': {
          '7@09:00': {'pastoral': true, 'louvor': true},
          '7@19:00': {'pastoral': false, 'louvor': false, 'infantil': false, 'recepcao': false},
        },
      });
      expect((await mes('2026-11'))['cultos'].length, 5);
      expect(culto(await mes('2026-11'), '2026-11-01')['funcoes']['louvor'], isNotEmpty);
    });

    test('configuração das escalas valida tipos e não altera o histórico', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Quarta — 20h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-10'});
      for (final valor in [[], {'8@20:00': {'louvor': false}}, {'3@20:00': {'louvor': 'não'}}, {'3@20:00': {'outro': false}}]) {
        expect((await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'cultosEscalas': valor})).$1, 400);
      }
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {
        'cultosEscalas': {'3@20:00': {'pastoral': false, 'louvor': false, 'infantil': false, 'recepcao': false}},
      });
      final out = await mes('2026-10');
      expect((out['cultos'] as List).length, 3); // 7, 14 e 21; hoje (28) já segue a regra.
      expect(culto(out, '2026-10-21')['funcoes']['louvor'], isNotEmpty);
    });

    test('gera os cultos, escala, avisa conflitos e monta o texto do WhatsApp', () async {
      final (semHorario, erro) = await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      expect(semHorario, 400);
      expect(erro['erro'], contains('horários dos cultos'));
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h\nQuarta — 20h — Culto de oração'});

      final (st, g) = await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      expect(st, 200);
      expect(g['criados'], 9);
      // Gerar de novo não duplica.
      expect((await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'})).$2['criados'], 0);

      final pr = await membro('Pr. André Souza', funcao: 'Pastor');
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      await membro('Fulano Sem Ministério');

      var nov = await mes('2026-11');
      expect(nov['titulo'], 'novembro de 2026');
      expect((nov['cultos'] as List).length, 9);
      final dom1 = culto(nov, '2026-11-01');
      expect(dom1['ceia'], isTrue);
      expect(dom1['funcoes']['pastoral'], contains('Santa Ceia'));
      expect(culto(nov, '2026-11-04')['nome'], 'Culto de oração');
      expect(culto(nov, '2026-11-08')['funcoes']['pastoral'], isNot(contains('Santa Ceia')));
      final pessoas = {for (final x in nov['pessoas'] as List) x['nome']: x};
      expect(pessoas['Pr. André Souza']['pastoral'], isTrue);
      expect(pessoas['Bruno Reis']['louvor'], isTrue);
      expect(pessoas['Fulano Sem Ministério']['louvor'], isFalse);

      final id8 = culto(nov, '2026-11-08')['id'];
      await chamar('PUT', '/api/escalas/$id8', token: admin, json: {'tipo': 'pastoral', 'funcao': 'Pregação', 'membros': [bruno]});
      final (stPut, c8) = await chamar('PUT', '/api/escalas/$id8', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]});
      expect(stPut, 200);
      expect(c8['louvor']['Violão'].single, {'id': bruno, 'nome': 'Bruno Reis', 'aviso': 'Também na pregação'});
      expect((await chamar('PUT', '/api/escalas/$id8', token: admin, json: {'tipo': 'louvor', 'funcao': 'Sax', 'membros': [bruno]})).$1, 400);
      expect((await chamar('PUT', '/api/escalas/$id8', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': ['nao-existe']})).$1, 400);
      await chamar('PUT', '/api/escalas/${dom1['id']}', token: admin, json: {'tipo': 'pastoral', 'funcao': 'Pregação', 'membros': [pr]});
      final abertura = await musica('Abertura', tom: 'G');
      await chamar('PUT', '/api/escalas/${dom1['id']}', token: admin,
          json: {'musicas': [{'repertorioId': abertura, 'tom': 'G'}], 'tema': 'Graça'});

      nov = await mes('2026-11');
      final avisosLouvor = nov['avisos']['louvor'] as List;
      expect(avisosLouvor.first['titulo'], 'Bruno Reis em duas funções no dia 08/11');
      expect(avisosLouvor.last['tipo'], 'vazias');
      expect(nov['whatsapp']['pastoral'], contains('📅 *Dom 01/11 · 19h* — Santa Ceia\n> *Pregação:* Pr. André\n> Tema: Graça'));
      expect(nov['whatsapp']['louvor'], contains('🎵 _Repertório_\n1. Abertura — `G`'));

      // Primeira nota: cadastrada no Tom Diakonia (G) e transposta para o tom do culto.
      expect((await chamar('PUT', '/api/repertorio/$abertura', token: admin, json: {'primeiraNota': 'H'})).$1, 400);
      expect((await chamar('PUT', '/api/repertorio/$abertura', token: admin, json: {'primeiraNota': 'D'})).$1, 200);
      expect(culto(await mes('2026-11'), '2026-11-01')['musicas'].single['primeiraNota'], 'D');
      await chamar('PUT', '/api/escalas/${dom1['id']}', token: admin, json: {'musicas': [{'repertorioId': abertura, 'tom': 'A'}]});
      nov = await mes('2026-11');
      expect(culto(nov, '2026-11-01')['musicas'].single, {'repertorioId': abertura, 'titulo': 'Abertura', 'tom': 'A', 'primeiraNota': 'E'});
      // No texto do mês vai só o tom; a 1ª nota fica no aviso de um culto.
      expect(nov['whatsapp']['louvor'], contains('1. Abertura — `A`'));
      expect(nov['whatsapp']['louvor'], isNot(contains('1ª nota')));

      // Uso no seletor: só conta culto que já aconteceu.
      expect((await chamar('GET', '/api/repertorio/uso', token: admin)).$2, isEmpty);
      agora = DateTime(2026, 11, 5, 10);
      expect((await chamar('GET', '/api/repertorio/uso', token: admin)).$2, {abertura: {'ultima': '2026-11-01', 'vezes': 1}});
      agora = DateTime(2026, 10, 28, 10);
      await chamar('PUT', '/api/escalas/${dom1['id']}', token: admin, json: {'musicas': [{'repertorioId': abertura, 'tom': 'G'}]});

      // Indisponibilidade aparece como aviso na pessoa.
      final (stInd, ind) = await chamar('POST', '/api/escalas/indisponibilidades', token: admin,
          json: {'membroId': bruno, 'de': '2026-11-07', 'ate': '2026-11-09', 'motivo': 'viagem'});
      expect(stInd, 201);
      expect(culto(await mes('2026-11'), '2026-11-08')['louvor']['Violão'].single['aviso'], 'Indisponível');
      expect((await mes('2026-11'))['indisponibilidades'].single['nome'], 'Bruno Reis');
      await chamar('DELETE', '/api/escalas/indisponibilidades/${ind['id']}', token: admin);
      expect((await mes('2026-11'))['indisponibilidades'], isEmpty);

      // Culto extra; mesmo dia e hora não duplica; excluir.
      final (stExtra, extra) = await chamar('POST', '/api/escalas', token: admin,
          json: {'data': '2026-11-20', 'hora': '19h30', 'nome': 'Vigília'});
      expect(stExtra, 201);
      expect(extra['horaTexto'], '19h30');
      expect((await chamar('POST', '/api/escalas', token: admin, json: {'data': '2026-11-20', 'hora': '19:30'})).$1, 409);
      expect((await chamar('DELETE', '/api/escalas/${extra['id']}', token: admin)).$1, 200);
    });

    test('Infantil e Recepção: cada ministério vê e monta só a própria escala, sem vazar nomes', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final tia = await membro('Tia Carla Infantil', ministerios: ['Infantil']);
      final porteiro = await membro('Jonas Porteiro', ministerios: ['Recepção']);
      final cantor = await membro('Bruno Cantor', ministerios: ['Louvor']);
      final id = culto(await mes('2026-11'), '2026-11-01')['id'];
      final infantil = await criarUsuario('lider.infantil', Perfil.comissaoInfantil);
      final recepcao = await criarUsuario('lider.recepcao', Perfil.comissaoRecepcao);
      final midia = await criarUsuario('midia.escalas', Perfil.midia);

      // Cada comissão escala na própria escala; na dos outros, recusa.
      expect((await chamar('PUT', '/api/escalas/$id', token: infantil,
          json: {'tipo': 'infantil', 'funcao': 'Professor(a)', 'membros': [tia]})).$1, 200);
      expect((await chamar('PUT', '/api/escalas/$id', token: recepcao,
          json: {'tipo': 'recepcao', 'funcao': 'Porta', 'membros': [porteiro]})).$1, 200);
      expect((await chamar('PUT', '/api/escalas/$id', token: recepcao,
          json: {'tipo': 'recepcao', 'funcao': 'Café', 'membros': [porteiro]})).$1, 200);
      expect((await chamar('PUT', '/api/escalas/$id', token: infantil,
          json: {'tipo': 'recepcao', 'funcao': 'Porta', 'membros': [tia]})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$id', token: recepcao,
          json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [porteiro]})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$id', token: infantil, json: {'musicas': []})).$1, 403);
      // A tia também canta: o aviso de conflito do louvor não pode contar que ela está no infantil.
      await chamar('PUT', '/api/escalas/$id', token: admin, json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [tia, cantor]});

      final visto = await mes('2026-11', token: infantil);
      expect([for (final e in visto['escalas']) e['id']], ['infantil']);
      expect(visto['pode'], {'pastoral': false, 'louvor': false, 'infantil': true, 'recepcao': false, 'cultos': false});
      final c = culto(visto, '2026-11-01');
      expect(c.keys, isNot(contains('louvor')));
      expect(c.keys, isNot(contains('recepcao')));
      expect(c.keys, isNot(contains('pastoral')));
      expect((c['funcoes'] as Map).keys, ['infantil']);
      expect(c['infantil']['Professor(a)'].single['nome'], 'Tia Carla Infantil');
      expect(c['infantil']['Professor(a)'].single.containsKey('aviso'), isFalse, reason: 'conflito com o louvor não aparece');
      expect(c['musicas'], isEmpty);
      expect((visto['whatsapp'] as Map).keys, ['infantil']);
      expect((visto['avisos'] as Map).keys, ['infantil']);
      final semCadastro = {...visto}..remove('pessoas'); // cadastro de membros ativos, para "Mostrar todos"
      expect(jsonEncode(semCadastro), isNot(contains('Jonas Porteiro')));
      expect(jsonEncode(semCadastro), isNot(contains('Bruno Cantor')));
      // Lista de quem escalar: só a marcação do infantil, e a tia está nela.
      final pessoas = visto['pessoas'] as List;
      expect(pessoas.firstWhere((p) => p['id'] == tia)['infantil'], isTrue);
      expect(pessoas.firstWhere((p) => p['id'] == porteiro)['infantil'], isFalse);
      expect(pessoas.first.keys.toSet(), {'id', 'nome', 'infantil'});

      // PDF e tablet seguem a mesma regra.
      expect((await chamar('GET', '/api/escalas/pdf?mes=2026-11&tipo=louvor&formato=paisagem', token: infantil)).$1, 403);
      final pdfInfantil = await handler(Request('GET', Uri.parse('http://x/api/escalas/pdf?mes=2026-11&tipo=infantil&formato=paisagem'),
          headers: {'authorization': 'Bearer $infantil'}));
      expect(pdfInfantil.statusCode, 200);
      expect(pdfInfantil.headers['content-type'], 'application/pdf');
      final hojeInfantil = (await chamar('GET', '/api/escalas/hoje?todos=1', token: infantil)).$2;
      expect(jsonEncode(hojeInfantil), isNot(contains('Jonas Porteiro')));

      // Mídia (vê pastoral e louvor) não vê infantil nem recepção, e o aviso da tia não revela o infantil.
      final daMidia = await mes('2026-11', token: midia);
      expect([for (final e in daMidia['escalas']) e['id']], ['pastoral', 'louvor']);
      expect(jsonEncode(daMidia), isNot(contains('Jonas Porteiro')));
      final vocal = culto(daMidia, '2026-11-01')['louvor']['Vocal'] as List;
      expect(vocal.firstWhere((p) => p['nome'] == 'Tia Carla Infantil').containsKey('aviso'), isFalse);
      expect((await chamar('GET', '/api/escalas/pdf?mes=2026-11&tipo=recepcao&formato=paisagem', token: midia)).$1, 403);

      // A administração vê as quatro, com o conflito da tia entre louvor e infantil.
      final tudo = await mes('2026-11');
      expect([for (final e in tudo['escalas']) e['id']], ['pastoral', 'louvor', 'infantil', 'recepcao']);
      expect(culto(tudo, '2026-11-01')['recepcao']['Porta'].single['nome'], 'Jonas Porteiro');
      final daRecepcao = culto(tudo, '2026-11-01')['recepcao'];
      expect(daRecepcao['Café'].single['nome'], 'Jonas Porteiro');
      expect(daRecepcao['Porta'].single['aviso'], 'Também no café');
      expect(tudo['whatsapp']['recepcao'], contains('> *Porta:* Jonas'));
      expect(tudo['whatsapp']['recepcao'], contains('> Café: Jonas'));
      expect(culto(tudo, '2026-11-01')['funcoes']['recepcao'], ['Porta', 'Boas-vindas', 'Estacionamento', 'Café']);
      expect((culto(tudo, '2026-11-01')['louvor']['Vocal'] as List).first['aviso'], 'Também como professor(a)');
      expect(tudo['whatsapp']['recepcao'], startsWith('*Recepção · novembro*'));
    });

    test('repetir o mês anterior preenche só as funções vazias, pelo mesmo culto da semana', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h\nQuarta — 20h'});
      final ana = await membro('Ana Lima', ministerios: ['Louvor']);
      final rui = await membro('Rui Melo', ministerios: ['Louvor']);
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-10'});
      final out = await mes('2026-10');
      // 1º domingo de outubro (04) e 2ª quarta (14).
      await chamar('PUT', '/api/escalas/${culto(out, '2026-10-04')['id']}', token: admin, json: {'tipo': 'louvor', 'funcao': 'Teclado', 'membros': [ana]});
      await chamar('PUT', '/api/escalas/${culto(out, '2026-10-14')['id']}', token: admin, json: {'tipo': 'louvor', 'funcao': 'Bateria', 'membros': [rui]});

      expect((await chamar('POST', '/api/escalas/repetir', token: admin, json: {'mes': '2026-11', 'tipo': 'louvor'})).$1, 400);
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      // O 1º domingo de novembro já tem tecladista: não é trocado.
      final nov = await mes('2026-11');
      await chamar('PUT', '/api/escalas/${culto(nov, '2026-11-01')['id']}', token: admin, json: {'tipo': 'louvor', 'funcao': 'Teclado', 'membros': [rui]});

      final (st, r) = await chamar('POST', '/api/escalas/repetir', token: admin, json: {'mes': '2026-11', 'tipo': 'louvor'});
      expect(st, 200);
      expect(r['preenchidas'], 1);
      final depois = await mes('2026-11');
      expect(culto(depois, '2026-11-01')['louvor']['Teclado'].single['nome'], 'Rui Melo');
      expect(culto(depois, '2026-11-11')['louvor']['Bateria'].single['nome'], 'Rui Melo'); // 2ª quarta
      expect(culto(depois, '2026-11-04')['louvor']['Bateria'], isEmpty);
    });

    test('Comissão do Louvor monta só o louvor; Mídia só vê; tablet vê o próximo culto', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final lider = await criarUsuario('lider.louvor', Perfil.comissaoLouvor);
      final secretaria = await criarUsuario('secretaria.escala', Perfil.secretaria);
      final midia = await criarUsuario('midia', Perfil.midia);
      final id = culto(await mes('2026-11'), '2026-11-01')['id'];

      expect((await chamar('PUT', '/api/escalas/$id', token: lider, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]})).$1, 200);
      final abertura = await musica('Abertura');
      expect((await chamar('PUT', '/api/escalas/$id', token: secretaria,
          json: {'musicas': [{'repertorioId': abertura}]})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$id', token: secretaria,
          json: {'tipo': 'louvor', 'funcao': 'Ministro', 'membros': [bruno]})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$id', token: secretaria,
          json: {'tipo': 'pastoral', 'funcao': 'Pregação', 'membros': [bruno]})).$1, 403);
      expect((await chamar('POST', '/api/repertorio', token: secretaria,
          json: {'titulo': 'Bloqueada'})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$id', token: lider, json: {'musicas': [{'repertorioId': abertura}]})).$1, 200);
      expect((await chamar('PUT', '/api/escalas/$id', token: lider, json: {'tipo': 'pastoral', 'funcao': 'Pregação', 'membros': [bruno]})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$id', token: lider, json: {'ceia': false})).$1, 403);
      expect((await chamar('POST', '/api/escalas', token: lider, json: {'data': '2026-11-20', 'hora': '19h'})).$1, 403);
      expect((await chamar('POST', '/api/escalas/gerar', token: lider, json: {'mes': '2026-12'})).$1, 403);
      expect((await mes('2026-12'))['cultos'], isEmpty);
      expect((await chamar('DELETE', '/api/escalas/$id', token: lider)).$1, 403);
      expect((await chamar('GET', '/api/membros', token: lider)).$1, 403);
      expect((await mes('2026-11', token: lider))['pode'], {'pastoral': false, 'louvor': true, 'infantil': false, 'recepcao': false, 'cultos': false});

      // "Cultos" é permissão própria: dada à Comissão, ela gera o mês, cria culto extra e edita os
      // dados do culto sem montar a escala pastoral; excluir continua com a pastoral.
      final (stPerfil, _) = await chamar('PUT', '/api/admin/perfis/comissao-louvor', token: admin,
          json: {'permissoes': [...Perfil.comissaoLouvor.permissoes.map((p) => p.name), 'cultos']});
      expect(stPerfil, 200);
      expect((await mes('2026-11', token: lider))['pode'], {'pastoral': false, 'louvor': true, 'infantil': false, 'recepcao': false, 'cultos': true});
      expect((await chamar('POST', '/api/escalas/gerar', token: lider, json: {'mes': '2026-12'})).$1, 200);
      expect((await mes('2026-12'))['cultos'], isNotEmpty);
      final (stExtra, extra) = await chamar('POST', '/api/escalas', token: lider, json: {'data': '2026-11-20', 'hora': '19h'});
      expect(stExtra, 201);
      expect((await chamar('PUT', '/api/escalas/${extra['id']}', token: lider,
          json: {'nome': 'Vigília', 'tema': 'Fé', 'ceia': true, 'hora': '20h'})).$1, 200);
      expect((await chamar('PUT', '/api/escalas/${extra['id']}', token: lider,
          json: {'tipo': 'pastoral', 'funcao': 'Pregação', 'membros': [bruno]})).$1, 403);
      expect((await chamar('DELETE', '/api/escalas/${extra['id']}', token: lider)).$1, 403);
      expect((await chamar('DELETE', '/api/escalas/${extra['id']}', token: admin)).$1, 200);
      await chamar('POST', '/api/admin/perfis/comissao-louvor/restaurar', token: admin);

      final visto = await mes('2026-11', token: midia);
      expect(visto['pessoas'], isEmpty); // nomes do cadastro só para quem monta escala
      expect(culto(visto, '2026-11-01')['louvor']['Violão'].single['nome'], 'Bruno Reis');
      expect((await chamar('PUT', '/api/escalas/$id', token: midia, json: {'musicas': []})).$1, 403);
      expect((await chamar('POST', '/api/escalas/gerar', token: midia, json: {'mes': '2026-12'})).$1, 403);

      // Quarta 28/10 sem culto: o tablet recebe o próximo (domingo 01/11).
      final (_, hoje) = await chamar('GET', '/api/escalas/hoje', token: midia);
      expect(hoje['hoje'], isFalse);
      expect(hoje['cultos'].single['rotulo'], 'Dom 01/11');
      expect(hoje['cultos'].single['musicas'].single['titulo'], 'Abertura');

      // Consulta por data: o dia pedido (mesmo sem ser hoje), vazio quando não há culto, 400 se inválida.
      final (_, dom) = await chamar('GET', '/api/escalas/hoje?data=2026-11-01', token: midia);
      expect(dom['hoje'], isFalse);
      expect(dom['cultos'].single['rotulo'], 'Dom 01/11');
      final (_, seg) = await chamar('GET', '/api/escalas/hoje?data=2026-11-02', token: midia);
      expect(seg['cultos'], isEmpty);
      expect((await chamar('GET', '/api/escalas/hoje?data=31-12-2026', token: midia)).$1, 400);
    });

    test('consulta todos os avisos ativos com autor e envio; cancelar remove da lista', () async {
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final pastor = await criarUsuario('pastor.aviso', Perfil.pastor);
      final secretaria = await criarUsuario('secretaria.aviso', Perfil.secretaria);
      final midia = await criarUsuario('midia.aviso', Perfil.midia);
      expect((await chamar('POST', '/api/escalas/indisponibilidades', token: secretaria,
          json: {'membroId': bruno, 'de': '2027-01-05'})).$1, 403);
      final (st, criado) = await chamar('POST', '/api/escalas/indisponibilidades', token: pastor,
          json: {'membroId': bruno, 'de': '2027-01-05', 'ate': '2027-01-07', 'motivo': 'viagem',
            'enviadoPor': 'nome-falso', 'enviadoEm': '1999-01-01'});
      expect(st, 201);
      expect(criado['enviadoPor'], 'Usuário pastor.aviso');
      expect(criado['enviadoEm'], startsWith('2026-10-28T'));
      await store.salvar('indisponibilidades', {'id': 'legado', 'membroId': bruno,
        'de': '2025-01-01', 'ate': '2025-01-02'});
      expect((await chamar('GET', '/api/escalas/indisponibilidades')).$1, 401);
      expect((await chamar('GET', '/api/escalas/indisponibilidades', token: midia)).$1, 200);
      final (stLista, lista) = await chamar('GET', '/api/escalas/indisponibilidades', token: secretaria);
      expect(stLista, 200);
      expect(lista, hasLength(2));
      expect(lista.first, containsPair('nome', 'Bruno Reis'));
      expect(lista.first, containsPair('enviadoPor', 'Usuário pastor.aviso'));
      expect(lista.last['enviadoEm'], isNull);
      expect(lista.last['enviadoPor'], isNull);
      expect((await chamar('DELETE', '/api/escalas/indisponibilidades/${criado['id']}', token: midia)).$1, 403);
      expect((await chamar('DELETE', '/api/escalas/indisponibilidades/${criado['id']}', token: secretaria)).$1, 403);
      expect((await chamar('DELETE', '/api/escalas/indisponibilidades/${criado['id']}', token: pastor)).$1, 200);
      expect((await chamar('GET', '/api/escalas/indisponibilidades', token: secretaria)).$2, hasLength(1));
    });

    test('baixa PDF autenticado dos dois formatos sem cultos vazios', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final cultoId = culto(await mes('2026-11'), '2026-11-01')['id'];
      final abertura = await musica('Abertura', tom: 'G');
      await chamar('PUT', '/api/escalas/$cultoId', token: admin,
          json: {'musicas': [{'repertorioId': abertura}]});
      const basePdf = '/api/escalas/pdf?mes=2026-11&tipo=louvor&formato=';
      expect((await chamar('GET', '${basePdf}paisagem')).$1, 401);
      expect((await chamar('GET', '${basePdf}paisagem', token: admin)).$1, 400);
      expect((await chamar('GET', '${basePdf}outro', token: admin)).$1, 400);
      expect((await chamar('GET', '/api/escalas/pdf?mes=invalido&tipo=louvor&formato=retrato', token: admin)).$1, 400);
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      await chamar('PUT', '/api/escalas/$cultoId', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [bruno]});
      for (final formato in ['paisagem', 'retrato']) {
        final r = await handler(Request('GET', Uri.parse('http://x$basePdf$formato'),
            headers: {'authorization': 'Bearer $admin'}));
        expect(r.statusCode, 200);
        expect(r.headers['content-type'], 'application/pdf');
        expect(r.headers['content-disposition'], contains('attachment; filename="escala-louvor-2026-11-$formato.pdf"'));
        final bytes = await r.read().expand((chunk) => chunk).toList();
        expect(bytes.length, greaterThan(1000));
        expect(latin1.decode(bytes.take(5).toList()), '%PDF-');
      }
      expect((await chamar('GET', '/api/escalas/pdf?mes=2026-11&tipo=pastoral&formato=retrato', token: admin)).$1, 400);
    });

    test('painel de acessos: quem serve em cada escala, situação do acesso e login sugerido', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      await liberarMes('2026-11');
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final elisa = await membro('Elisa Prado', ministerios: ['Infantil', 'Recepção']);
      final semMinisterio = await membro('Paulo Sem Escala');
      final avulso = await membro('Heitor Alves');
      final nov = await mes('2026-11');
      await chamar('PUT', '/api/escalas/${culto(nov, '2026-11-01')['id']}', token: admin, json: {'tipo': 'recepcao', 'funcao': 'Porta', 'membros': [avulso]});

      final secretaria = await criarUsuario('secretaria2', Perfil.secretaria);
      final (st, painel) = await chamar('GET', '/api/acessos-escala/painel', token: secretaria);
      expect(st, 200);
      expect((painel['escalas'] as List).map((e) => e['id']), ['pastoral', 'louvor', 'infantil', 'recepcao']);
      final pessoas = {for (final p in painel['pessoas'] as List) p['id'] as String: p as Map};
      expect(pessoas.containsKey(semMinisterio), isFalse);
      expect(pessoas[bruno]!['escalas'].keys, ['louvor']);
      expect(pessoas[elisa]!['escalas'].keys, ['infantil', 'recepcao']);
      expect(pessoas[avulso]!['escalas']['recepcao'], ['Porta']);
      expect(pessoas[bruno]!['acesso'], 'nenhum');
      expect(pessoas[bruno]!['loginSugerido'], 'bruno.reis');
      expect(pessoas[elisa]!['loginSugerido'], 'elisa.prado');

      await chamar('POST', '/api/acessos-escala', token: secretaria, json: {'membroId': bruno, 'nome': 'Bruno Reis', 'login': 'bruno.reis'});
      final depois = {
        for (final p in ((await chamar('GET', '/api/acessos-escala/painel', token: secretaria)).$2['pessoas'] as List)) p['id'] as String: p as Map
      };
      expect(depois[bruno]!['acesso'], 'aguardando');
      expect(depois[bruno]!['login'], 'bruno.reis');
      expect(depois[bruno]!['soIntegrante'], isTrue);
      expect(depois[bruno]!.containsKey('loginSugerido'), isFalse);
      expect(depois[elisa]!['acesso'], 'nenhum');

      // Login já usado: a sugestão ganha número.
      final outroBruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final terceiro = {
        for (final p in ((await chamar('GET', '/api/acessos-escala/painel', token: secretaria)).$2['pessoas'] as List)) p['id'] as String: p as Map
      };
      expect(terceiro[outroBruno]!['loginSugerido'], 'bruno.reis2');

      // Quem não administra acessos não vê o painel.
      final louvor = await criarUsuario('louvor3', Perfil.comissaoLouvor);
      expect((await chamar('GET', '/api/acessos-escala/painel', token: louvor)).$1, 403);
    });

    test('Minha escala: login vinculado, isolamento, secretaria e QR comum', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h\nQuarta — 20h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      await liberarMes('2026-11');
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final ana = await membro('Ana Lima', ministerios: ['Louvor']);
      final nov = await mes('2026-11');
      await chamar('PUT', '/api/escalas/${culto(nov, '2026-11-01')['id']}', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]});
      final abertura = await musica('Abertura', tom: 'G');
      await chamar('PUT', '/api/repertorio/$abertura', token: admin,
          json: {'referencia': 'https://youtu.be/dQw4w9WgXcQ?t=10'});
      await chamar('PUT', '/api/escalas/${culto(nov, '2026-11-01')['id']}', token: admin, json: {'musicas': [{'repertorioId': abertura, 'tom': 'G'}]});
      await chamar('PUT', '/api/escalas/${culto(nov, '2026-11-04')['id']}', token: admin, json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [ana]});

      expect((await chamar('POST', '/api/escalas/link/$bruno', token: admin)).$1, 404);
      expect((await chamar('POST', '/api/public/minha-escala', json: {'token': 'x' * 30})).$1, 404);
      expect((await chamar('GET', '/api/minha-escala')).$1, 401);
      final secretaria = await criarUsuario('secretaria1', Perfil.secretaria);
      expect((await chamar('GET', '/api/admin/usuarios', token: secretaria)).$1, 403);
      final (st, criado) = await chamar('POST', '/api/acessos-escala', token: secretaria,
          json: {'membroId': bruno, 'nome': 'Bruno Reis', 'login': 'bruno.reis'});
      expect(st, 201);
      final (_, login) = await chamar('POST', '/api/login', json: {'usuario': 'bruno.reis', 'senha': criado['senhaTemporaria']});
      final acesso = login['token'] as String;
      await chamar('POST', '/api/eu/senha', token: acesso, json: {'atual': criado['senhaTemporaria'], 'nova': 'senha-propria-1'});
      expect((await chamar('GET', '/api/escalas', token: acesso)).$1, 403);
      expect((await chamar('GET', '/api/minha-escala', token: secretaria)).$1, 403);
      expect((await chamar('POST', '/api/acessos-escala', token: secretaria,
          json: {'membroId': bruno, 'nome': 'Outro', 'login': 'outro1'})).$1, 400);
      final (stMinha, minha) = await chamar('GET', '/api/minha-escala', token: acesso);
      expect(stMinha, 200);
      expect(minha['nome'], 'Bruno');
      expect((minha['cultos'] as List).map((c) => c['data']), ['2026-11-01']);
      expect(minha['cultos'].single['funcoes'], [{'tipo': 'louvor', 'funcao': 'Violão'}]);
      expect(minha['cultos'].single['musicas'].single, {
        'repertorioId': abertura, 'titulo': 'Abertura', 'tom': 'G',
        'youtube': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      });

      expect((await chamar('POST', '/api/minha-escala/indisponivel', token: acesso, json: {'de': '2026-10-01'})).$1, 400);
      final (stInd, ind) = await chamar('POST', '/api/minha-escala/indisponivel', token: acesso,
          json: {'membroId': ana, 'de': '2026-11-15', 'ate': '2026-11-16', 'motivo': 'viagem'});
      expect(stInd, 201);
      expect(ind['membroId'], bruno);
      expect(ind['enviadoPor'], 'Bruno Reis');
      expect(ind['enviadoEm'], startsWith('2026-10-28T'));
      expect((await chamar('GET', '/api/escalas/indisponibilidades', token: acesso)).$1, 403);
      expect((await chamar('GET', '/api/minha-escala', token: acesso)).$2['indisponibilidades'].single['motivo'], 'viagem');
      // A indisponibilidade de outra pessoa não pode ser removida por esta conta.
      final (_, daAna) = await chamar('POST', '/api/escalas/indisponibilidades', token: admin, json: {'membroId': ana, 'de': '2026-11-20'});
      expect((await chamar('POST', '/api/minha-escala/indisponivel/remover', token: acesso, json: {'id': daAna['id']})).$1, 404);
      expect((await chamar('POST', '/api/minha-escala/indisponivel/remover', token: acesso, json: {'id': ind['id']})).$1, 200);
      final qr = await handler(Request('GET', Uri.parse('http://x/qr-minha-escala.png')));
      expect(qr.statusCode, 200);
      expect(qr.headers['content-type'], 'image/png');
      expect((await chamar('POST', '/api/acessos-escala/vincular', token: acesso,
          json: {'usuarioId': criado['usuario']['id'], 'membroId': ana})).$1, 403);
      expect((await chamar('POST', '/api/acessos-escala/${criado['usuario']['id']}/senha', token: secretaria)).$1, 200);
      expect((await chamar('GET', '/api/minha-escala', token: acesso)).$1, 401);
      // Pastor existente pode ser vinculado sem criar segunda conta.
      final pastor = await criarUsuario('pastor1', Perfil.pastor);
      final pr = await membro('Pr. João', funcao: 'Pastor');
      await chamar('PUT', '/api/escalas/${culto(nov, '2026-11-01')['id']}', token: admin,
          json: {'tipo': 'pastoral', 'funcao': 'Pregação', 'membros': [pr]});
      final usuarios = (await chamar('GET', '/api/acessos-escala', token: secretaria)).$2['usuarios'] as List;
      final pastorId = usuarios.firstWhere((u) => u['login'] == 'pastor1')['id'];
      expect((await chamar('POST', '/api/acessos-escala/vincular', token: secretaria,
          json: {'usuarioId': pastorId, 'membroId': pr})).$1, 200);
      final (stPastor, minhaPastoral) = await chamar('GET', '/api/minha-escala', token: pastor);
      expect(stPastor, 200);
      expect(minhaPastoral['cultos'].single['musicas'].single['youtube'], 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      await chamar('PUT', '/api/repertorio/$abertura', token: admin,
          json: {'referencia': 'https://youtube.com.evil.test/watch?v=dQw4w9WgXcQ'});
      expect((await chamar('GET', '/api/minha-escala', token: pastor)).$2['cultos'].single['musicas'].single.containsKey('youtube'), false);
      expect((await chamar('POST', '/api/acessos-escala/$pastorId/senha', token: secretaria)).$1, 404);
    });

    test('ministro escolhe músicas apenas no próprio culto, sem editar pessoas ou repertório', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final cultos = await mes('2026-11');
      final primeiro = culto(cultos, '2026-11-01')['id'] as String;
      final segundo = culto(cultos, '2026-11-08')['id'] as String;
      final pessoa = await membro('Ana Ministra', ministerios: ['Louvor']);
      final outra = await membro('Outra Ministra', ministerios: ['Louvor']);
      await chamar('PUT', '/api/escalas/$primeiro', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Ministro', 'membros': [pessoa]});
      await chamar('PUT', '/api/escalas/$segundo', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Ministro', 'membros': [outra]});
      final cancion = await musica('Canção', tom: 'G');
      final ministro = await criarUsuario('ana.ministra', Perfil.ministro);
      final integrante = await criarUsuario('outro.integrante', Perfil.integrante);
      final usuarios = (await chamar('GET', '/api/acessos-escala', token: admin)).$2['usuarios'] as List;
      final usuarioId = usuarios.firstWhere((u) => u['login'] == 'ana.ministra')['id'];
      expect((await chamar('POST', '/api/acessos-escala/vincular', token: admin,
          json: {'usuarioId': usuarioId, 'membroId': pessoa})).$1, 200);
      final minha = (await chamar('GET', '/api/minha-escala', token: ministro)).$2 as Map;
      expect(minha['cultos'].single['podeEscolherMusicas'], true);
      expect(minha['repertorio'], isNotEmpty);
      expect((await chamar('PUT', '/api/minha-escala/cultos/$primeiro/musicas', token: ministro,
          json: {'musicas': [{'repertorioId': cancion, 'tom': 'D'}]})).$1, 200);
      expect((await chamar('GET', '/api/minha-escala', token: ministro)).$2['cultos'].single['musicas'].single['tom'], 'D');
      expect((await chamar('PUT', '/api/minha-escala/cultos/$segundo/musicas', token: ministro,
          json: {'musicas': []})).$1, 403);
      expect((await chamar('PUT', '/api/minha-escala/cultos/$primeiro/musicas', token: ministro,
          json: {'musicas': [{'repertorioId': 'inexistente'}]})).$1, 400);
      expect((await chamar('PUT', '/api/minha-escala/cultos/$primeiro/musicas', token: ministro,
          json: {'musicas': [], 'louvor': {}})).$1, 400);
      expect((await chamar('PUT', '/api/minha-escala/cultos/$primeiro/musicas', token: integrante,
          json: {'musicas': []})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$primeiro', token: ministro,
          json: {'musicas': []})).$1, 403);
      expect((await chamar('POST', '/api/repertorio', token: ministro,
          json: {'titulo': 'Nova'})).$1, 403);
      await chamar('PUT', '/api/escalas/$primeiro', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Ministro', 'membros': [outra]});
      expect((await chamar('PUT', '/api/minha-escala/cultos/$primeiro/musicas', token: ministro,
          json: {'musicas': []})).$1, 403);
      expect(culto(await mes('2026-11'), '2026-11-01')['musicas'].single['tom'], 'D');
    });

    test('Louvor vê somente a própria escala e músicas, sem poder alterar dados', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      await liberarMes('2026-11');
      final idCulto = culto(await mes('2026-11'), '2026-11-01')['id'] as String;
      final bruno = await membro('Bruno', ministerios: ['Louvor']);
      final ana = await membro('Ana', ministerios: ['Louvor']);
      final abertura = await musica('Abertura');
      await chamar('PUT', '/api/escalas/$idCulto', token: admin,
          json: {'tipo': 'louvor', 'funcao': 'Vocal', 'membros': [bruno]});
      await chamar('PUT', '/api/escalas/$idCulto', token: admin,
          json: {'musicas': [{'repertorioId': abertura}]});
      final (stCriacao, criado) = await chamar('POST', '/api/admin/usuarios', token: admin,
          json: {'nome': 'Bruno', 'login': 'bruno.louvor', 'perfil': 'louvor'});
      expect(stCriacao, 201);
      final (_, login) = await chamar('POST', '/api/login',
          json: {'usuario': 'bruno.louvor', 'senha': criado['senhaTemporaria']});
      final acesso = login['token'] as String;
      await chamar('POST', '/api/eu/senha', token: acesso, json: {'atual': criado['senhaTemporaria'], 'nova': 'senha-propria-1'});
      expect((await chamar('GET', '/api/minha-escala', token: acesso)).$1, 403); // falta vínculo
      expect((await chamar('POST', '/api/acessos-escala/vincular', token: admin,
          json: {'usuarioId': criado['usuario']['id'], 'membroId': bruno})).$1, 200);
      final (stMinha, minha) = await chamar('GET', '/api/minha-escala', token: acesso);
      expect(stMinha, 200);
      expect(minha['cultos'].single['musicas'].single['titulo'], 'Abertura');
      expect(minha['cultos'].single['podeEscolherMusicas'], false);
      expect(minha['indisponibilidades'], isEmpty);
      expect(minha['podeAvisarIndisponibilidade'], false);
      expect(minha.containsKey('repertorio'), false);
      expect((await chamar('GET', '/api/escalas', token: acesso)).$1, 403);
      expect((await chamar('GET', '/api/repertorio', token: acesso)).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$idCulto', token: acesso,
          json: {'musicas': []})).$1, 403);
      expect((await chamar('PUT', '/api/minha-escala/cultos/$idCulto/musicas', token: acesso,
          json: {'musicas': []})).$1, 403);
      expect((await chamar('POST', '/api/minha-escala/indisponivel', token: acesso,
          json: {'de': '2026-11-05', 'membroId': ana})).$1, 403);
      expect((await chamar('POST', '/api/minha-escala/indisponivel/remover', token: acesso,
          json: {'id': 'qualquer'})).$1, 403);
    });

    test('repertório: prévia, importação sem sobrescrever, edição e músicas vinculadas na escala', () async {
      const csv = 'Louvor,Cantor,Status,Tom Diakonia,Observações,Link Versão\n'
          'Santo pra sempre,Marine Friesen,Ok,"F\nComeça com Bb",Teste,Marine Friesen - Santo pra Sempre (Ao Vivo)\n'
          'Em análise,Outro cantor,Pendente,D,Nota';
      final (stPreview, previa) = await chamar('POST', '/api/repertorio/importar/previa', token: admin, json: {'csv': csv});
      expect(stPreview, 200);
      expect(previa['novas'], 2);
      expect(previa['musicas'][0]['tomDiakonia'], 'F\nComeça com Bb');

      final (stImport, importado) = await chamar('POST', '/api/repertorio/importar', token: admin, json: {'csv': csv});
      expect(stImport, 200);
      expect(importado['importadas'], 2);
      final lista = (await chamar('GET', '/api/repertorio', token: admin)).$2 as List;
      final ativo = lista.firstWhere((m) => m['titulo'] == 'Santo pra sempre') as Map;
      final inativo = lista.firstWhere((m) => m['titulo'] == 'Em análise') as Map;
      expect(ativo['ativo'], true);
      expect(inativo['ativo'], false);
      expect(ativo['tomDiakonia'], 'F\nComeça com Bb');

      expect((await chamar('PUT', '/api/repertorio/${ativo['id']}', token: admin,
          json: {...ativo, 'tomDiakonia': 'G'})).$1, 200);
      expect((await chamar('POST', '/api/repertorio/importar', token: admin, json: {'csv': csv})).$2['importadas'], 0);
      expect(((await chamar('GET', '/api/repertorio', token: admin)).$2 as List).first['tomDiakonia'], 'G');

      // Reimportar com links só preenche o link de quem está sem; o resto do cadastro fica como está.
      const comLinks = 'Louvor,Cantor,Link Versão,Tom Diakonia\n'
          'Santo pra sempre,Marine Friesen,https://youtu.be/uzCmyHAv5GE,C\n'
          'Em análise,Outro cantor,,D';
      final (_, previaLinks) = await chamar('POST', '/api/repertorio/importar/previa', token: admin, json: {'csv': comLinks});
      expect((previaLinks['novas'], previaLinks['links'], previaLinks['repetidas']), (0, 1, 1));
      final (_, reimportado) = await chamar('POST', '/api/repertorio/importar', token: admin, json: {'csv': comLinks});
      expect((reimportado['importadas'], reimportado['links']), (0, 1));
      final santo = ((await chamar('GET', '/api/repertorio', token: admin)).$2 as List)
          .firstWhere((m) => m['titulo'] == 'Santo pra sempre') as Map;
      expect((santo['referencia'], santo['tomDiakonia']), ('https://youtu.be/uzCmyHAv5GE', 'G'));
      expect((await chamar('POST', '/api/repertorio/importar', token: admin,
          json: {'csv': comLinks.replaceFirst('uzCmyHAv5GE', 'outroVideo1')})).$2['links'], 0);

      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final id = culto(await mes('2026-11'), '2026-11-01')['id'];
      expect((await chamar('PUT', '/api/escalas/$id', token: admin,
          json: {'musicas': [{'titulo': 'Inventada', 'tom': 'G'}]})).$1, 400);
      expect((await chamar('PUT', '/api/escalas/$id', token: admin,
          json: {'musicas': [{'repertorioId': inativo['id'], 'titulo': 'Em análise', 'tom': 'D'}]})).$1, 400);
      final (_, padrao) = await chamar('PUT', '/api/escalas/$id', token: admin,
          json: {'musicas': [{'repertorioId': ativo['id']}]});
      expect(padrao['musicas'].single['tom'], 'G');
      final (stCulto, editado) = await chamar('PUT', '/api/escalas/$id', token: admin,
          json: {'musicas': [{'repertorioId': ativo['id'], 'titulo': 'Santo pra sempre', 'tom': 'A'}]});
      expect(stCulto, 200);
      expect(editado['musicas'].single['tom'], 'A');
      expect(editado['musicas'].single['repertorioId'], ativo['id']);
      expect((await chamar('PUT', '/api/repertorio/${ativo['id']}', token: admin,
          json: {...ativo, 'ativo': false})).$1, 200);
      expect(culto(await mes('2026-11'), '2026-11-01')['musicas'].single['tom'], 'A');
      expect((await chamar('PUT', '/api/escalas/$id', token: admin,
          json: {'musicas': [{'repertorioId': ativo['id'], 'tom': 'A'}]})).$1, 200);
    });

    test('status editado controla disponibilidade sem alterar registros antigos automaticamente', () async {
      final (st, criada) = await chamar('POST', '/api/repertorio', token: admin,
          json: {'titulo': 'Nova canção', 'cantor': 'Banda', 'status': 'Em análise', 'tomSelecionado': 'A#m', 'ativo': true});
      expect(st, 201);
      expect(criada['ativo'], false);
      expect(criada['tomPadrao'], isNull); // A sugestão é calculada no modelo, não gravada na resposta.
      final id = criada['id'];
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'OK'})).$2['ativo'], true);
      expect((await chamar('PUT', '/api/repertorio/$id', token: admin, json: {'status': 'Outro'})).$1, 400);
      final (_, previa) = await chamar('POST', '/api/repertorio/importar/previa', token: admin,
          json: {'csv': 'Louvor,Cantor,Status\nLegada,Outro,Pendente'});
      expect(previa['musicas'].single['ativo'], false);
      expect(previa['musicas'].single['status'], 'Pendente');
    });

    test('Comissão do Louvor mantém repertório, Mídia só consulta', () async {
      final lider = await criarUsuario('lider.repertorio', Perfil.comissaoLouvor);
      final midia = await criarUsuario('midia.repertorio', Perfil.midia);
      final (st, criada) = await chamar('POST', '/api/repertorio', token: lider,
          json: {'titulo': 'Nova música', 'cantor': 'Cantor', 'tomDiakonia': 'C'});
      expect(st, 201);
      expect((await chamar('GET', '/api/repertorio', token: midia)).$1, 200);
      expect((await chamar('POST', '/api/repertorio', token: midia,
          json: {'titulo': 'Outra', 'cantor': 'Outro'})).$1, 403);
      expect((await chamar('PUT', '/api/repertorio/${criada['id']}', token: midia,
          json: {'titulo': 'Outra', 'cantor': 'Outro'})).$1, 403);
    });

    test('músicas antigas são preservadas e podem ser vinculadas sem alterar o tom', () async {
      await store.salvar('escalas', {
        'id': 'antigo', 'data': '2026-11-01', 'hora': '19:00', 'nome': 'Culto',
        'pastoral': <String, dynamic>{}, 'louvor': <String, dynamic>{},
        'musicas': [{'titulo': 'Canção antiga', 'tom': 'D'}],
      });
      expect(culto(await mes('2026-11'), '2026-11-01')['musicas'].single['titulo'], 'Canção antiga');
      expect((await chamar('PUT', '/api/escalas/antigo', token: admin,
          json: {'musicas': [{'titulo': 'Canção antiga', 'tom': 'D'}]})).$1, 200);
      final id = await musica('Canção antiga', tom: 'G');
      final (st, c) = await chamar('PUT', '/api/escalas/antigo', token: admin,
          json: {'musicas': [{'repertorioId': id, 'tom': 'D'}]});
      expect(st, 200);
      expect(c['musicas'].single, {'titulo': 'Canção antiga', 'tom': 'D', 'repertorioId': id});
    });

    test('backup e restauração preservam o repertório', () async {
      final id = await musica('Bondade de Deus', tom: 'D');
      final (_, artista) = await chamar('POST', '/api/repertorio/artistas', token: admin,
          json: {'nome': 'Artista do backup', 'biografia': 'História preservada'});
      await chamar('PUT', '/api/repertorio/$id', token: admin,
          json: {'cantorIds': [artista['id']], 'compositorIds': [artista['id']]});
      final zip = await backup.gerarZip();
      await store.substituir('repertorio', []);
      await store.substituir('artistasRepertorio', []);
      expect(store.listar('repertorio'), isEmpty);
      final restauracao = Restauracao(store: store, backup: backup,
          pastaDados: store.pasta, pastaCartazes: p.join(tmp.path, 'cartazes'));
      await restauracao.restaurar(zip);
      expect(store.buscar('repertorio', id)?['titulo'], 'Bondade de Deus');
      expect(store.buscar('repertorio', id)?['cantorIds'], [artista['id']]);
      expect(store.buscar('repertorio', id)?['compositorIds'], [artista['id']]);
      expect(store.buscar('artistasRepertorio', artista['id'])?['biografia'], 'História preservada');
    });

    test('semana em elaboração ou firme: a Minha Escala só mostra a firme, menos para o ministro', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      // Culto que já existia na semana de 26/10: essa semana continua firme ao gerar novembro.
      expect((await chamar('POST', '/api/escalas', token: admin, json: {'data': '2026-10-28', 'hora': '20:00', 'nome': 'Culto de oração'})).$1, 201);
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      var nov = await mes('2026-11');
      expect(nov['semanas']['louvor']['2026-10-26'], 'firme');
      expect(nov['semanas']['louvor']['2026-11-02'], 'elaboracao');
      expect(nov['semanas']['pastoral']['2026-11-02'], 'elaboracao');

      final ana = await membro('Ana Ministra', ministerios: ['Louvor']);
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final d01 = culto(nov, '2026-11-01')['id'], d08 = culto(nov, '2026-11-08')['id'];
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]});
      await chamar('PUT', '/api/escalas/$d08', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]});
      await chamar('PUT', '/api/escalas/$d08', token: admin, json: {'tipo': 'louvor', 'funcao': 'Ministro', 'membros': [ana]});
      final tokAna = await criarUsuario('ana.ministra', Perfil.ministro);
      final tokBruno = await criarUsuario('bruno.reis', Perfil.integrante);
      final usuarios = (await chamar('GET', '/api/acessos-escala', token: admin)).$2['usuarios'] as List;
      for (final (login, membroId) in [('ana.ministra', ana), ('bruno.reis', bruno)]) {
        final usuarioId = usuarios.firstWhere((u) => u['login'] == login)['id'];
        expect((await chamar('POST', '/api/acessos-escala/vincular', token: admin, json: {'usuarioId': usuarioId, 'membroId': membroId})).$1, 200);
      }

      // Bruno vê só a semana firme e um aviso sem nomes da outra.
      var minha = (await chamar('GET', '/api/minha-escala', token: tokBruno)).$2 as Map;
      expect([for (final c in minha['cultos']) c['data']], ['2026-11-01']);
      expect(minha['semanasEmElaboracao'], [{'semana': '2026-11-02', 'rotulo': '02/11 a 08/11'}]);
      // Semana firme: a equipe completa da escala dele, só o primeiro nome e o dele marcado.
      expect(minha['cultos'].single['equipes'], [
        {'tipo': 'louvor', 'titulo': 'Escala do louvor', 'funcoes': [{'funcao': 'Violão', 'pessoas': [{'nome': 'Bruno', 'voce': true}]}]},
      ]);
      // A ministra vê o culto dela em elaboração, com o selo, para escolher as músicas; sem a equipe.
      final daAna = (await chamar('GET', '/api/minha-escala', token: tokAna)).$2 as Map;
      expect(daAna['cultos'].single, containsPair('emElaboracao', true));
      expect(daAna['cultos'].single['podeEscolherMusicas'], isTrue);
      expect(daAna['cultos'].single['equipes'], isEmpty);

      // Só quem monta a escala muda a chave; semana tem de ser uma segunda-feira.
      final comissao = await criarUsuario('comissao', Perfil.comissaoLouvor);
      final midia = await criarUsuario('midia', Perfil.telao);
      Future<int> semana(String token, Map<String, dynamic> corpo) async => (await chamar('POST', '/api/escalas/semana', token: token, json: corpo)).$1;
      expect(await semana(midia, {'tipo': 'louvor', 'semana': '2026-11-02', 'estado': 'firme'}), 403);
      expect(await semana(comissao, {'tipo': 'pastoral', 'semana': '2026-11-02', 'estado': 'firme'}), 403);
      expect(await semana(comissao, {'tipo': 'louvor', 'semana': '2026-11-03', 'estado': 'firme'}), 400);
      expect(await semana(comissao, {'tipo': 'louvor', 'semana': '2026-11-02', 'estado': 'pronta'}), 400);
      expect(await semana(comissao, {'tipo': 'louvor', 'semana': '2026-11-02', 'estado': 'firme'}), 200);
      minha = (await chamar('GET', '/api/minha-escala', token: tokBruno)).$2 as Map;
      expect([for (final c in minha['cultos']) c['data']], ['2026-11-01', '2026-11-08']);
      expect(minha['semanasEmElaboracao'], isEmpty);
      expect(minha['cultos'].last.containsKey('emElaboracao'), isFalse);
      final equipe08 = {for (final f in minha['cultos'].last['equipes'].single['funcoes']) f['funcao']: f['pessoas']};
      expect(equipe08['Ministro'], [{'nome': 'Ana'}]);
      expect(equipe08['Violão'], [{'nome': 'Bruno', 'voce': true}]);
      nov = await mes('2026-11');
      expect(nov['semanas']['louvor']['2026-11-02'], 'firme');
      expect(nov['semanas']['pastoral']['2026-11-02'], 'elaboracao'); // cada escala tem a sua chave

      // Pode voltar para em elaboração; a auditoria registra as duas mudanças.
      expect(await semana(comissao, {'tipo': 'louvor', 'semana': '2026-11-02', 'estado': 'elaboracao'}), 200);
      expect([for (final c in ((await chamar('GET', '/api/minha-escala', token: tokBruno)).$2 as Map)['cultos']) c['data']], ['2026-11-01']);
      final trilha = (await chamar('GET', '/api/auditoria?tipo=escala', token: admin)).$2 as List;
      expect([for (final e in trilha) e['acao']], containsAll(['semana-liberada', 'semana-em-elaboracao']));
    });

    test('observação da escala e observação da música chegam à Minha Escala e ao convidado', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      await liberarMes('2026-11');
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final (stMus, mus) = await chamar('POST', '/api/repertorio', token: admin,
          json: {'titulo': 'Abertura', 'cantor': 'Cantor', 'tomDiakonia': 'G', 'observacoes': 'Intro só teclado; bateria entra no refrão'});
      expect(stMus, 201);
      final d01 = culto(await mes('2026-11'), '2026-11-01')['id'];
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]});
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'musicas': [{'repertorioId': mus['id'], 'tom': 'G'}]});

      // Só quem monta aquela escala escreve a observação; até 500 letras.
      final comissao = await criarUsuario('comissao', Perfil.comissaoLouvor);
      expect((await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'pastoral', 'observacao': 'x'})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'louvor', 'observacao': 'x' * 501})).$1, 400);
      final (stObs, c01) = await chamar('PUT', '/api/escalas/$d01', token: comissao,
          json: {'tipo': 'louvor', 'observacao': ' Ensaio sábado 17h '});
      expect(stObs, 200);
      expect(c01['observacoes'], {'louvor': 'Ensaio sábado 17h'});
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'pastoral', 'observacao': 'Recado só da pastoral'});
      // A comissão do louvor vê a pastoral (perfil padrão); a observação da pastoral vem junto, a da recepção não existiria.
      expect(culto(await mes('2026-11', token: comissao), '2026-11-01')['observacoes'], containsPair('louvor', 'Ensaio sábado 17h'));

      // Minha Escala: só a observação das escalas em que a pessoa está e a da música para a banda.
      final tok = await criarUsuario('bruno.reis', Perfil.integrante);
      final usuarioId = ((await chamar('GET', '/api/acessos-escala', token: admin)).$2['usuarios'] as List).firstWhere((u) => u['login'] == 'bruno.reis')['id'];
      await chamar('POST', '/api/acessos-escala/vincular', token: admin, json: {'usuarioId': usuarioId, 'membroId': bruno});
      final c = ((await chamar('GET', '/api/minha-escala', token: tok)).$2 as Map)['cultos'].single as Map;
      expect(c['observacoes'], [{'tipo': 'louvor', 'titulo': 'Escala do louvor', 'texto': 'Ensaio sábado 17h'}]);
      expect(c['musicas'].single['observacoes'], 'Intro só teclado; bateria entra no refrão');

      // Apagar: texto vazio tira a observação; a auditoria registra.
      await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'louvor', 'observacao': ''});
      expect(culto(await mes('2026-11'), '2026-11-01')['observacoes'], {'pastoral': 'Recado só da pastoral'});
      final trilha = (await chamar('GET', '/api/auditoria?tipo=escala', token: admin)).$2 as List;
      expect([for (final e in trilha) e['acao']].where((a) => a == 'observacao-alterada').length, 3);

      // Convidado: vê a observação da escala dele e a da música.
      await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'louvor', 'observacao': 'Chegar 18h30'});
      final conv = (await chamar('POST', '/api/convidados', token: comissao, json: {'nome': 'Marcos Lima'})).$2['id'];
      await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'louvor', 'funcao': 'Baixo', 'membros': [conv]});
      final link = (await chamar('POST', '/api/convidados/$conv/link', token: comissao)).$2['link'] as String;
      final pub = (await chamar('POST', '/api/public/convidado', json: {'token': link.split('#').last})).$2 as Map;
      expect(pub['cultos'].single['observacoes'].single['texto'], 'Chegar 18h30');
      expect(pub['cultos'].single['musicas'].single['observacoes'], 'Intro só teclado; bateria entra no refrão');
    });

    test('observação em destaque (opcional) chega à Minha Escala, sai com o texto apagado e vale para a música', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      await liberarMes('2026-11');
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final (_, mus) = await chamar('POST', '/api/repertorio', token: admin,
          json: {'titulo': 'Abertura', 'cantor': 'Cantor', 'observacoes': 'Só teclado', 'observacoesDestaque': true});
      expect(mus['observacoesDestaque'], isTrue);
      final d01 = culto(await mes('2026-11'), '2026-11-01')['id'];
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]});
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'musicas': [{'repertorioId': mus['id'], 'tom': 'G'}]});

      expect((await chamar('PUT', '/api/escalas/$d01', token: admin,
          json: {'tipo': 'louvor', 'observacaoDestaque': 'sim'})).$1, 400);
      final (st, c01) = await chamar('PUT', '/api/escalas/$d01', token: admin,
          json: {'tipo': 'louvor', 'observacao': 'Chegar 18h', 'observacaoDestaque': true});
      expect(st, 200);
      expect(c01['observacoesDestaque'], ['louvor']);

      final tok = await criarUsuario('bruno.reis', Perfil.integrante);
      final usuarioId = ((await chamar('GET', '/api/acessos-escala', token: admin)).$2['usuarios'] as List).firstWhere((u) => u['login'] == 'bruno.reis')['id'];
      await chamar('POST', '/api/acessos-escala/vincular', token: admin, json: {'usuarioId': usuarioId, 'membroId': bruno});
      final c = ((await chamar('GET', '/api/minha-escala', token: tok)).$2 as Map)['cultos'].single as Map;
      expect(c['observacoes'].single['destaque'], isTrue);
      expect(c['musicas'].single['observacoesDestaque'], isTrue);

      // PDF com a observação em destaque é gerado normalmente.
      for (final formato in ['retrato', 'paisagem']) {
        final pdf = await handler(Request('GET', Uri.parse('http://x/api/escalas/pdf?mes=2026-11&tipo=louvor&formato=$formato'),
            headers: {'authorization': 'Bearer $admin'}));
        expect(pdf.statusCode, 200, reason: formato);
      }

      // Tirar o destaque; depois apagar o texto não deixa destaque escondido para a próxima observação.
      final (_, semDestaque) = await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'observacaoDestaque': false});
      expect(semDestaque.containsKey('observacoesDestaque'), isFalse);
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'observacaoDestaque': true});
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'observacao': ''});
      final (_, nova) = await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'observacao': 'Outra'});
      expect(nova.containsKey('observacoesDestaque'), isFalse);
    });

    test('observação interna: só quem monta a escala vê; nunca vai para Minha Escala, convidado ou WhatsApp', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      await liberarMes('2026-11');
      final bruno = await membro('Bruno Reis', ministerios: ['Louvor']);
      final (stMus, mus) = await chamar('POST', '/api/repertorio', token: admin, json: {
        'titulo': 'Abertura', 'cantor': 'Cantor', 'tomDiakonia': 'G',
        'observacoes': 'Intro só teclado', 'observacoesInternas': 'Pedir autorização da editora',
      });
      expect(stMus, 201);
      expect(mus['observacoesInternas'], 'Pedir autorização da editora');
      final d01 = culto(await mes('2026-11'), '2026-11-01')['id'];
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [bruno]});
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'musicas': [{'repertorioId': mus['id'], 'tom': 'G'}]});

      // Quem monta o louvor escreve a interna do louvor; a da pastoral não.
      final comissao = await criarUsuario('comissao', Perfil.comissaoLouvor);
      expect((await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'pastoral', 'observacaoInterna': 'x'})).$1, 403);
      expect((await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'louvor', 'observacaoInterna': 'x' * 2001})).$1, 400);
      final (st, c01) = await chamar('PUT', '/api/escalas/$d01', token: comissao,
          json: {'tipo': 'louvor', 'observacao': 'Ensaio sábado 17h', 'observacaoInterna': ' Bruno pediu folga em dezembro '});
      expect(st, 200);
      expect(c01['observacoesInternas'], {'louvor': 'Bruno pediu folga em dezembro'});
      expect(c01['observacoes'], {'louvor': 'Ensaio sábado 17h'});
      await chamar('PUT', '/api/escalas/$d01', token: admin, json: {'tipo': 'pastoral', 'observacaoInterna': 'Só da pastoral'});

      // Painel: o admin vê as duas; a comissão vê a pastoral, mas não a interna dela.
      expect(culto(await mes('2026-11'), '2026-11-01')['observacoesInternas'],
          {'pastoral': 'Só da pastoral', 'louvor': 'Bruno pediu folga em dezembro'});
      final daComissao = await mes('2026-11', token: comissao);
      expect(culto(daComissao, '2026-11-01')['observacoesInternas'], {'louvor': 'Bruno pediu folga em dezembro'});
      expect(jsonEncode(daComissao['whatsapp']), isNot(contains('folga')));
      expect(jsonEncode((await mes('2026-11'))['whatsapp']), isNot(contains('Só da pastoral')));

      // Minha Escala: nada da interna, nem da escala nem da música.
      final tok = await criarUsuario('bruno.reis', Perfil.integrante);
      final usuarioId = ((await chamar('GET', '/api/acessos-escala', token: admin)).$2['usuarios'] as List).firstWhere((u) => u['login'] == 'bruno.reis')['id'];
      await chamar('POST', '/api/acessos-escala/vincular', token: admin, json: {'usuarioId': usuarioId, 'membroId': bruno});
      final minha = jsonEncode((await chamar('GET', '/api/minha-escala', token: tok)).$2);
      expect(minha, contains('Ensaio sábado 17h'));
      expect(minha, isNot(contains('folga')));
      expect(minha, isNot(contains('editora')));

      // Convidado: idem.
      final conv = (await chamar('POST', '/api/convidados', token: comissao, json: {'nome': 'Marcos Lima'})).$2['id'];
      await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'louvor', 'funcao': 'Baixo', 'membros': [conv]});
      final link = (await chamar('POST', '/api/convidados/$conv/link', token: comissao)).$2['link'] as String;
      final pub = jsonEncode((await chamar('POST', '/api/public/convidado', json: {'token': link.split('#').last})).$2);
      expect(pub, contains('Intro só teclado'));
      expect(pub, isNot(contains('folga')));
      expect(pub, isNot(contains('editora')));

      // Repertório: quem só consulta (secretaria) não recebe a interna; quem edita, sim.
      final secretaria = await criarUsuario('secretaria-rep', Perfil.secretaria);
      final listaSecretaria = (await chamar('GET', '/api/repertorio', token: secretaria)).$2 as List;
      expect(listaSecretaria.single.containsKey('observacoesInternas'), isFalse);
      expect(listaSecretaria.single['observacoes'], 'Intro só teclado');
      expect(((await chamar('GET', '/api/repertorio', token: comissao)).$2 as List).single['observacoesInternas'], 'Pedir autorização da editora');

      // Editar outro campo da música mantém a interna; a auditoria não mostra o texto da escala.
      await chamar('PUT', '/api/repertorio/${mus['id']}', token: comissao, json: {'bpm': '70'});
      expect(((await chamar('GET', '/api/repertorio', token: admin)).$2 as List).single['observacoesInternas'], 'Pedir autorização da editora');
      final trilha = jsonEncode((await chamar('GET', '/api/auditoria?tipo=escala', token: admin)).$2);
      expect(trilha, contains('observacao-interna-alterada'));
      expect(trilha, isNot(contains('folga')));

      // Apagar com texto vazio.
      await chamar('PUT', '/api/escalas/$d01', token: comissao, json: {'tipo': 'louvor', 'observacaoInterna': ''});
      expect(culto(await mes('2026-11'), '2026-11-01')['observacoesInternas'], {'pastoral': 'Só da pastoral'});
    });

    test('convidado pelo nome livre: entra na escala e abre o link temporário só com os cultos dele', () async {
      await chamar('PUT', '/api/admin/configuracoes', token: admin, json: {'siteCultos': 'Domingo — 19h'});
      await chamar('POST', '/api/escalas/gerar', token: admin, json: {'mes': '2026-11'});
      final ana = await membro('Ana Maria Souza', ministerios: ['Louvor']);
      final abertura = await musica('Abertura', tom: 'G');
      final comissao = await criarUsuario('comissao', Perfil.comissaoLouvor);
      final midia = await criarUsuario('midia', Perfil.telao);

      // Só quem monta alguma escala cria convidado; nome vazio não vale; o mesmo nome reaproveita.
      expect((await chamar('POST', '/api/convidados', token: midia, json: {'nome': 'Marcos Lima'})).$1, 403);
      expect((await chamar('POST', '/api/convidados', token: comissao, json: {'nome': '  '})).$1, 400);
      final (st, conv) = await chamar('POST', '/api/convidados', token: comissao, json: {'nome': 'Marcos  Lima'});
      expect(st, 201);
      expect(conv['nome'], 'Marcos Lima');
      final marcos = conv['id'] as String;
      expect(marcos, startsWith('convidado-'));
      expect((await chamar('POST', '/api/convidados', token: comissao, json: {'nome': 'marcos lima'})).$2['id'], marcos);

      // Sem estar escalado não há link.
      expect((await chamar('POST', '/api/convidados/$marcos/link', token: comissao)).$1, 400);

      final dom8 = culto(await mes('2026-11'), '2026-11-08')['id'];
      final (stPut, c8) = await chamar('PUT', '/api/escalas/$dom8', token: comissao,
          json: {'tipo': 'louvor', 'funcao': 'Violão', 'membros': [marcos]});
      expect(stPut, 200, reason: '$c8');
      expect(c8['louvor']['Violão'].single, {'id': marcos, 'nome': 'Marcos Lima', 'convidado': true});
      await chamar('PUT', '/api/escalas/$dom8', token: comissao, json: {'tipo': 'louvor', 'funcao': 'Ministro', 'membros': [ana]});
      await chamar('PUT', '/api/escalas/$dom8', token: comissao, json: {'musicas': [{'repertorioId': abertura, 'tom': 'G'}]});

      // O seletor continua mostrando o convidado do mês; o texto do WhatsApp leva o nome dele.
      final nov = await mes('2026-11', token: comissao);
      expect((nov['pessoas'] as List).firstWhere((p) => p['id'] == marcos), containsPair('convidado', true));
      expect(nov['whatsapp']['louvor'], contains('> Violão: Marcos'));

      // A limpeza de órfãos ao iniciar não tira o convidado (não tem ficha em membros).
      expect(await limparEscalasOrfas(store), 0);

      final (stLink, link) = await chamar('POST', '/api/convidados/$marcos/link', token: comissao);
      expect(stLink, 200);
      expect(link['validoAte'], '2026-11-09');
      final token = (link['link'] as String).split('#').last;
      expect(link['link'], contains('/convidado#'));

      final (stPub, pub) = await chamar('POST', '/api/public/convidado', json: {'token': token});
      expect(stPub, 200, reason: '$pub');
      expect(pub['nome'], 'Marcos');
      final c = (pub['cultos'] as List).single as Map;
      expect(c['data'], '2026-11-08');
      expect(c['funcoes'], [{'tipo': 'louvor', 'funcao': 'Violão'}]);
      final equipe = {for (final f in c['equipes'].single['funcoes'] as List) f['funcao']: f['pessoas']};
      expect(equipe['Ministro'], [{'nome': 'Ana'}]);
      expect(equipe['Violão'], [{'nome': 'Marcos', 'voce': true}]);
      expect(c['equipes'].single['tipo'], 'louvor');
      expect(c['musicas'].single['titulo'], 'Abertura');

      // Gerar de novo troca o link; o anterior para de abrir. Depois da validade, expira.
      final (_, novo) = await chamar('POST', '/api/convidados/$marcos/link', token: comissao);
      expect((await chamar('POST', '/api/public/convidado', json: {'token': token})).$1, 410);
      final tokenNovo = (novo['link'] as String).split('#').last;
      expect((await chamar('POST', '/api/public/convidado', json: {'token': tokenNovo})).$1, 200);
      agora = DateTime(2026, 11, 10, 0, 1);
      expect((await chamar('POST', '/api/public/convidado', json: {'token': tokenNovo})).$1, 410);
    });
  });
}
