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
  late String admin;
  late String voluntario;
  late String coordenacao;
  late String casa;

  Future<(int, dynamic)> chamar(String metodo, String caminho, {String? token, Object? json, List<int>? bytes}) async {
    final r = await handler(Request(metodo, Uri.parse('http://x$caminho'),
        headers: {if (token != null) 'authorization': 'Bearer $token', if (json != null) 'content-type': 'application/json'},
        body: bytes ?? (json == null ? null : jsonEncode(json))));
    final dados = await r.read().expand((b) => b).toList();
    final texto = utf8.decode(dados, allowMalformed: true);
    return (r.statusCode, texto.startsWith('{') || texto.startsWith('[') ? jsonDecode(texto) : dados);
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('diako_bazar_api');
    final config = Config.lerJson('{"senhaAdmin":"senha-teste"}', pastaBase: tmp.path);
    store = Store(config.pastaDados);
    await store.carregar();
    final cfg = await Configuracoes.carregar(config, urlDetectada: 'http://192.168.0.10:8080');
    final usuarios = Usuarios(config.pastaDados);
    final auth = Auth(conferirSenha: cfg.conferirSenha, pastaDados: config.pastaDados, usuarios: usuarios);
    await usuarios.criar(nome: 'Rute', login: 'rute', perfil: Perfil.bazar, senha: 'senha-forte-123');
    await usuarios.criar(nome: 'Marta', login: 'marta', perfil: Perfil.bazarCoordenacao, senha: 'senha-forte-123');
    await usuarios.criar(nome: 'Joel', login: 'joel', perfil: Perfil.gestaoCasa, senha: 'senha-forte-123');
    final web = Directory(p.join(tmp.path, 'web'))..createSync();
    handler = Servidor(store: store, auth: auth,
      holyrics: HolyricsDireto(host: 'h', porta: 1, token: 't', cliente: MockClient((_) async => http.Response('{}', 200))),
      cartazes: Cartazes(config.pastaCartazes), backup: Backup(pastaDados: config.pastaDados),
      pastaWeb: web.path, urlOracao: cfg.urlOracao, cartazesNoHolyrics: false,
      historico: Historico(config.pastaDados), cfg: cfg,
      restauracao: Restauracao(store: store, backup: Backup(pastaDados: config.pastaDados),
        pastaDados: config.pastaDados, pastaCartazes: config.pastaCartazes)).handler;
    Future<String> entrar(Map<String, String> corpo) async => (await chamar('POST', '/api/login', json: corpo)).$2['token'] as String;
    admin = await entrar({'senha': 'senha-teste'});
    voluntario = await entrar({'usuario': 'rute', 'senha': 'senha-forte-123'});
    coordenacao = await entrar({'usuario': 'marta', 'senha': 'senha-forte-123'});
    casa = await entrar({'usuario': 'joel', 'senha': 'senha-forte-123'});
  });
  tearDown(() async {
    await store.fechar();
    await tmp.delete(recursive: true);
  });

  test('permissões: voluntário consulta, coordenação altera, outros perfis não entram', () async {
    expect(permissaoDaRota('GET', 'api/bazar'), Permissao.bazar);
    expect(permissaoDaRota('POST', 'api/bazar/itens'), Permissao.bazarGerenciar);
    expect(Perfil.administrador.pode(Permissao.bazarGerenciar), isTrue);
    expect((await chamar('GET', '/api/bazar')).$1, 401);
    expect((await chamar('GET', '/api/bazar', token: casa)).$1, 403);
    expect((await chamar('GET', '/api/bazar', token: voluntario)).$1, 200);
    final item = {'nome': 'Casaco', 'categoria': 'Roupas', 'tipo': 'unico', 'precoCentavos': 2500};
    expect((await chamar('POST', '/api/bazar/itens', token: voluntario, json: item)).$1, 403);
    expect((await chamar('GET', '/api/membros', token: coordenacao)).$1, 403);
    final (st, criado) = await chamar('POST', '/api/bazar/itens', token: coordenacao, json: item);
    expect(st, 201);
    expect(criado['codigo'], 'BZ-0001');
    expect(criado['criadoPor'], 'Marta');
  });

  test('fluxo de estoque: doação, item, baixa, inventário e erros com a mensagem certa', () async {
    final (_, doacao) = await chamar('POST', '/api/bazar/doacoes', token: coordenacao,
        json: {'doador': 'Família Rocha', 'data': '2026-11-22', 'descricao': 'Roupas'});
    final (_, bolo) = await chamar('POST', '/api/bazar/itens', token: coordenacao, json: {
      'nome': 'Bolo de pote', 'categoria': 'Comidas', 'tipo': 'quantidade', 'precoCentavos': 800, 'quantidade': 5,
      'doacaoId': doacao['id']});
    final id = bolo['id'];
    var (st, r) = await chamar('POST', '/api/bazar/itens/$id/baixa', token: coordenacao, json: {'quantidade': 9, 'motivo': 'perda'});
    expect(st, 409);
    expect(r['erro'], contains('Só há 5'));
    (st, r) = await chamar('POST', '/api/bazar/itens/$id/ajuste', token: coordenacao, json: {'contagem': 3});
    expect((st, r['quantidade']), (200, 3));
    expect((await chamar('POST', '/api/bazar/itens/nao-existe/baixa', token: coordenacao, json: {'motivo': 'perda'})).$1, 404);
    expect((await chamar('DELETE', '/api/bazar/doacoes/${doacao['id']}', token: coordenacao)).$1, 409);
    expect((await chamar('POST', '/api/bazar/itens', token: coordenacao, json: {'nome': 'X'})).$1, 400);
    final (_, tudo) = await chamar('GET', '/api/bazar', token: voluntario);
    expect((tudo['itens'] as List).single['quantidade'], 3);
    expect((tudo['doacoes'] as List).single['doador'], 'Família Rocha');
    expect(tudo['motivosBaixa'], containsPair('doacao', 'Doado a outra instituição'));
  });

  test('etiquetas: PDF das pendentes e depois marcadas como impressas', () async {
    expect((await chamar('GET', '/api/bazar/etiquetas.pdf', token: coordenacao)).$1, 409);
    final (_, item) = await chamar('POST', '/api/bazar/itens', token: coordenacao,
        json: {'nome': 'Bíblia de estudo', 'categoria': 'Livros', 'precoCentavos': 4000});
    final (st, pdf) = await chamar('GET', '/api/bazar/etiquetas.pdf', token: voluntario);
    expect(st, 200);
    expect(String.fromCharCodes((pdf as List<int>).take(5)), '%PDF-');
    final (_, marcadas) = await chamar('POST', '/api/bazar/etiquetas/impressas', token: coordenacao, json: {'ids': [item['id']]});
    expect(marcadas['marcadas'], 1);
    expect((await chamar('GET', '/api/bazar/etiquetas.pdf', token: coordenacao)).$1, 409);
    expect((await chamar('GET', '/api/bazar/etiquetas.pdf?ids=${item['id']}', token: coordenacao)).$1, 200);
  });

  test('caixa e PDV: voluntário vende, só quem cuida do caixa abre, cancela e fecha', () async {
    expect(Perfil.bazar.entrada, '/bazar/pdv');
    expect(Perfil.bazarCoordenacao.entrada, '/painel');
    expect(permissaoDaRota('POST', 'api/bazar/vendas'), Permissao.bazar);
    expect(permissaoDaRota('POST', 'api/bazar/vendas/x/cancelar'), Permissao.bazarCaixa);
    expect(permissaoDaRota('POST', 'api/bazar/caixas'), Permissao.bazarCaixa);
    await chamar('POST', '/api/bazar/edicoes', token: coordenacao, json: {'nome': 'Natal', 'inicio': '2026-12-05', 'estado': 'aberta'});
    final (_, item) = await chamar('POST', '/api/bazar/itens', token: coordenacao,
        json: {'nome': 'Bolo', 'categoria': 'Comidas', 'tipo': 'quantidade', 'quantidade': 10, 'precoCentavos': 800});
    expect((await chamar('POST', '/api/bazar/caixas', token: voluntario, json: {'nome': 'Caixa 1'})).$1, 403);
    final (st, caixa) = await chamar('POST', '/api/bazar/caixas', token: coordenacao, json: {'nome': 'Caixa 1', 'trocoCentavos': 5000});
    expect(st, 201);
    final (_, pdv) = await chamar('GET', '/api/bazar/pdv?caixa=${caixa['id']}', token: voluntario);
    expect((pdv['itens'] as List).single['codigo'], 'BZ-0001');
    final (stVenda, venda) = await chamar('POST', '/api/bazar/vendas', token: voluntario, json: {
      'caixaId': caixa['id'], 'forma': 'dinheiro', 'recebidoCentavos': 2000, 'totalEsperado': 1600,
      'itens': [{'itemId': item['id'], 'quantidade': 2}]});
    expect(stVenda, 201);
    expect((venda['vendedor'], venda['trocoCentavos']), ('Rute', 400));
    expect((await chamar('POST', '/api/bazar/vendas/${venda['id']}/cancelar', token: voluntario, json: {'motivo': 'x'})).$1, 403);
    expect((await chamar('POST', '/api/bazar/vendas/${venda['id']}/cancelar', token: coordenacao, json: {'motivo': 'erro'})).$1, 200);
    final (_, detalhe) = await chamar('GET', '/api/bazar/caixas/${caixa['id']}', token: voluntario);
    expect((detalhe['vendas'] as List).single['cancelada'], true);
    final (stF, fechado) = await chamar('POST', '/api/bazar/caixas/${caixa['id']}/fechar', token: coordenacao,
        json: {'contagem': {'5000': 1}});
    expect((stF, fechado['fechamento']['diferencaCentavos']), (200, 0));
    // Cancelar venda e fechar caixa ficam na auditoria, com a edição e o caixa no alvo.
    final (_, trilha) = await chamar('GET', '/api/auditoria?tipo=bazar', token: admin);
    final eventos = [for (final ev in trilha as List) ev as Map];
    final cancelada = eventos.singleWhere((ev) => ev['acao'] == 'venda-cancelada');
    expect(cancelada['alvo'], 'Natal · Caixa 1');
    expect(cancelada['detalhe'], allOf(contains('R\$ 16,00'), contains('Rute'), contains('Motivo: erro')));
    final fechamento = eventos.singleWhere((ev) => ev['acao'] == 'caixa-fechado');
    expect(fechamento['alvo'], 'Natal · Caixa 1');
    expect(fechamento['detalhe'], allOf(contains('Esperado R\$ 50,00'), contains('sem diferença')));
  });

  test('PIX do Bazar: sem chave configurada responde 409 explicando onde configurar', () async {
    final (st, r) = await chamar('GET', '/api/bazar/pix?valor=1500', token: voluntario);
    expect(st, 409);
    expect(r['erro'], contains('PIX'));
    expect((await chamar('GET', '/api/bazar/pix.png?valor=1500', token: voluntario)).$1, 409);
  });

  test('relatórios: só quem tem a permissão; PDF e CSV saem da edição aberta', () async {
    expect(permissaoDaRota('GET', 'api/bazar/relatorio.pdf'), Permissao.bazarRelatorios);
    expect(Perfil.bazarCoordenacao.pode(Permissao.bazarRelatorios), isTrue);
    expect(Perfil.bazar.pode(Permissao.bazarRelatorios), isFalse);
    var (st, r) = await chamar('GET', '/api/bazar/relatorio', token: coordenacao);
    expect((st, r['erro']), (400, 'Nenhuma edição do Bazar cadastrada.'));
    await chamar('POST', '/api/bazar/edicoes', token: coordenacao, json: {'nome': 'Natal', 'inicio': '2026-12-05', 'estado': 'aberta'});
    expect((await chamar('GET', '/api/bazar/relatorio', token: voluntario)).$1, 403);
    (st, r) = await chamar('GET', '/api/bazar/relatorio', token: coordenacao);
    expect((st, r['edicao']['nome'], r['totalCentavos']), (200, 'Natal', 0));
    final (stPdf, pdf) = await chamar('GET', '/api/bazar/relatorio.pdf', token: coordenacao);
    expect(stPdf, 200);
    expect(String.fromCharCodes((pdf as List<int>).take(5)), '%PDF-');
    expect((await chamar('GET', '/api/bazar/relatorio.csv?edicao=${r['edicao']['id']}', token: coordenacao)).$1, 200);
    final (stP, promo) = await chamar('POST', '/api/bazar/edicoes/${r['edicao']['id']}/promocoes', token: coordenacao, json: {
      'nome': 'Roupas a R\$ 5', 'categoria': 'Roupas', 'tipo': 'precoFixo', 'valor': 500, 'inicio': '2026-12-06T14:00', 'fim': '2026-12-06T18:00'});
    expect((stP, promo['nome']), (201, 'Roupas a R\$ 5'));
    expect((await chamar('POST', '/api/bazar/edicoes/${r['edicao']['id']}/promocoes', token: voluntario, json: {})).$1, 403);
    expect((await chamar('DELETE', '/api/bazar/edicoes/${r['edicao']['id']}/promocoes/${promo['id']}', token: coordenacao)).$1, 200);
  });

  test('vitrine pública, foto do destaque, QR e slide no mural da TV', () async {
    final (_, vazia) = await chamar('GET', '/api/public/bazar');
    expect(vazia['edicao'], isNull);
    await chamar('POST', '/api/bazar/edicoes', token: coordenacao,
        json: {'nome': 'Bazar de Natal', 'inicio': '2026-12-05', 'fim': '2026-12-06', 'estado': 'aberta', 'horario': 'Sáb 8h às 18h'});
    final (_, item) = await chamar('POST', '/api/bazar/itens', token: coordenacao,
        json: {'nome': 'Bolsa de crochê', 'categoria': 'Artesanato', 'precoCentavos': 4500});
    final png = img.encodePng(img.Image(width: 40, height: 30));
    expect((await chamar('POST', '/api/bazar/itens/${item['id']}/foto', token: voluntario, bytes: png)).$1, 403);
    expect((await chamar('POST', '/api/bazar/itens/${item['id']}/foto', token: coordenacao, bytes: [1, 2, 3])).$1, 400);
    final (stFoto, foto) = await chamar('POST', '/api/bazar/itens/${item['id']}/foto', token: coordenacao, bytes: png);
    expect(stFoto, 200);
    // Sem destaque, a foto não é pública; no painel, sim.
    expect((await chamar('GET', '/bazar/foto/${foto['foto']}')).$1, 404);
    expect((await chamar('GET', '/api/bazar/fotos/${foto['foto']}', token: voluntario)).$1, 200);
    await chamar('PUT', '/api/bazar/itens/${item['id']}', token: coordenacao, json: {'destaque': true});
    final (_, publica) = await chamar('GET', '/api/public/bazar');
    expect(publica['edicao']['horario'], 'Sáb 8h às 18h');
    expect((publica['edicao']['destaques'] as List).single['foto'], '/bazar/foto/${foto['foto']}');
    expect((await chamar('GET', '/bazar/foto/${foto['foto']}')).$1, 200);
    expect((await chamar('GET', '/bazar/qr.png')).$1, 200);
    final (_, mural) = await chamar('GET', '/api/public/mural');
    expect((mural['slides'] as List).first, containsPair('titulo', 'Bazar de Natal'));
    expect((mural['slides'] as List).first, containsPair('imagem', '/bazar/qr.png'));
  });

  test('equipe: voluntário vê, coordenação monta; nomes vêm sem ficha de membro', () async {
    final (_, e) = await chamar('POST', '/api/bazar/edicoes', token: coordenacao, json: {'nome': 'Natal', 'inicio': '2026-12-05'});
    final turnos = {'turnos': [{'dia': '2026-12-05', 'inicio': '08:00', 'fim': '13:00', 'funcao': 'Caixa', 'pessoas': ['Rute']}]};
    expect((await chamar('PUT', '/api/bazar/edicoes/${e['id']}/turnos', token: voluntario, json: turnos)).$1, 403);
    expect((await chamar('PUT', '/api/bazar/edicoes/${e['id']}/turnos', token: coordenacao, json: turnos)).$1, 200);
    final (_, tudo) = await chamar('GET', '/api/bazar', token: voluntario);
    expect(((tudo['edicoes'] as List).single['turnos'] as List).single['pessoas'], ['Rute']);
    final (st, pessoas) = await chamar('GET', '/api/bazar/pessoas', token: voluntario);
    expect(st, 200);
    expect(pessoas, containsAll(['Rute', 'Marta']));
    expect(pessoas, isNot(contains('Joel'))); // perfil sem Bazar
  });

  test('resumo: voluntário vê estoque e equipe; dinheiro só para caixa e relatórios', () async {
    expect(permissaoDaRota('GET', 'api/bazar/resumo'), Permissao.bazar);
    await chamar('POST', '/api/bazar/edicoes', token: coordenacao, json: {'nome': 'Natal', 'inicio': '2026-12-05', 'estado': 'aberta'});
    final (stV, deVoluntario) = await chamar('GET', '/api/bazar/resumo', token: voluntario);
    expect((stV, deVoluntario['vendasHoje']), (200, null));
    expect(deVoluntario['edicao']['nome'], 'Natal');
    final (_, deCoordenacao) = await chamar('GET', '/api/bazar/resumo', token: coordenacao);
    expect(deCoordenacao['vendasHoje']['vendas'], 0);
    expect((await chamar('GET', '/api/bazar/resumo', token: casa)).$1, 403);
  });

  test('edições: só uma aberta', () async {
    final (_, natal) = await chamar('POST', '/api/bazar/edicoes', token: admin,
        json: {'nome': 'Bazar de Natal', 'inicio': '2026-12-05', 'fim': '2026-12-06', 'estado': 'aberta'});
    expect(natal['estado'], 'aberta');
    final (st, r) = await chamar('POST', '/api/bazar/edicoes', token: admin,
        json: {'nome': 'Outra', 'inicio': '2027-01-10', 'estado': 'aberta'});
    expect(st, 409);
    expect(r['erro'], contains('Bazar de Natal'));
  });

  test('venda só com valor é do voluntário; vale, caixa do Bazar e prestação são da coordenação', () async {
    await chamar('POST', '/api/bazar/edicoes', token: coordenacao, json: {'nome': 'Natal', 'inicio': '2026-12-05', 'estado': 'aberta'});
    final (_, caixa) = await chamar('POST', '/api/bazar/caixas', token: coordenacao, json: {'nome': 'Caixa 1', 'trocoCentavos': 5000});
    final (stVenda, venda) = await chamar('POST', '/api/bazar/vendas', token: voluntario,
        json: {'caixaId': caixa['id'], 'forma': 'dinheiro', 'avulsa': true, 'valorCentavos': 1200, 'descricao': 'Cabide'});
    expect(stVenda, 201);
    expect(venda['avulsa'], true);

    final valeCorpo = {'valorCentavos': 2000, 'categoria': 'gas', 'descricao': 'Gás', 'recebidoPor': 'Marcos'};
    expect((await chamar('POST', '/api/bazar/caixas/${caixa['id']}/vales', token: voluntario, json: valeCorpo)).$1, 403);
    final (stVale, vale) = await chamar('POST', '/api/bazar/caixas/${caixa['id']}/vales', token: coordenacao, json: valeCorpo);
    expect(stVale, 201);

    final foto = img.encodeJpg(img.Image(width: 4, height: 4));
    final (stFoto, comp) = await chamar('POST', '/api/bazar/caixas/${caixa['id']}/vales/${vale['id']}/comprovante',
        token: coordenacao, bytes: foto);
    expect(stFoto, 200);
    expect(comp['comprovante'], isA<String>());
    expect((await chamar('POST', '/api/bazar/caixas/${caixa['id']}/vales/nada/comprovante', token: coordenacao, bytes: foto)).$1, 410);

    expect((await chamar('GET', '/api/bazar/fundo', token: voluntario)).$1, 403);
    expect((await chamar('GET', '/api/bazar/fundo', token: coordenacao)).$1, 200);
    expect((await chamar('GET', '/api/bazar/relatorio/prestacao', token: voluntario)).$1, 403);
    final (stP, p) = await chamar('GET', '/api/bazar/relatorio/prestacao', token: coordenacao);
    expect(stP, 200);
    expect(p['valesCentavos'], 2000);
    expect(p['caixasAbertos'], ['Caixa 1']);
    final (stPdf, pdf) = await chamar('GET', '/api/bazar/relatorio/prestacao.pdf', token: coordenacao);
    expect(stPdf, 200);
    expect(String.fromCharCodes((pdf as List<int>).take(4)), '%PDF');
  });

  test('edição simplificada: coordenação cria já com caixa, lança totais, anula, fecha e passa para completa', () async {
    expect(permissaoDaRota('POST', 'api/bazar/caixas/x/lancamentos'), Permissao.bazarCaixa);
    expect(permissaoDaRota('POST', 'api/bazar/caixas/x/lancamentos/y/anular'), Permissao.bazarCaixa);
    expect(permissaoDaRota('POST', 'api/bazar/edicoes/x/completa'), Permissao.bazarGerenciar);
    final corpo = {'nome': 'Páscoa', 'inicio': '2026-12-01', 'fim': '2026-12-31', 'modo': 'simples', 'trocoCentavos': 5000};
    expect((await chamar('POST', '/api/bazar/edicoes', token: voluntario, json: corpo)).$1, 403);
    final (st, e) = await chamar('POST', '/api/bazar/edicoes', token: coordenacao, json: corpo);
    expect(st, 201);
    expect(e['modo'], 'simples');
    expect(e['estado'], 'aberta');
    final (_, lista) = await chamar('GET', '/api/bazar', token: coordenacao);
    final caixa = (lista['caixas'] as List).single as Map;
    expect(caixa['trocoCentavos'], 5000);
    final rota = '/api/bazar/caixas/${caixa['id']}/lancamentos';
    final totais = {'dia': '2026-12-02', 'dinheiro': 10000, 'pix': 2500};
    expect((await chamar('POST', rota, token: voluntario, json: totais)).$1, 403);
    final (st2, l) = await chamar('POST', rota, token: coordenacao, json: totais);
    expect(st2, 201);
    expect(l['totalCentavos'], 12500);
    final (st3, erro) = await chamar('POST', rota, token: coordenacao, json: {'dia': '2026-12-02'});
    expect(st3, 400);
    expect('${erro['erro']}', contains('pelo menos um valor'));
    final (_, detalhe) = await chamar('GET', '/api/bazar/caixas/${caixa['id']}', token: coordenacao);
    expect((detalhe['lancamentos'] as List).single['id'], l['id']);
    expect((await chamar('POST', '$rota/${l['id']}/anular', token: coordenacao, json: {'motivo': 'errado'})).$1, 200);
    expect((await chamar('PUT', '/api/bazar/edicoes/${e['id']}', token: coordenacao, json: {'estado': 'encerrada'})).$1, 409);
    expect((await chamar('POST', '/api/bazar/edicoes/${e['id']}/completa', token: voluntario)).$1, 403);
    expect((await chamar('POST', '/api/bazar/edicoes/${e['id']}/completa', token: coordenacao)).$2['modo'], 'completo');
    expect((await chamar('POST', '/api/bazar/edicoes/${e['id']}/completa', token: coordenacao)).$1, 409);

    // Anular totais e passar para completa ficam na auditoria (quem, o quê e por quê).
    final (_, trilha) = await chamar('GET', '/api/auditoria?tipo=bazar', token: admin);
    final eventos = [for (final ev in trilha as List) ev as Map];
    final anulado = eventos.singleWhere((ev) => ev['acao'] == 'lancamento-anulado');
    expect(anulado['detalhe'], allOf(contains('Motivo: errado'), contains('R\$ ')));
    expect(eventos.where((ev) => ev['acao'] == 'edicao-completa'), hasLength(1));
    // A tela pede uma página por vez, com o total para montar os botões.
    final (_, pagina) = await chamar('GET', '/api/auditoria?pagina=1&porPagina=5&tipo=bazar&q=motivo', token: admin);
    expect(pagina['total'], 1);
    expect(pagina['porPagina'], 5);
    expect((pagina['eventos'] as List).single['acao'], 'lancamento-anulado');
    expect((await chamar('GET', '/api/auditoria?pagina=1', token: coordenacao)).$1, 403);
  });

  test('só a Administração exclui edição do Bazar, com o nome como confirmação', () async {
    final (_, e) = await chamar('POST', '/api/bazar/edicoes', token: coordenacao, json: {'nome': 'Teste', 'inicio': '2026-12-05'});
    expect((await chamar('POST', '/api/bazar/edicoes/${e['id']}/excluir', token: coordenacao, json: {'confirmacao': 'Teste'})).$1, 403);
    expect((await chamar('POST', '/api/bazar/edicoes/${e['id']}/excluir', token: admin, json: {'confirmacao': 'Outro'})).$1, 400);
    final (st, r) = await chamar('POST', '/api/bazar/edicoes/${e['id']}/excluir', token: admin, json: {'confirmacao': 'Teste'});
    expect(st, 200, reason: '$r');
    expect(r['vendas'], 0);
    expect(r.containsKey('comprovantes'), isFalse);
  });
}
