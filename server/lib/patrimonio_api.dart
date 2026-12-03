import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'anexos_casa.dart';
import 'auth.dart';
import 'cartazes.dart';
import 'casa_patrimonio.dart';
import 'gestao_casa.dart';
import 'patrimonio.dart';
import 'patrimonio_pdf.dart';
import 'store.dart';

/// API privada: a sessão identifica o usuário e o domínio autoriza cada recurso.
class PatrimonioApi {
  PatrimonioApi(
      {required this.patrimonio,
      required this.pronto,
      required this.store,
      required this.auth,
      required this.urlBase,
      required this.igreja,
      this.logo,
      CasaPatrimonio? casa,
      DateTime Function()? agora})
      : _agora = agora ?? DateTime.now,
        casa = casa ?? CasaPatrimonio(casa: GestaoCasa(store), patrimonio: patrimonio),
        fotos = AnexosCasa(store.pasta, subpasta: 'patrimonio-fotos');

  final Patrimonio patrimonio;
  final Future<void> pronto;
  final Store store;
  final Auth auth;
  final String Function() urlBase;
  final String Function() igreja;
  final Uint8List? Function()? logo;
  final DateTime Function() _agora;
  final AnexosCasa fotos;
  final CasaPatrimonio casa;

  Handler get handler => (Router()
        ..get(
            '/',
            (Request r) => _executar(
                r,
                (c) => patrimonio.listar(c,
                    ministerioId: r.url.queryParameters['ministerioId'])))
        ..get('/contexto', (Request r) => _executar(r, patrimonio.contexto))
        ..get(
            '/pessoas',
            (Request r) => _executar(r, (c) {
                  _exigirAcesso(c);
                  return [
                    for (final m in store.listar('membros'))
                      {'id': m['id'], 'nome': m['nome']}
                  ];
                }))
        ..get(
            '/ministerios',
            (Request r) => _executar(r, (c) {
                  _exigirAcesso(c);
                  return [
                    {'id': 'igreja', 'nome': 'Igreja / Uso geral'},
                    for (final m in store.listar('ministerios'))
                      {'id': m['id'], 'nome': m['nome']}
                  ];
                }))
        ..get(
            '/usuarios',
            (Request r) => _executar(r, (c) {
                  _exigirGlobal(c);
                  return [
                    for (final u in auth.usuarios?.lista ?? const [])
                      if (u.ativo)
                        {'id': u.id, 'nome': u.nome, 'login': u.login}
                  ];
                }))
        ..get('/acessos', (Request r) => _executar(r, patrimonio.listarAcessos))
        ..put(
            '/acessos',
            (Request r) => _executar(r, (c) async {
                  _exigirGlobal(c);
                  final corpo = await _corpo(r);
                  if (!(auth.usuarios?.lista
                          .any((u) => u.id == corpo['usuarioId'] && u.ativo) ??
                      false)) {
                    throw const FormatException('Selecione um usuário ativo.');
                  }
                  return patrimonio.definirAcesso(c, corpo);
                }))
        ..delete(
            '/acessos/<usuario>/<ministerio>',
            (Request r, String usuario, String ministerio) =>
                _executar(r, (c) async {
                  await patrimonio.removerAcesso(c, usuario, ministerio);
                  return {'ok': true};
                }))
        ..get(
            '/etiquetas.pdf',
            (Request r) => _executar(r, (c) async {
                  final ids = (r.url.queryParameters['ids'] ?? '')
                      .split(',')
                      .where((x) => x.isNotEmpty)
                      .toSet();
                  if (ids.isEmpty || ids.length > 500)
                    throw const FormatException(
                        'Selecione de 1 a 500 equipamentos.');
                  final bens = [for (final id in ids) patrimonio.obter(c, id)];
                  return _arquivo(
                      await gerarEtiquetasPatrimonio(bens,
                          urlBase: urlBase(), igreja: igreja()),
                      'application/pdf',
                      'patrimonio-etiquetas.pdf');
                }))
        ..get(
            '/relatorio.csv',
            (Request r) => _executar(
                r,
                (c) => _arquivo(patrimonioCsv(_bensRelatorio(c, r)),
                    'text/csv; charset=utf-8', 'patrimonio.csv')))
        ..get(
            '/relatorio.pdf',
            (Request r) => _executar(
                r,
                (c) async => _arquivo(
                    await gerarRelatorioPatrimonio(_bensRelatorio(c, r),
                        igreja: igreja(),
                        logo: logo?.call(),
                        emissao: _agora(),
                        filtros: _filtrosRelatorio(r)),
                    'application/pdf',
                    'patrimonio.pdf')))
        ..get(
            '/bens/<id>',
            (Request r, String id) =>
                _executar(r, (c) => patrimonio.obter(c, id)))
        ..get('/bens/<id>/tarefas-casa', (Request r, String id) =>
            _executar(r, (c) => casa.tarefas(c, id)))
        ..post('/bens/<id>/tarefas-casa', (Request r, String id) =>
            _executar(r, (c) async => casa.solicitar(c, id, await _corpo(r)), status: 201))
        ..post(
            '/bens/lote',
            (Request r) => _executar(
                r, (c) async => patrimonio.criarVarios(c, await _corpo(r)),
                status: 201))
        ..post(
            '/bens',
            (Request r) => _executar(
                r, (c) async => patrimonio.criarBem(c, await _corpo(r)),
                status: 201))
        ..put(
            '/bens/<id>',
            (Request r, String id) => _executar(
                r, (c) async => patrimonio.editarBem(c, id, await _corpo(r))))
        ..post(
            '/bens/<id>/movimentar',
            (Request r, String id) => _executar(
                r, (c) async => patrimonio.movimentar(c, id, await _corpo(r))))
        ..post(
            '/bens/<id>/manutencao',
            (Request r, String id) => _executar(
                r,
                (c) async =>
                    patrimonio.iniciarManutencao(c, id, await _corpo(r))))
        ..post(
            '/bens/<id>/manutencao/concluir',
            (Request r, String id) => _executar(
                r,
                (c) async =>
                    patrimonio.concluirManutencao(c, id, await _corpo(r))))
        ..post(
            '/bens/<id>/baixa',
            (Request r, String id) => _executar(
                r, (c) async => patrimonio.baixar(c, id, await _corpo(r))))
        ..get(
            '/bens/<id>/foto',
            (Request r, String id) => _executar(r, (c) async {
                  final bem = patrimonio.obter(c, id);
                  final f = fotos.arquivo(bem['foto'] as String? ?? '');
                  if (f == null || !await f.exists())
                    return _erro(410, 'Foto não encontrada.');
                  return Response.ok(f.openRead(), headers: {
                    'content-type': 'image/jpeg',
                    'cache-control': 'private, no-store'
                  });
                }))
        ..post(
            '/bens/<id>/foto',
            (Request r, String id) => _executar(r, (c) async {
                  final inicial = patrimonio.obter(c, id);
                  if (!patrimonio.podeGerir(
                      c, inicial['ministerioId'] as String))
                    throw AcessoPatrimonioNegado();
                  // Não ocupar a fila durante a leitura da rede. Reautorizar na vez da fila.
                  final bytes = await _bytes(r, AnexosCasa.tamanhoMaximo);
                  if (Cartazes.tipoImagem(bytes) == null)
                    throw const FormatException('Envie uma foto JPG ou PNG.');
                  return store.serializarPatrimonio(() async {
                    final bem = patrimonio.obter(c, id);
                    if (!patrimonio.podeGerir(c, bem['ministerioId'] as String))
                      throw AcessoPatrimonioNegado();
                    final nome = await fotos.salvar(bytes);
                    final Map<String, dynamic> salvo;
                    try {
                      salvo = await patrimonio.definirFoto(c, id, nome);
                    } catch (_) {
                      await fotos.excluir(nome);
                      rethrow;
                    }
                    // Após o commit, nunca apagar a foto referenciada se a limpeza falhar.
                    if (bem['foto'] case final String anterior)
                      await fotos.excluir(anterior);
                    return salvo;
                  });
                }))
        ..delete(
            '/bens/<id>/foto',
            (Request r, String id) => _executar(
                r,
                (c) => store.serializarPatrimonio(() async {
                      final bem = patrimonio.obter(c, id);
                      if (!patrimonio.podeGerir(
                          c, bem['ministerioId'] as String))
                        throw AcessoPatrimonioNegado();
                      final salvo = await patrimonio.definirFoto(c, id, null);
                      if (bem['foto'] case final String anterior)
                        await fotos.excluir(anterior);
                      return salvo;
                    })))
        ..post(
            '/emprestimos',
            (Request r) => _executar(
                r, (c) async => patrimonio.emprestar(c, await _corpo(r)),
                status: 201))
        ..post(
            '/emprestimos/<id>/prorrogar',
            (Request r, String id) => _executar(
                r, (c) async => patrimonio.prorrogar(c, id, await _corpo(r))))
        ..get(
            '/emprestimos/<id>/lembrete',
            (Request r, String id) =>
                _executar(r, (c) => patrimonio.lembrete(c, id)))
        ..get(
            '/conferencias/<id>/relatorio.pdf',
            (Request r, String id) => _executar(
                r,
                (c) async => _arquivo(
                    await gerarConferenciaPatrimonio(
                        patrimonio.obterConferencia(c, id),
                        igreja: igreja(),
                        logo: logo?.call(),
                        emissao: _agora()),
                    'application/pdf',
                    'conferencia.pdf')))
        ..post(
            '/emprestimos/<id>/devolver',
            (Request r, String id) => _executar(
                r, (c) async => patrimonio.devolver(c, id, await _corpo(r))))
        ..post(
            '/conferencias',
            (Request r) => _executar(
                r, (c) async => patrimonio.criarConferencia(c, await _corpo(r)),
                status: 201))
        ..post(
            '/conferencias/<id>/itens',
            (Request r, String id) => _executar(
                r, (c) async => patrimonio.conferir(c, id, await _corpo(r))))
        ..post(
            '/conferencias/<id>/concluir',
            (Request r, String id) =>
                _executar(r, (c) => patrimonio.concluirConferencia(c, id))))
      .call;

  List<Map<String, dynamic>> _bensRelatorio(Conta conta, Request r) {
    // Autorizar o escopo antes de aplicar busca/categoria/situação.
    final bens = (patrimonio.listar(conta,
                ministerioId: r.url.queryParameters['ministerioId'])['bens']
            as List)
        .cast<Map<String, dynamic>>();
    final busca = (r.url.queryParameters['busca'] ?? '').trim().toLowerCase();
    final categoria = r.url.queryParameters['categoria'] ?? '';
    final situacao = r.url.queryParameters['situacao'] ?? '';
    if (situacao.isNotEmpty &&
        !{
          'todos',
          'naoBaixados',
          'disponivel',
          'emUso',
          'emprestado',
          'manutencao',
          'baixado'
        }.contains(situacao)) {
      throw const FormatException('Situação de patrimônio inválida.');
    }
    return [
      for (final b in bens)
        if ((situacao.isEmpty ||
                situacao == 'todos' ||
                (situacao == 'naoBaixados'
                    ? b['estado'] != 'baixado'
                    : b['estado'] == situacao)) &&
            (categoria.isEmpty || b['categoria'] == categoria) &&
            (busca.isEmpty ||
                '${b['codigo']} ${b['nome']} ${b['categoria']} ${b['localAtual']} ${b['serie'] ?? ''} ${(b['codigosAntigos'] as List?)?.join(' ') ?? ''}'
                    .toLowerCase()
                    .contains(busca)))
          {
            ...b,
            'ministerioNome': b['ministerioId'] == 'igreja'
                ? 'Igreja / Uso geral'
                : store.buscar(
                        'ministerios', b['ministerioId'] as String)?['nome'] ??
                    b['ministerioId']
          },
    ];
  }

  String _filtrosRelatorio(Request r) {
    final qs = r.url.queryParameters;
    final id = qs['ministerioId'];
    const estados = {
      'disponivel': 'Disponível',
      'emUso': 'Em uso',
      'emprestado': 'Emprestado',
      'manutencao': 'Em manutenção',
      'baixado': 'Baixado',
      'naoBaixados': 'Não baixados'
    };
    return [
      id == null || id.isEmpty
          ? 'Todas as áreas autorizadas'
          : 'Ministério: ${id == 'igreja' ? 'Igreja / Uso geral' : store.buscar('ministerios', id)?['nome'] ?? id}',
      'Situação: ${estados[qs['situacao']] ?? 'Todas'}',
      if ((qs['categoria'] ?? '').isNotEmpty) 'Categoria: ${qs['categoria']}',
      if ((qs['busca'] ?? '').trim().isNotEmpty)
        'Busca: ${qs['busca']!.trim()}',
    ].join(' · ');
  }

  void _exigirAcesso(Conta c) {
    if (!patrimonio.temAcesso(c)) throw AcessoPatrimonioNegado();
  }

  void _exigirGlobal(Conta c) {
    if (!patrimonio.global(c)) throw AcessoPatrimonioNegado();
  }

  Future<Response> _executar(Request r, FutureOr<Object?> Function(Conta) acao,
      {int status = 200}) async {
    try {
      await pronto;
      final conta = Auth.contaDa(r);
      if (conta == null) return _erro(401, 'Entre para acessar o patrimônio.');
      final resultado = await acao(conta);
      return resultado is Response
          ? resultado
          : Response(status,
              body: jsonEncode(resultado ?? {'ok': true}),
              headers: {
                  'content-type': 'application/json; charset=utf-8',
                  'cache-control': 'no-store'
                });
    } on AcessoPatrimonioNegado {
      return _erro(403,
          'Você não tem acesso a esta ação ou ao patrimônio deste ministério.');
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on ArgumentError {
      return _erro(410, 'Registro de patrimônio não encontrado.');
    }
  }

  static Response _erro(int status, String mensagem) =>
      Response(status, body: jsonEncode({'erro': mensagem}), headers: {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': 'no-store'
      });
  static Response _arquivo(Object bytes, String tipo, String nome) =>
      Response.ok(bytes, headers: {
        'content-type': tipo,
        'content-disposition': 'attachment; filename="$nome"',
        'cache-control': 'private, no-store'
      });
  static Future<Uint8List> _bytes(Request r, int limite) async {
    final bytes = BytesBuilder(copy: false);
    await for (final parte in r.read()) {
      if (bytes.length + parte.length > limite)
        throw const FormatException('Arquivo maior que o limite permitido.');
      bytes.add(parte);
    }
    return bytes.takeBytes();
  }

  static Future<Map<String, dynamic>> _corpo(Request r) async {
    final j = jsonDecode(utf8.decode(await _bytes(r, 256 * 1024)));
    if (j is! Map<String, dynamic>)
      throw const FormatException('Envie um objeto JSON.');
    return j;
  }
}
