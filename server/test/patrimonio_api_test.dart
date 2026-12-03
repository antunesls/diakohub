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
import 'package:diako_server/permissoes.dart';
import 'package:diako_server/store.dart';
import 'package:diako_server/usuarios.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Store store;
  late Handler handler;
  late String admin, gestor, consulta, outro, gestorId, consultaId;

  Future<(int, dynamic)> chamar(String metodo, String caminho, {String? token, Object? json, List<int>? bytes}) async {
    final r = await handler(Request(metodo, Uri.parse('http://x$caminho'),
        headers: {if (token != null) 'authorization': 'Bearer $token', if (json != null) 'content-type': 'application/json'},
        body: bytes ?? (json == null ? null : jsonEncode(json))));
    final dados = await r.read().expand((b) => b).toList();
    final texto = utf8.decode(dados, allowMalformed: true);
    return (r.statusCode, texto.startsWith('{') || texto.startsWith('[') ? jsonDecode(texto) : dados);
  }

  Future<void> conceder(String usuarioId, String ministerioId, String nivel) async {
    final r = await chamar('PUT', '/api/patrimonio/acessos', token: admin,
        json: {'usuarioId': usuarioId, 'ministerioId': ministerioId, 'nivel': nivel});
    expect(r.$1, 200, reason: '${r.$2}');
  }

  Future<Map<String, dynamic>> criar(String ministerioId) async {
    final r = await chamar('POST', '/api/patrimonio/bens', token: admin, json: {
      'ministerioId': ministerioId, 'nome': 'Mesa $ministerioId', 'categoria': 'Móveis',
      'origem': 'compra', 'localHabitual': 'Depósito', 'localAtual': 'Depósito',
      'conservacao': 'bom', 'valorCentavos': 25000,
    });
    expect(r.$1, 201, reason: '${r.$2}');
    return Map<String, dynamic>.from(r.$2 as Map);
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('diako_patrimonio_api');
    final config = Config.lerJson('{"senhaAdmin":"senha-teste"}', pastaBase: tmp.path);
    store = Store(config.pastaDados);
    await store.carregar();
    await store.salvar('ministerios', {'id': 'louvor', 'nome': 'Louvor'});
    await store.salvar('ministerios', {'id': 'infantil', 'nome': 'Infantil'});
    await store.salvar('membros', {'id': 'maria', 'nome': 'Maria', 'cpf': 'sigiloso', 'telefone': 'privado'});
    final cfg = await Configuracoes.carregar(config, urlDetectada: 'http://192.168.0.10:8080');
    final usuarios = Usuarios(config.pastaDados);
    final perfil = Perfil(id: 'equipe-patrimonio', nome: 'Equipe', descricao: '', permissoes: {Permissao.sessao});
    gestorId = (await usuarios.criar(nome: 'Ana', login: 'ana', perfil: perfil, senha: 'senha-forte-123')).id;
    consultaId = (await usuarios.criar(nome: 'Beto', login: 'beto', perfil: perfil, senha: 'senha-forte-123')).id;
    await usuarios.criar(nome: 'Caio', login: 'caio', perfil: Perfil.bazarCoordenacao, senha: 'senha-forte-123');
    final auth = Auth(conferirSenha: cfg.conferirSenha, pastaDados: config.pastaDados, usuarios: usuarios);
    final web = Directory(p.join(tmp.path, 'web'))..createSync();
    handler = Servidor(store: store, auth: auth,
      holyrics: HolyricsDireto(host: 'h', porta: 1, token: 't', cliente: MockClient((_) async => http.Response('{}', 200))),
      cartazes: Cartazes(config.pastaCartazes), backup: Backup(pastaDados: config.pastaDados),
      pastaWeb: web.path, urlOracao: cfg.urlOracao, cartazesNoHolyrics: false,
      historico: Historico(config.pastaDados), cfg: cfg).handler;
    Future<String> entrar(Map<String, String> corpo) async => (await chamar('POST', '/api/login', json: corpo)).$2['token'] as String;
    admin = await entrar({'senha': 'senha-teste'});
    gestor = await entrar({'usuario': 'ana', 'senha': 'senha-forte-123'});
    consulta = await entrar({'usuario': 'beto', 'senha': 'senha-forte-123'});
    outro = await entrar({'usuario': 'caio', 'senha': 'senha-forte-123'});
  });
  tearDown(() async { await store.fechar(); await tmp.delete(recursive: true); });

  test('gestor solicita e acompanha só o próprio bem sem entrar na Gestão da Casa', () async {
    await conceder(gestorId, 'louvor', 'gestao');
    await conceder(consultaId, 'louvor', 'consulta');
    final bem = await criar('louvor');
    final privado = await criar('infantil');
    final caminho = '/api/patrimonio/bens/${bem['id']}/tarefas-casa';
    final corpo = {'titulo': 'Reparar mesa', 'prazo': '2026-12-15', 'detalhes': 'Pé solto',
      'bemId': privado['id'], 'estado': 'concluida', 'responsavel': 'Não atribuir'};
    expect((await chamar('POST', caminho, token: consulta, json: corpo)).$1, 403);
    expect((await chamar('POST', '/api/patrimonio/bens/${privado['id']}/tarefas-casa', token: gestor, json: corpo)).$1, 403);
    final r = await chamar('POST', caminho, token: gestor, json: corpo);
    expect(r.$1, 201, reason: '${r.$2}');
    expect(r.$2['bemId'], bem['id']);
    expect(r.$2['estado'], 'aberta');
    expect(store.buscar('gestaoCasa', r.$2['id'])!['responsavel'], '');
    expect((await chamar('GET', '/api/casa', token: gestor)).$1, 403);
    expect((await chamar('POST', '/api/casa/tarefas/${r.$2['id']}/concluir', token: gestor,
      json: {'data': '2026-12-01', 'executor': 'Ana'})).$1, 403);
    await chamar('POST', '/api/casa/tarefas', token: admin,
      json: {'tipo': 'pendencia', 'titulo': 'Privada', 'prazo': '2026-12-10', 'bemId': privado['id']});
    await chamar('POST', '/api/casa/tarefas/${r.$2['id']}/concluir', token: admin,
      json: {'data': '2026-12-01', 'executor': 'João', 'valor': 150.50, 'observacao': 'Reparado'});
    final lista = await chamar('GET', caminho, token: gestor);
    expect(lista.$1, 200);
    expect(lista.$2, hasLength(1));
    expect(lista.$2[0]['estado'], 'concluida');
    expect(lista.$2[0]['valor'], 150.50);
    expect(lista.$2[0], isNot(contains('anexos')));
    expect((await chamar('GET', caminho, token: consulta)).$1, 200);
    expect((await chamar('GET', '/api/patrimonio/bens/${privado['id']}/tarefas-casa', token: gestor)).$1, 403);
    await chamar('DELETE', '/api/patrimonio/acessos/$gestorId/louvor', token: admin);
    expect((await chamar('GET', caminho, token: gestor)).$1, 403);
    expect((await chamar('POST', caminho, token: gestor, json: corpo)).$1, 403);
  });

  test('etiquetas antigas entram na ficha, na busca e não repetem', () async {
    final r = await chamar('POST', '/api/patrimonio/bens', token: admin, json: {
      'ministerioId': 'louvor', 'nome': 'Caixa', 'categoria': 'Som', 'origem': 'compra',
      'localHabitual': 'Sala', 'conservacao': 'bom', 'codigosAntigos': [' 12345 ', '7891234567895'],
    });
    expect(r.$1, 201, reason: '${r.$2}');
    expect(r.$2['codigosAntigos'], ['12345', '7891234567895']);

    await criar('louvor');
    final dup = await chamar('POST', '/api/patrimonio/bens', token: admin, json: {
      'ministerioId': 'infantil', 'nome': 'Outra', 'categoria': 'Som', 'origem': 'compra',
      'localHabitual': 'Sala', 'conservacao': 'bom', 'codigosAntigos': ['12345'],
    });
    expect(dup.$1, 400);
    expect(dup.$2['erro'], contains('PAT-'));

    final busca = await chamar('GET', '/api/patrimonio/relatorio.csv?busca=7891234567895', token: admin);
    expect(busca.$1, 200);
    final csv = utf8.decode(busca.$2 as List<int>);
    expect(csv, contains('Caixa'));
    expect(csv, contains('Etiquetas antigas'));

    final ficha = await chamar('GET', '/api/patrimonio/bens/${r.$2['id']}', token: admin);
    expect(ficha.$1, 200);
    expect(ficha.$2['codigosAntigos'], ['12345', '7891234567895']);
  });

  test('seleção da Casa respeita escopos e não expõe a ficha patrimonial', () async {
    await conceder(gestorId, 'louvor', 'gestao');
    final bem = await criar('louvor');
    final privado = await criar('infantil');
    final lista = await chamar('GET', '/api/casa/bens', token: admin);
    expect(lista.$1, 200);
    expect(lista.$2, hasLength(2));
    expect(lista.$2[0], isNot(contains('valorCentavos')));
    expect(lista.$2[0], isNot(contains('historico')));
    expect((await chamar('GET', '/api/casa/bens', token: gestor)).$1, 403);
    final t = await chamar('POST', '/api/casa/tarefas', token: admin, json: {
      'tipo': 'pendencia', 'titulo': 'Reparar', 'prazo': '2026-12-10', 'bemId': bem['id']});
    expect(t.$1, 201);
    expect(t.$2['bemId'], bem['id']);
    final alterada = await chamar('PUT', '/api/casa/tarefas/${t.$2['id']}', token: admin, json: {'bemId': privado['id']});
    expect(alterada.$1, 200);
    expect(alterada.$2['bemId'], privado['id']);
    expect((await chamar('POST', '/api/casa/tarefas', token: admin,
      json: {'tipo': 'pendencia', 'titulo': 'Erro', 'prazo': '2026-12-10', 'bemId': 'inexistente'})).$1, 410);
  });

  test('baixa mantém histórico vinculado mas impede novas solicitações e vínculos', () async {
    final bem = await criar('igreja');
    final caminho = '/api/patrimonio/bens/${bem['id']}';
    final tarefa = await chamar('POST', '$caminho/tarefas-casa', token: admin,
      json: {'titulo': 'Reparar', 'prazo': '2026-12-10'});
    expect(tarefa.$1, 201);
    expect((await chamar('POST', '$caminho/baixa', token: admin, json: {'motivo': 'Irrecuperável'})).$1, 200);
    expect((await chamar('GET', '$caminho/tarefas-casa', token: admin)).$2, hasLength(1));
    expect((await chamar('POST', '$caminho/tarefas-casa', token: admin,
      json: {'titulo': 'Nova', 'prazo': '2026-12-10'})).$1, 400);
    expect((await chamar('GET', '/api/casa/bens', token: admin)).$2, isEmpty);
    expect((await chamar('POST', '/api/casa/tarefas', token: admin,
      json: {'tipo': 'pendencia', 'titulo': 'Nova', 'prazo': '2026-12-10', 'bemId': bem['id']})).$1, 400);
  });

  test('sessão obrigatória e nenhum acesso implícito pelo Bazar', () async {
    expect((await chamar('GET', '/api/patrimonio')).$1, 401);
    expect((await chamar('GET', '/api/patrimonio', token: outro)).$1, 403);
    expect((await chamar('GET', '/api/patrimonio', token: admin)).$1, 200);
    expect(Permissao.porNome('patrimonioGeral'), isNotNull);
    expect((await chamar('GET', '/api/membros/relatorio.pdf', token: outro)).$1, 403);
    expect((await chamar('GET', '/api/membros/maria/termo-lgpd.pdf', token: outro)).$1, 403);
  });

  test('isolamento por ministério, consulta sem escrita e revogação imediata', () async {
    await conceder(gestorId, 'louvor', 'gestao');
    await conceder(consultaId, 'louvor', 'consulta');
    final bem = await criar('louvor');
    final privado = await criar('infantil');
    final lista = (await chamar('GET', '/api/patrimonio', token: gestor)).$2;
    expect((lista['bens'] as List).map((b) => b['id']), [bem['id']]);
    expect((await chamar('GET', '/api/patrimonio/bens/${privado['id']}', token: gestor)).$1, 403);
    expect((await chamar('PUT', '/api/patrimonio/bens/${bem['id']}', token: consulta, json: {'nome': 'Mudou'})).$1, 403);
    expect((await chamar('PUT', '/api/patrimonio/acessos', token: gestor,
      json: {'usuarioId': consultaId, 'ministerioId': 'infantil', 'nivel': 'gestao'})).$1, 403);
    expect((await chamar('GET', '/api/eu', token: gestor)).$2['permissoes'], contains('patrimonio'));
    expect((await chamar('DELETE', '/api/patrimonio/acessos/$gestorId/louvor', token: admin)).$1, 200);
    expect((await chamar('GET', '/api/patrimonio', token: gestor)).$1, 403);
    expect((await chamar('GET', '/api/eu', token: gestor)).$2['permissoes'], isNot(contains('patrimonio')));
  });

  test('foto privada, etiquetas e relatórios respeitam o escopo', () async {
    await conceder(gestorId, 'louvor', 'gestao');
    final bem = await criar('infantil');
    final caminho = '/api/patrimonio/bens/${bem['id']}';
    final foto = img.encodeJpg(img.Image(width: 8, height: 8));
    expect((await chamar('POST', '$caminho/foto', token: gestor, bytes: foto)).$1, 403);
    expect((await chamar('POST', '$caminho/foto', token: admin, bytes: foto)).$1, 200);
    expect((await chamar('GET', '$caminho/foto', token: gestor)).$1, 403);
    expect((await chamar('GET', '$caminho/foto', token: admin)).$1, 200);
    expect((await chamar('GET', '/api/patrimonio/etiquetas.pdf?ids=${bem['id']}', token: gestor)).$1, 403);
    expect((await chamar('GET', '/api/patrimonio/relatorio.csv?ministerioId=infantil', token: gestor)).$1, 403);
    expect((await chamar('GET', '/api/patrimonio/etiquetas.pdf?ids=${bem['id']}', token: admin)).$1, 200);
    expect((await chamar('GET', '/api/patrimonio/relatorio.pdf?ministerioId=infantil', token: admin)).$1, 200);
  });

  test('PDF e CSV do patrimônio respeitam busca, categoria e situação da tela', () async {
    await conceder(consultaId, 'louvor', 'consulta');
    final alvo = await criar('louvor');
    final outroBem = await criar('louvor');
    await store.salvar('patrimonioBens', {...outroBem, 'nome': 'Cabo de áudio', 'categoria': 'Som'});
    final resultado = await chamar('GET', '/api/patrimonio/relatorio.csv?ministerioId=louvor&busca=Mesa&categoria=M%C3%B3veis&situacao=disponivel', token: consulta);
    expect(resultado.$1, 200);
    final csv = utf8.decode(resultado.$2 as List<int>);
    expect(csv, contains(alvo['codigo']));
    expect(csv, isNot(contains(outroBem['codigo'])));
    expect((await chamar('GET', '/api/patrimonio/relatorio.pdf?ministerioId=infantil&busca=Mesa', token: consulta)).$1, 403);
  });

  test('destino consulta apenas projeção dos recebidos, sem ficha completa de pessoas', () async {
    await conceder(gestorId, 'louvor', 'gestao');
    await conceder(consultaId, 'infantil', 'consulta');
    final bem = await criar('louvor');
    final saida = await chamar('POST', '/api/patrimonio/emprestimos', token: gestor, json: {
      'bemIds': [bem['id']], 'destinoTipo': 'ministerio', 'destinoId': 'infantil',
      'responsavelId': 'maria', 'previsaoDevolucao': '2099-12-01',
    });
    expect(saida.$1, 201, reason: '${saida.$2}');
    final lista = (await chamar('GET', '/api/patrimonio', token: consulta)).$2;
    expect(lista['bens'], isEmpty);
    expect((lista['recebidos'] as List), hasLength(1));
    expect(lista['recebidos'][0]['destinoId'], 'infantil');
    expect(lista['recebidos'][0]['destinoNome'], 'Infantil');
    expect(jsonEncode(lista['recebidos']), isNot(contains('valorCentavos')));
    expect((await chamar('GET', '/api/patrimonio/bens/${bem['id']}', token: consulta)).$1, 403);
    expect((await chamar('POST', '/api/patrimonio/emprestimos/${saida.$2['id']}/devolver', token: consulta,
      json: {'bemIds': [bem['id']], 'conservacao': 'bom'})).$1, 403);
    final pessoas = await chamar('GET', '/api/patrimonio/pessoas', token: gestor);
    expect(pessoas.$1, 200);
    expect(jsonEncode(pessoas.$2), isNot(contains('sigiloso')));
    expect(jsonEncode(pessoas.$2), isNot(contains('privado')));
  });

  test('prorrogar, lembrete, lote e PDF da conferência pela API; registro inexistente responde 410', () async {
    await conceder(gestorId, 'louvor', 'gestao');
    await conceder(consultaId, 'louvor', 'consulta');
    final (stLote, lote) = await chamar('POST', '/api/patrimonio/bens/lote', token: gestor, json: {'ministerioId': 'louvor', 'itens': [
      {'nome': 'Cabo', 'categoria': 'Som', 'localHabitual': 'Armário'},
      {'nome': 'Pedestal', 'categoria': 'Som', 'localHabitual': 'Armário'},
    ]});
    expect(stLote, 201, reason: '$lote');
    expect((lote as List).map((b) => b['codigo']), ['PAT-0001', 'PAT-0002']);
    expect((await chamar('POST', '/api/patrimonio/bens/lote', token: consulta, json: {'ministerioId': 'louvor', 'itens': []})).$1, 403);
    final (_, e) = await chamar('POST', '/api/patrimonio/emprestimos', token: gestor, json: {
      'bemIds': [lote.first['id']], 'destinoTipo': 'membro', 'destinoId': 'maria', 'previsaoDevolucao': '2999-01-10'});
    final (stP, p) = await chamar('POST', '/api/patrimonio/emprestimos/${e['id']}/prorrogar', token: gestor, json: {'previsaoDevolucao': '2999-02-01'});
    expect((stP, p['previsaoDevolucao']), (200, '2999-02-01'));
    expect((await chamar('POST', '/api/patrimonio/emprestimos/${e['id']}/prorrogar', token: consulta, json: {'previsaoDevolucao': '2999-03-01'})).$1, 403);
    final (stL, l) = await chamar('GET', '/api/patrimonio/emprestimos/${e['id']}/lembrete', token: gestor);
    expect(stL, 200);
    expect(l['texto'], contains('Cabo (PAT-0001)'));
    expect(l['telefone'], isNull, reason: 'telefone inválido no cadastro não vira link');
    final (_, c) = await chamar('POST', '/api/patrimonio/conferencias', token: gestor, json: {'ministerioId': 'louvor'});
    final (stPdf, pdf) = await chamar('GET', '/api/patrimonio/conferencias/${c['id']}/relatorio.pdf', token: consulta);
    expect(stPdf, 200);
    expect(String.fromCharCodes((pdf as List<int>).take(5)), '%PDF-');
    expect((await chamar('GET', '/api/patrimonio/conferencias/${c['id']}/relatorio.pdf', token: outro)).$1, 403);
    final (st410, erro) = await chamar('GET', '/api/patrimonio/bens/nao-existe', token: admin);
    expect((st410, erro['erro']), (410, 'Registro de patrimônio não encontrado.'));
    final (_, eu) = await chamar('GET', '/api/eu', token: admin);
    expect(eu['permissoes'], containsAll(['patrimonio', 'patrimonioGeral']));
    final (_, euGestor) = await chamar('GET', '/api/eu', token: gestor);
    expect(euGestor['permissoes'], contains('patrimonio'));
    expect(euGestor['permissoes'], isNot(contains('patrimonioGeral')));
  });
}
