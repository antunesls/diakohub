import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'auth.dart';
import 'mensagem_acesso.dart' show whatsappDoMembro;
import 'permissoes.dart';
import 'store.dart';

class AcessoPatrimonioNegado implements Exception {
  const AcessoPatrimonioNegado(
      [this.mensagem = 'Sem permissão para este patrimônio.']);
  final String mensagem;
  @override
  String toString() => mensagem;
}

/// Patrimônio independente do Bazar. A API deve aguardar [carregar] antes de servir
/// requisições e manter uma instância por Store. Todas as mutações usam a mesma fila,
/// compartilhada com a exclusão de ministérios; autorização é reavaliada na vez da fila.
///
/// Retornos são cópias JSON profundas. Mutações de bem/foto retornam a ficha completa;
/// empréstimo/devolução retornam o agregado {id, ministerioId, destinoTipo, destinoId,
/// responsavelId, responsavelNome, previsaoDevolucao, bemIds, itens, estado, atrasado,
/// criadoEm, autorId, autorNome, observacao}. Cada item contém bemId/codigo/nome e os
/// dados permanentes do empréstimo, inclusive devolvidoEm/conservacaoDevolucao.
/// Conferências retornam {id, ministerioId, local, estado, itens, historico, ...datas}.
/// Bens aceitam codigosAntigos: etiquetas físicas antigas (plaqueta, código GS1)
/// que também localizam o item e são únicas entre todos os bens.
/// Acessos retornam {usuarioId, ministerioId, nivel}; não integram Store.colecoes.
class Patrimonio {
  Patrimonio(this.store, {DateTime Function()? agora})
      : _agora = agora ?? DateTime.now;

  final Store store;
  final DateTime Function() _agora;
  static const colBens = 'patrimonioBens';
  static const colConferencias = 'patrimonioConferencias';
  static const arquivoAcessos = 'patrimonio-acessos.json';
  List<Map<String, dynamic>> _acessos = [];
  bool _carregado = false;

  String get _caminhoAcessos => p.join(store.pasta, arquivoAcessos);

  /// Carregamento explícito e idempotente. Não reimporta privilégios de backup.
  Future<void> carregar() => store.serializarPatrimonio(() async {
        if (_carregado) return;
        final arquivo = File(_caminhoAcessos);
        final Object? json = await arquivo.exists()
            ? jsonDecode(await arquivo.readAsString())
            : <dynamic>[];
        if (json is! List)
          throw const FormatException(
              'Arquivo de acessos patrimoniais inválido.');
        final lista = <Map<String, dynamic>>[];
        final chaves = <String>{};
        for (final item in json) {
          if (item is! Map)
            throw const FormatException('Acesso patrimonial inválido.');
          final usuario =
              _texto(item['usuarioId'], 'Usuário', max: 120, obrigatorio: true);
          final ministerio = _texto(item['ministerioId'], 'Ministério',
              max: 120, obrigatorio: true);
          final nivel =
              _opcao(item['nivel'], 'Nível', const {'gestao', 'consulta'});
          if (!chaves.add('$usuario\u0000$ministerio'))
            throw const FormatException('Acesso patrimonial duplicado.');
          lista.add({
            'usuarioId': usuario,
            'ministerioId': ministerio,
            'nivel': nivel
          });
        }
        _acessos = lista;
        _carregado = true;
      });

  bool global(Conta conta) {
    final permissao = Permissao.porNome('patrimonioGeral');
    return conta.ehPrincipal || (permissao != null && conta.pode(permissao));
  }

  String? _nivel(Conta conta, String id) {
    if (!_carregado || !_existeMinisterio(id)) return null;
    if (global(conta)) return 'gestao';
    return _acessos
        .where((a) => a['usuarioId'] == conta.id && a['ministerioId'] == id)
        .firstOrNull?['nivel'] as String?;
  }

  bool temAcesso(Conta conta) =>
      _carregado &&
      (global(conta) ||
          _acessos.any((a) =>
              a['usuarioId'] == conta.id &&
              _existeMinisterio(a['ministerioId'] as String)));

  bool podeGerir(Conta conta, String ministerioId) =>
      _nivel(conta, ministerioId) == 'gestao';

  void _autorizar(Conta conta, String id, {bool gerir = false}) {
    final nivel = _nivel(conta, id);
    if (nivel == null || (gerir && nivel != 'gestao'))
      throw const AcessoPatrimonioNegado();
  }

  void _global(Conta conta) {
    if (!_carregado || !global(conta))
      throw const AcessoPatrimonioNegado(
          'Só a gestão global pode administrar acessos patrimoniais.');
  }

  bool _existeMinisterio(String id) =>
      id == 'igreja' || store.buscar('ministerios', id) != null;
  String _nomeMinisterio(String id) => id == 'igreja'
      ? 'Igreja / Uso geral'
      : store.buscar('ministerios', id)?['nome'] as String? ?? id;
  String _ministerio(Object? valor) {
    final id = _texto(valor, 'Ministério', max: 120, obrigatorio: true);
    if (!_existeMinisterio(id))
      throw const FormatException('Ministério não encontrado.');
    return id;
  }

  String? _membro(Object? valor, {bool obrigatorio = false}) {
    if (valor == null && !obrigatorio) return null;
    final id = _texto(valor, 'Responsável/membro', max: 120, obrigatorio: true);
    if (store.buscar('membros', id) == null)
      throw const FormatException('Membro não encontrado.');
    return id;
  }

  /// {global, escopos:[{id,nome,nivel}]}. Sem concessões: escopos vazios.
  Map<String, dynamic> contexto(Conta conta) => {
        'global': _carregado && global(conta),
        'escopos': [
          for (final id in [
            'igreja',
            ...store.listar('ministerios').map((m) => m['id'] as String)
          ])
            if (_nivel(conta, id) case final String nivel)
              {'id': id, 'nome': _nomeMinisterio(id), 'nivel': nivel},
        ],
      };

  /// {bens, recebidos, emprestimos, conferencias}. O filtro é escopo do leitor:
  /// bens/empréstimos enviados/conferências por dono e recebidos por destinatário.
  /// Recebidos nunca contêm a ficha ou o agregado privado do empréstimo.
  Map<String, dynamic> listar(Conta conta, {String? ministerioId}) {
    if (!temAcesso(conta)) throw const AcessoPatrimonioNegado();
    if (ministerioId != null) _autorizar(conta, ministerioId);
    bool visivel(String id) =>
        _nivel(conta, id) != null &&
        (ministerioId == null || ministerioId == id);
    final bens = store
        .listar(colBens)
        .where((b) => visivel(b['ministerioId'] as String))
        .toList();
    final recebidos = <Map<String, dynamic>>[];
    for (final b in store.listar(colBens)) {
      final e = _emprestimoAtual(b);
      if (e == null ||
          e['destinoTipo'] != 'ministerio' ||
          !visivel(e['destinoId'] as String)) continue;
      recebidos.add({
        for (final chave in [
          'id',
          'codigo',
          'nome',
          'categoria',
          'conservacao',
          'localAtual',
          'origem',
          'ministerioId'
        ])
          chave: b[chave],
        'ministerioNome': _nomeMinisterio(b['ministerioId'] as String),
        'destinoId': e['destinoId'],
        'destinoNome': _nomeMinisterio(e['destinoId'] as String),
        'atrasado': (e['previsaoDevolucao'] as String).compareTo(_hoje()) < 0,
        'previsaoDevolucao': e['previsaoDevolucao'],
        'responsavelId': e['responsavelId'],
        'responsavelNome': e['responsavelNome'],
      });
    }
    final ativos = bens.where((b) => b['estado'] != 'baixado');
    String? texto(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    int ordem(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    return _copia({
      'bens': bens,
      // Sugestões para os formulários: evita "Sala de som" e "sala do som".
      'locais': {
        for (final b in ativos) ...[
          if (texto(b['localHabitual']) case final String l) l,
          if (b['estado'] != 'emprestado')
            if (texto(b['localAtual']) case final String l) l,
        ],
      }.toList()
        ..sort(ordem),
      'categorias': {
        for (final b in ativos)
          if (texto(b['categoria']) case final String c) c
      }.toList()
        ..sort(ordem),
      'recebidos': recebidos,
      'emprestimos': _emprestimos(bens),
      'conferencias': store
          .listar(colConferencias)
          .where((c) => visivel(c['ministerioId'] as String))
          .toList(),
    });
  }

  Map<String, dynamic> _bem(String id) {
    final b = store.buscar(colBens, id);
    if (b == null) throw ArgumentError('Bem não encontrado.');
    return b;
  }

  Map<String, dynamic> obter(Conta conta, String id) {
    final b = _bem(id);
    _autorizar(conta, b['ministerioId'] as String);
    return _copia(b);
  }

  Future<T> _serializar<T>(Future<T> Function() operacao) =>
      store.serializarPatrimonio(operacao);
  String _instante() => _agora().toIso8601String();
  Map<String, dynamic> _evento(
          Conta conta, String acao, Map<String, dynamic> detalhes) =>
      {
        'data': _instante(),
        'autorId': conta.id,
        'autorNome': conta.nome,
        'acao': acao,
        'detalhes': _copia(detalhes),
      };

  Map<String, dynamic> _alterado(Map<String, dynamic> atual, Conta conta,
          String acao, Map<String, dynamic> mudancas,
          {Map<String, dynamic>? detalhes}) =>
      {
        ...atual,
        ...mudancas,
        'atualizadoEm': _instante(),
        'historico': [
          ...atual['historico'] as List,
          _evento(conta, acao, detalhes ?? mudancas)
        ],
      };

  Future<Map<String, dynamic>> _salvarBem(Map<String, dynamic> b) async {
    await store.salvar(colBens, b);
    return _copia(b);
  }

  Future<Map<String, dynamic>> criarBem(
          Conta conta, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final dono = _ministerio(corpo['ministerioId']);
        _autorizar(conta, dono, gerir: true);
        final campos = _camposBem(corpo, criando: true);
        _exigirEtiquetasLivres(
            (campos['codigosAntigos'] as List).cast<String>(),
            _etiquetasEmUso());
        var numero = 0;
        for (final b in store.listar(colBens)) {
          final codigo = b['codigo'];
          if (codigo is String && RegExp(r'^PAT-\d+$').hasMatch(codigo)) {
            final n = int.parse(codigo.substring(4));
            if (n > numero) numero = n;
          }
        }
        final b = <String, dynamic>{
          ...campos,
          'id': novoId(),
          'ministerioId': dono,
          'codigo': 'PAT-${(numero + 1).toString().padLeft(4, '0')}',
          'estado': campos['localAtual'] == campos['localHabitual']
              ? 'disponivel'
              : 'emUso',
          'criadoEm': _instante(),
          'atualizadoEm': _instante(),
          'emprestimos': <dynamic>[],
          'historico': [_evento(conta, 'criacao', campos)],
        };
        return _salvarBem(b);
      });

  Future<Map<String, dynamic>> editarBem(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final atual = _bemGerivel(conta, id);
        if (corpo.containsKey('ministerioId') &&
            corpo['ministerioId'] != atual['ministerioId']) {
          throw const FormatException(
              'Não é permitido transferir o proprietário do bem.');
        }
        final campos = _camposBem(corpo);
        if (campos['codigosAntigos'] case final List codigos) {
          _exigirEtiquetasLivres(
              codigos.cast<String>(), _etiquetasEmUso(ignorarId: id));
        }
        if (atual['estado'] == 'emprestado' ||
            atual['estado'] == 'manutencao') {
          if (campos.containsKey('localAtual') ||
              campos.containsKey('responsavelId') ||
              campos.containsKey('conservacao')) {
            throw const FormatException(
                'Use o retorno ou a conclusão da manutenção para alterar a situação do bem.');
          }
        }
        if (atual['estado'] == 'disponivel' || atual['estado'] == 'emUso') {
          final local = campos['localAtual'] ?? atual['localAtual'];
          final habitual = campos['localHabitual'] ?? atual['localHabitual'];
          campos['estado'] = local == habitual ? 'disponivel' : 'emUso';
        }
        return _salvarBem(_alterado(atual, conta, 'edicao', campos));
      });

  Map<String, dynamic> _camposBem(Map<String, dynamic> corpo,
      {bool criando = false}) {
    final campos = <String, dynamic>{};
    for (final campo in [
      'nome',
      'categoria',
      'serie',
      'localHabitual',
      'localAtual',
      'observacao'
    ]) {
      if (!criando && !corpo.containsKey(campo)) continue;
      final max = switch (campo) {
        'nome' => 160,
        'categoria' => 80,
        'observacao' => 2000,
        _ => 200
      };
      campos[campo] = _texto(corpo[campo], campo,
          max: max, obrigatorio: campo == 'nome' || campo == 'categoria');
    }
    if (criando && !corpo.containsKey('localAtual'))
      campos['localAtual'] = campos['localHabitual'];
    if (criando || corpo.containsKey('origem'))
      campos['origem'] =
          _opcao(corpo['origem'], 'Origem', const {'compra', 'doacao'});
    if (criando || corpo.containsKey('conservacao')) {
      campos['conservacao'] = _opcao(
          criando ? corpo['conservacao'] ?? 'bom' : corpo['conservacao'],
          'Conservação',
          const {'bom', 'regular', 'reparo'});
    }
    if (criando || corpo.containsKey('quantidade'))
      campos['quantidade'] = _quantidade(corpo['quantidade']);
    if (criando || corpo.containsKey('valorCentavos'))
      campos['valorCentavos'] = _dinheiro(corpo['valorCentavos']);
    if (criando || corpo.containsKey('dataAquisicao'))
      campos['dataAquisicao'] = _data(corpo['dataAquisicao']);
    if (criando || corpo.containsKey('responsavelId'))
      campos['responsavelId'] = _membro(corpo['responsavelId']);
    // Etiquetas físicas antigas (plaqueta do patrimônio, código GS1 do
    // fabricante): continuam localizando o bem sem trocar o PAT gerado.
    if (criando || corpo.containsKey('codigosAntigos'))
      campos['codigosAntigos'] = _codigosAntigos(corpo['codigosAntigos']);
    // Não aceitar referências arbitrárias pelo JSON de cadastro: mesmo um nome
    // sintaticamente seguro pode apontar para uma foto privada de outro bem.
    // Apenas o endpoint de upload, que salva o conteúdo, chama definirFoto.
    if (corpo['foto'] != null) {
      throw const FormatException(
          'Use o envio de foto do bem para definir uma imagem.');
    }
    if (criando) campos['foto'] = null;
    return campos;
  }

  /// Mapa chave normalizada → bem que já usa a etiqueta. [ignorarId] mantém as
  /// etiquetas do próprio bem numa edição.
  Map<String, Map<String, dynamic>> _etiquetasEmUso({String? ignorarId}) {
    final mapa = <String, Map<String, dynamic>>{};
    for (final b in store.listar(colBens)) {
      if (b['id'] == ignorarId) continue;
      for (final c in ((b['codigosAntigos'] as List?) ?? const [])) {
        if (c is String) mapa[_normalizarCodigo(c)] = b;
      }
    }
    return mapa;
  }

  void _exigirEtiquetasLivres(
      List<String> codigos, Map<String, Map<String, dynamic>> emUso) {
    for (final codigo in codigos) {
      final dono = emUso[_normalizarCodigo(codigo)];
      if (dono == null) continue;
      final onde = dono['id'] == null
          ? 'outro item desta mesma importação'
          : '${dono['codigo']} (${dono['nome']})';
      throw FormatException('A etiqueta "$codigo" já está vinculada a $onde.');
    }
  }

  Future<Map<String, dynamic>> definirFoto(
          Conta conta, String id, String? nome) =>
      _serializar(() async {
        final atual = _bemGerivel(conta, id);
        return _salvarBem(
            _alterado(atual, conta, 'foto', {'foto': _foto(nome)}));
      });

  Map<String, dynamic> _bemGerivel(Conta conta, String id) {
    final b = _bem(id);
    _autorizar(conta, b['ministerioId'] as String, gerir: true);
    if (b['estado'] == 'baixado')
      throw const FormatException('Bem baixado não pode ser alterado.');
    return b;
  }

  void _livre(Map<String, dynamic> b) {
    if (b['estado'] != 'disponivel' && b['estado'] != 'emUso') {
      throw const FormatException(
          'Bem deve estar disponível ou em uso para esta operação.');
    }
  }

  List<String> _ids(Object? valor) {
    if (valor is! List || valor.isEmpty || valor.length > 500)
      throw const FormatException('Informe de 1 a 500 bens.');
    final ids = [
      for (final id in valor) _texto(id, 'Bem', max: 120, obrigatorio: true)
    ];
    if (ids.toSet().length != ids.length)
      throw const FormatException('Há bens repetidos na operação.');
    return ids;
  }

  Future<Map<String, dynamic>> emprestar(
          Conta conta, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final ids = _ids(corpo['bemIds']);
        final bens = [for (final id in ids) _bemGerivel(conta, id)];
        final dono = bens.first['ministerioId'] as String;
        if (bens.any((b) => b['ministerioId'] != dono))
          throw const FormatException(
              'Os bens devem ter o mesmo proprietário.');
        for (final b in bens) {
          _livre(b);
        }
        final tipo = _opcao(
            corpo['destinoTipo'], 'Destino', const {'membro', 'ministerio'});
        final destino = tipo == 'ministerio'
            ? _ministerio(corpo['destinoId'])
            : _membro(corpo['destinoId'], obrigatorio: true)!;
        if (tipo == 'ministerio' && destino == dono)
          throw const FormatException(
              'Para uso no próprio ministério, registre uma movimentação.');
        final responsavel = _membro(
            corpo['responsavelId'] ?? (tipo == 'membro' ? destino : null),
            obrigatorio: true)!;
        final prazo = _data(corpo['previsaoDevolucao'], obrigatorio: true)!;
        if (prazo.compareTo(_hoje()) < 0)
          throw const FormatException(
              'A previsão de devolução não pode estar no passado.');
        final local = tipo == 'ministerio'
            ? _nomeMinisterio(destino)
            : store.buscar('membros', destino)!['nome'];
        final emprestimo = <String, dynamic>{
          'id': novoId(),
          'ministerioId': dono,
          'destinoTipo': tipo,
          'destinoId': destino,
          'destinoNome': local,
          'responsavelId': responsavel,
          'responsavelNome': store.buscar('membros', responsavel)!['nome'],
          'previsaoDevolucao': prazo,
          'criadoEm': _instante(),
          'autorId': conta.id,
          'autorNome': conta.nome,
          'observacao': _texto(corpo['observacao'], 'Observação', max: 2000),
          'devolvidoEm': null,
          'conservacaoDevolucao': null,
        };
        final alterados = [
          for (final b in bens)
            _alterado(
                b,
                conta,
                'emprestimo',
                {
                  'estado': 'emprestado',
                  'localAtual': local,
                  'responsavelId': responsavel,
                  'emprestimos': [
                    ...b['emprestimos'] as List,
                    {...emprestimo, 'responsavelAnteriorId': b['responsavelId']}
                  ],
                },
                detalhes: emprestimo)
        ];
        await store.salvarVarios(colBens, alterados);
        return _copia(_emprestimos(alterados)
            .firstWhere((e) => e['id'] == emprestimo['id']));
      });

  Map<String, dynamic>? _emprestimoAtual(Map<String, dynamic> b) {
    if (b['estado'] != 'emprestado') return null;
    return (b['emprestimos'] as List)
        .cast<Map<String, dynamic>>()
        .where((e) => e['devolvidoEm'] == null)
        .lastOrNull;
  }

  List<Map<String, dynamic>> _emprestimos(Iterable<Map<String, dynamic>> bens) {
    final grupos = <String, Map<String, dynamic>>{};
    for (final b in bens) {
      for (final e in (b['emprestimos'] as List).cast<Map<String, dynamic>>()) {
        final grupo = grupos.putIfAbsent(
            e['id'] as String,
            () => {
                  for (final chave in [
                    'id',
                    'ministerioId',
                    'destinoTipo',
                    'destinoId',
                    'responsavelId',
                    'responsavelNome',
                    'previsaoDevolucao',
                    'criadoEm',
                    'autorId',
                    'autorNome',
                    'observacao'
                  ])
                    chave: e[chave],
                  'bemIds': <String>[],
                  'itens': <Map<String, dynamic>>[],
                });
        (grupo['bemIds'] as List).add(b['id']);
        (grupo['itens'] as List).add({
          ...e,
          'bemId': b['id'],
          'codigo': b['codigo'],
          'nome': b['nome'],
        }..remove('responsavelAnteriorId'));
      }
    }
    for (final grupo in grupos.values) {
      grupo['destinoNome'] = (grupo['itens'] as List).first['destinoNome'] ??
          (grupo['destinoTipo'] == 'ministerio'
            ? _nomeMinisterio(grupo['destinoId'] as String)
            : store.buscar('membros', grupo['destinoId'] as String)?['nome'] ?? 'Membro indisponível');
      final itens = grupo['itens'] as List;
      final aberto = itens.any((i) => i['devolvidoEm'] == null);
      if (aberto) {
        grupo['previsaoDevolucao'] =
            itens.firstWhere((i) => i['devolvidoEm'] == null)['previsaoDevolucao'];
      }
      grupo['estado'] = aberto ? 'aberto' : 'devolvido';
      grupo['atrasado'] = aberto &&
          (grupo['previsaoDevolucao'] as String).compareTo(_hoje()) < 0;
    }
    return grupos.values.toList();
  }

  Future<Map<String, dynamic>> devolver(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final todos = store
            .listar(colBens)
            .where((b) => (b['emprestimos'] as List).any((e) => e['id'] == id))
            .toList();
        if (todos.isEmpty) throw ArgumentError('Empréstimo não encontrado.');
        _autorizar(conta, todos.first['ministerioId'] as String, gerir: true);
        final ids = _ids(corpo['bemIds']);
        final conservacao = _opcao(corpo['conservacao'], 'Conservação',
            const {'bom', 'regular', 'reparo'});
        final observacao = _texto(corpo['observacao'], 'Observação', max: 2000);
        final alterados = <Map<String, dynamic>>[];
        for (final bemId in ids) {
          final b = todos.where((b) => b['id'] == bemId).firstOrNull;
          if (b == null)
            throw const FormatException('Bem não pertence a este empréstimo.');
          _autorizar(conta, b['ministerioId'] as String, gerir: true);
          final e = _emprestimoAtual(b);
          if (e == null || e['id'] != id)
            throw const FormatException(
                'Bem já devolvido ou fora deste empréstimo.');
          final retorno = {
            'devolvidoEm': _instante(),
            'conservacaoDevolucao': conservacao,
            'observacaoDevolucao': observacao,
            'devolvidoPorId': conta.id,
            'devolvidoPorNome': conta.nome
          };
          alterados.add(_alterado(b, conta, 'devolucao', {
            'estado': 'disponivel',
            'conservacao': conservacao,
            'localAtual': b['localHabitual'],
            'responsavelId': e['responsavelAnteriorId'],
            'emprestimos': [
              for (final anterior in b['emprestimos'] as List)
                if (anterior['id'] == id)
                  {...anterior as Map<String, dynamic>, ...retorno}
                else
                  anterior
            ],
          }, detalhes: {
            'emprestimoId': id,
            ...retorno
          }));
        }
        await store.salvarVarios(colBens, alterados);
        final atualizados = [
          for (final b in todos)
            alterados.where((a) => a['id'] == b['id']).firstOrNull ?? b
        ];
        return _copia(
            _emprestimos(atualizados).firstWhere((e) => e['id'] == id));
      });

  Future<Map<String, dynamic>> movimentar(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final b = _bemGerivel(conta, id);
        _livre(b);
        final local = _texto(corpo['localAtual'], 'Local atual',
            max: 200, obrigatorio: true);
        final responsavel = corpo.containsKey('responsavelId')
            ? _membro(corpo['responsavelId'])
            : b['responsavelId'];
        final observacao = _texto(corpo['observacao'], 'Observação', max: 2000);
        return _salvarBem(_alterado(b, conta, 'movimentacao', {
          'localAtual': local,
          'responsavelId': responsavel,
          'estado': local == b['localHabitual'] ? 'disponivel' : 'emUso',
        }, detalhes: {
          'localAnterior': b['localAtual'],
          'localAtual': local,
          'responsavelId': responsavel,
          'observacao': observacao
        }));
      });

  Future<Map<String, dynamic>> iniciarManutencao(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final b = _bemGerivel(conta, id);
        _livre(b);
        final manutencao = {
          'iniciadaEm': _instante(),
          'autorId': conta.id,
          'descricao': _texto(corpo['descricao'], 'Descrição',
              max: 2000, obrigatorio: true),
          'custoCentavos': _dinheiro(corpo['custoCentavos']),
        };
        return _salvarBem(_alterado(b, conta, 'manutencaoInicio',
            {'estado': 'manutencao', 'manutencao': manutencao},
            detalhes: manutencao));
      });

  Future<Map<String, dynamic>> concluirManutencao(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final b = _bemGerivel(conta, id);
        if (b['estado'] != 'manutencao')
          throw const FormatException('Bem não está em manutenção.');
        final conclusao = {
          ...b['manutencao'] as Map<String, dynamic>,
          'concluidaEm': _instante(),
          'concluidaPorId': conta.id,
          'conclusao': _texto(corpo['descricao'], 'Descrição',
              max: 2000, obrigatorio: true),
          'custoCentavos': corpo.containsKey('custoCentavos')
              ? _dinheiro(corpo['custoCentavos'])
              : (b['manutencao'] as Map)['custoCentavos'],
          'conservacao': _opcao(corpo['conservacao'], 'Conservação',
              const {'bom', 'regular', 'reparo'}),
        };
        return _salvarBem(_alterado(
            b,
            conta,
            'manutencaoConclusao',
            {
              'estado': 'disponivel',
              'localAtual': b['localHabitual'],
              'conservacao': conclusao['conservacao'],
              'manutencao': null,
            },
            detalhes: conclusao));
      });

  Future<Map<String, dynamic>> baixar(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final b = _bemGerivel(conta, id);
        _livre(b);
        final motivo = _texto(corpo['motivo'], 'Motivo da baixa',
            max: 2000, obrigatorio: true);
        return _salvarBem(_alterado(b, conta, 'baixa', {
          'estado': 'baixado',
          'baixadoEm': _instante(),
          'motivoBaixa': motivo
        }));
      });

  Map<String, dynamic> _conferencia(Conta conta, String id) {
    final c = store.buscar(colConferencias, id);
    if (c == null) throw ArgumentError('Conferência não encontrada.');
    _autorizar(conta, c['ministerioId'] as String, gerir: true);
    if (c['estado'] != 'aberta')
      throw const FormatException(
          'Conferência concluída não pode ser alterada.');
    return c;
  }

  Future<Map<String, dynamic>> criarConferencia(
          Conta conta, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final dono = _ministerio(corpo['ministerioId']);
        _autorizar(conta, dono, gerir: true);
        final local = _texto(corpo['local'], 'Local', max: 200);
        final c = <String, dynamic>{
          'id': novoId(),
          'ministerioId': dono,
          'local': local,
          'estado': 'aberta',
          'criadoEm': _instante(),
          'autorId': conta.id,
          'autorNome': conta.nome,
          'itens': [
            for (final b in store.listar(colBens))
              if (b['ministerioId'] == dono &&
                  b['estado'] != 'baixado' &&
                  (local.isEmpty || b['localAtual'] == local))
                {
                  'bemId': b['id'],
                  'codigo': b['codigo'],
                  'nome': b['nome'],
                  'quantidade': b['quantidade'] ?? 1,
                  'localAtual': b['localAtual'],
                  'conservacao': b['conservacao'],
                  'estado': b['estado'],
                  'resultado': null,
                },
          ],
          'historico': [
            _evento(conta, 'conferenciaInicio', {'local': local})
          ],
        };
        await store.salvar(colConferencias, c);
        return _copia(c);
      });

  Future<Map<String, dynamic>> conferir(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final c = _conferencia(conta, id);
        final bemId =
            _texto(corpo['bemId'], 'Bem', max: 120, obrigatorio: true);
        final resultado = _opcao(corpo['resultado'], 'Resultado',
            const {'presente', 'faltante', 'avariado'});
        if (!(c['itens'] as List).any((i) => i['bemId'] == bemId))
          throw const FormatException(
              'Bem não pertence à lista congelada desta conferência.');
        final dados = {
          'resultado': resultado,
          'conferidoEm': _instante(),
          'autorId': conta.id,
          'autorNome': conta.nome,
          'observacao': _texto(corpo['observacao'], 'Observação', max: 2000)
        };
        final novo = _alterado(c, conta, 'conferenciaItem', {
          'itens': [
            for (final item in c['itens'] as List)
              if (item['bemId'] == bemId)
                {...item as Map<String, dynamic>, ...dados}
              else
                item
          ],
        }, detalhes: {
          'bemId': bemId,
          ...dados
        });
        await store.salvar(colConferencias, novo);
        return _copia(novo);
      });

  /// Não marcados tornam-se faltantes. Resultados ficam na conferência permanente,
  /// sem sobrescrever a condição atual de um bem que possa ter se movido depois.
  Future<Map<String, dynamic>> concluirConferencia(Conta conta, String id) =>
      _serializar(() async {
        final c = _conferencia(conta, id);
        final novo = _alterado(c, conta, 'conferenciaConclusao', {
          'estado': 'concluida',
          'concluidaEm': _instante(),
          'concluidaPorId': conta.id,
          'itens': [
            for (final item in c['itens'] as List)
              if (item['resultado'] == null)
                {...item as Map<String, dynamic>, 'resultado': 'faltante'}
              else
                item
          ],
        }, detalhes: {});
        await store.salvar(colConferencias, novo);
        return _copia(novo);
      });

  List<Map<String, dynamic>> _bensDoEmprestimo(String id) => store
      .listar(colBens)
      .where((b) => (b['emprestimos'] as List).any((e) => e['id'] == id))
      .toList();

  /// Nova data de devolução para os itens que ainda não voltaram.
  Future<Map<String, dynamic>> prorrogar(
          Conta conta, String id, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final todos = _bensDoEmprestimo(id);
        if (todos.isEmpty) throw ArgumentError('Empréstimo não encontrado.');
        _autorizar(conta, todos.first['ministerioId'] as String, gerir: true);
        final prazo = _data(corpo['previsaoDevolucao'], obrigatorio: true)!;
        if (prazo.compareTo(_hoje()) < 0) {
          throw const FormatException('A nova data não pode estar no passado.');
        }
        final observacao = _texto(corpo['observacao'], 'Observação', max: 2000);
        final abertos = [for (final b in todos) if (_emprestimoAtual(b)?['id'] == id) b];
        if (abertos.isEmpty) {
          throw const FormatException('Todos os equipamentos deste empréstimo já foram devolvidos.');
        }
        final anterior = _emprestimoAtual(abertos.first)!['previsaoDevolucao'];
        final alterados = [
          for (final b in abertos)
            _alterado(b, conta, 'prorrogacao', {
              'emprestimos': [
                for (final e in (b['emprestimos'] as List).cast<Map<String, dynamic>>())
                  if (e['id'] == id && e['devolvidoEm'] == null) {...e, 'previsaoDevolucao': prazo} else e,
              ],
            }, detalhes: {
              'emprestimoId': id,
              'previsaoAnterior': anterior,
              'previsaoDevolucao': prazo,
              'observacao': observacao,
            }),
        ];
        await store.salvarVarios(colBens, alterados);
        final atualizados = [
          for (final b in todos) alterados.where((a) => a['id'] == b['id']).firstOrNull ?? b
        ];
        return _copia(_emprestimos(atualizados).firstWhere((e) => e['id'] == id));
      });

  /// Texto para lembrar quem retirou: sem links, com o WhatsApp do responsável quando há.
  Map<String, dynamic> lembrete(Conta conta, String id) {
    final todos = _bensDoEmprestimo(id);
    if (todos.isEmpty) throw ArgumentError('Empréstimo não encontrado.');
    _autorizar(conta, todos.first['ministerioId'] as String, gerir: true);
    final e = _emprestimos(todos).firstWhere((x) => x['id'] == id);
    final fora = [
      for (final i in (e['itens'] as List).cast<Map<String, dynamic>>())
        if (i['devolvidoEm'] == null) '${i['nome']} (${i['codigo']})'
    ];
    if (fora.isEmpty) throw const FormatException('Este empréstimo já foi devolvido.');
    final responsavel = store.buscar('membros', e['responsavelId'] as String);
    final nome = '${e['responsavelNome'] ?? responsavel?['nome'] ?? ''}'.trim().split(' ').first;
    final data = e['previsaoDevolucao'] as String;
    final quando = '${data.substring(8, 10)}/${data.substring(5, 7)}';
    final atrasado = data.compareTo(_hoje()) < 0;
    final texto = [
      'Olá${nome.isEmpty ? '' : ', $nome'}! Aqui é ${conta.nome}, do patrimônio da igreja.',
      '${fora.length == 1 ? 'O equipamento' : 'Os equipamentos'} ${fora.join(', ')}'
          '${e['destinoTipo'] == 'ministerio' ? ', emprestado${fora.length == 1 ? '' : 's'} ao ${e['destinoNome']},' : ''}'
          ' ${atrasado ? 'tinha${fora.length == 1 ? '' : 'm'} devolução prevista para $quando' : '${fora.length == 1 ? 'deve' : 'devem'} voltar até $quando'}.',
      'Pode me avisar quando for devolver? Obrigado!',
    ].join('\n');
    return {'texto': texto, 'telefone': whatsappDoMembro(responsavel), 'responsavelNome': e['responsavelNome']};
  }

  /// Cadastro inicial em lote (planilha): tudo validado antes de gravar, códigos em sequência.
  Future<List<Map<String, dynamic>>> criarVarios(
          Conta conta, Map<String, dynamic> corpo) =>
      _serializar(() async {
        final dono = _ministerio(corpo['ministerioId']);
        _autorizar(conta, dono, gerir: true);
        final lista = corpo['itens'];
        if (lista is! List || lista.isEmpty || lista.length > 300) {
          throw const FormatException('Envie de 1 a 300 equipamentos por vez.');
        }
        final campos = <Map<String, dynamic>>[];
        for (var i = 0; i < lista.length; i++) {
          final item = lista[i];
          if (item is! Map<String, dynamic>) throw FormatException('Linha ${i + 1}: formato inválido.');
          try {
            campos.add(_camposBem({...item, 'origem': item['origem'] ?? 'compra', 'responsavelId': null}, criando: true));
          } on FormatException catch (e) {
            throw FormatException('Linha ${i + 1}: ${e.message}');
          }
        }
        final etiquetas = _etiquetasEmUso();
        for (var i = 0; i < campos.length; i++) {
          final codigos = (campos[i]['codigosAntigos'] as List).cast<String>();
          try {
            _exigirEtiquetasLivres(codigos, etiquetas);
          } on FormatException catch (e) {
            throw FormatException('Linha ${i + 1}: ${e.message}');
          }
          // Reserva as etiquetas desta linha para as próximas da planilha.
          for (final codigo in codigos) {
            etiquetas[_normalizarCodigo(codigo)] = {'nome': campos[i]['nome']};
          }
        }
        var numero = 0;
        for (final b in store.listar(colBens)) {
          final codigo = b['codigo'];
          if (codigo is String && RegExp(r'^PAT-\d+$').hasMatch(codigo)) {
            final n = int.parse(codigo.substring(4));
            if (n > numero) numero = n;
          }
        }
        final novos = [
          for (final c in campos)
            <String, dynamic>{
              ...c,
              'id': novoId(),
              'ministerioId': dono,
              'codigo': 'PAT-${(++numero).toString().padLeft(4, '0')}',
              'estado': c['localAtual'] == c['localHabitual'] ? 'disponivel' : 'emUso',
              'criadoEm': _instante(),
              'atualizadoEm': _instante(),
              'emprestimos': <dynamic>[],
              'historico': [_evento(conta, 'criacao', {...c, 'importacao': true})],
            },
        ];
        await store.salvarVarios(colBens, novos);
        return [for (final b in novos) _copia(b)];
      });

  /// Conferência para leitura (PDF): quem consulta o ministério também pode ver.
  Map<String, dynamic> obterConferencia(Conta conta, String id) {
    final c = store.buscar(colConferencias, id);
    if (c == null) throw ArgumentError('Conferência não encontrada.');
    _autorizar(conta, c['ministerioId'] as String);
    return {..._copia(c), 'ministerioNome': _nomeMinisterio(c['ministerioId'] as String)};
  }

  List<Map<String, dynamic>> listarAcessos(Conta conta) {
    _global(conta);
    return [for (final a in _acessos) _copia(a)];
  }

  Future<Map<String, dynamic>> definirAcesso(
          Conta conta, Map<String, dynamic> corpo) =>
      _serializar(() async {
        _global(conta);
        final usuario =
            _texto(corpo['usuarioId'], 'Usuário', max: 120, obrigatorio: true);
        final dono = _ministerio(corpo['ministerioId']);
        final nivel =
            _opcao(corpo['nivel'], 'Nível', const {'gestao', 'consulta'});
        final acesso = {
          'usuarioId': usuario,
          'ministerioId': dono,
          'nivel': nivel
        };
        final lista = [
          for (final a in _acessos)
            if (a['usuarioId'] != usuario || a['ministerioId'] != dono) a,
          acesso
        ];
        await _gravarAcessos(lista);
        return _copia(acesso);
      });

  Future<void> removerAcesso(
          Conta conta, String usuarioId, String ministerioId) =>
      _serializar(() async {
        _global(conta);
        _texto(usuarioId, 'Usuário', max: 120, obrigatorio: true);
        _texto(ministerioId, 'Ministério', max: 120, obrigatorio: true);
        await _gravarAcessos([
          for (final a in _acessos)
            if (a['usuarioId'] != usuarioId ||
                a['ministerioId'] != ministerioId)
              a
        ]);
      });

  Future<void> _gravarAcessos(List<Map<String, dynamic>> lista) async {
    await Store.gravarArquivo(
        _caminhoAcessos, const JsonEncoder.withIndent('  ').convert(lista));
    _acessos = lista;
    store.avisar('patrimonioAcessos');
  }

  static Map<String, dynamic> _copia(Map<String, dynamic> valor) =>
      jsonDecode(jsonEncode(valor)) as Map<String, dynamic>;

  static String _texto(Object? valor, String campo,
      {int max = 200, bool obrigatorio = false}) {
    if (valor != null && valor is! String)
      throw FormatException('$campo deve ser texto.');
    final texto = (valor as String? ?? '').trim();
    if ((obrigatorio && texto.isEmpty) ||
        texto.length > max ||
        texto.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) {
      throw FormatException('$campo inválido (até $max caracteres).');
    }
    return texto;
  }

  static String _opcao(Object? valor, String campo, Set<String> opcoes) {
    if (valor is! String || !opcoes.contains(valor))
      throw FormatException('$campo inválido.');
    return valor;
  }

  /// Etiquetas antigas: até 10 por bem, sem repetição. A comparação ignora
  /// espaços e caixa, então "pat 42" e "PAT42" contam como o mesmo código.
  static List<String> _codigosAntigos(Object? valor) {
    if (valor == null || (valor is String && valor.trim().isEmpty))
      return <String>[];
    final itens = valor is String ? <Object?>[valor] : valor;
    if (itens is! List || itens.length > 10) {
      throw const FormatException(
          'Informe até 10 etiquetas antigas por equipamento.');
    }
    final vistos = <String>{};
    final codigos = <String>[];
    for (final item in itens) {
      if (item is! String)
        throw const FormatException('Cada etiqueta antiga deve ser texto.');
      final codigo = item.trim();
      if (codigo.isEmpty ||
          codigo.length > 120 ||
          codigo.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) {
        throw const FormatException(
            'Etiqueta antiga inválida (até 120 caracteres).');
      }
      final chave = _normalizarCodigo(codigo);
      if (RegExp(r'^PAT-?\d+$').hasMatch(chave)) {
        throw FormatException(
            'A etiqueta "$codigo" é reservada para os códigos PAT.');
      }
      if (!vistos.add(chave)) {
        throw FormatException(
            'A etiqueta "$codigo" está repetida neste equipamento.');
      }
      codigos.add(codigo);
    }
    return codigos;
  }

  static String _normalizarCodigo(String valor) =>
      valor.toUpperCase().replaceAll(RegExp(r'\s+'), '');

  static int? _dinheiro(Object? valor) {
    if (valor == null) return null;
    if (valor is! int || valor < 0 || valor > 9007199254740991)
      throw const FormatException(
          'Valor deve ser inteiro não negativo em centavos.');
    return valor;
  }

  /// Itens iguais sob uma etiqueta só ("12 cabos XLR"). Ausente/nulo = 1.
  static int _quantidade(Object? valor) {
    if (valor == null) return 1;
    if (valor is! int || valor < 1 || valor > 100000)
      throw const FormatException('Quantidade deve ser um número inteiro de 1 a 100000.');
    return valor;
  }

  static String? _data(Object? valor, {bool obrigatorio = false}) {
    if (valor == null && !obrigatorio) return null;
    if (valor is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(valor))
      throw const FormatException('Data inválida. Use AAAA-MM-DD.');
    final data = DateTime.tryParse(valor);
    if (data == null ||
        data.year < 1 ||
        data.toIso8601String().substring(0, 10) != valor)
      throw const FormatException('Data calendárica inválida.');
    return valor;
  }

  String _hoje() {
    final d = _agora();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static String? _foto(Object? valor) {
    if (valor == null) return null;
    final nome = _texto(valor, 'Foto', max: 160, obrigatorio: true);
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*\.(jpg|jpeg|png|webp)$',
            caseSensitive: false)
        .hasMatch(nome)) {
      throw const FormatException('Referência de foto inválida.');
    }
    return nome;
  }
}
