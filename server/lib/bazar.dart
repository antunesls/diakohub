import 'store.dart';

/// Bazar da igreja: edições (cada bazar com data), estoque e doações recebidas.
/// O estoque não pertence a uma edição: o que sobra passa para a próxima.
/// Dinheiro sempre em centavos inteiros (`precoCentavos`), nunca em ponto flutuante.
class Bazar {
  Bazar(this.store, {DateTime Function()? agora}) : _agora = agora ?? DateTime.now;

  final Store store;
  final DateTime Function() _agora;

  static const colEdicoes = 'bazarEdicoes';
  static const colItens = 'bazarItens';
  static const colDoacoes = 'bazarDoacoes';

  static const tipos = {'unico', 'quantidade'};
  static const estadosEdicao = {'planejada', 'aberta', 'encerrada'};

  /// Motivos de baixa (saída do estoque sem venda).
  static const motivosBaixa = {
    'doacao': 'Doado a outra instituição',
    'descarte': 'Descarte',
    'perda': 'Perda ou extravio',
    'usoInterno': 'Uso da igreja',
    'outro': 'Outro',
  };

  static const precoMaximo = 10000000; // R$ 100.000,00
  static const quantidadeMaxima = 100000;

  /// Cadastros e baixas um de cada vez: o código do item é sequencial e a quantidade
  /// não pode ser lida e gravada por duas operações ao mesmo tempo.
  Future<void> _fila = Future.value();
  Future<T> _serial<T>(Future<T> Function() operacao) {
    final r = _fila.then((_) => operacao());
    _fila = r.then((_) {}, onError: (_) {});
    return r;
  }

  String _agoraIso() => _agora().toIso8601String();

  Map<String, dynamic> listar() => {
        'edicoes': [...store.listar(colEdicoes)]..sort((a, b) => (b['inicio'] as String).compareTo(a['inicio'] as String)),
        'itens': [...store.listar(colItens)]..sort((a, b) => (b['numero'] as int).compareTo(a['numero'] as int)),
        'doacoes': [...store.listar(colDoacoes)]..sort((a, b) => (b['data'] as String).compareTo(a['data'] as String)),
        'motivosBaixa': motivosBaixa,
      };

  Map<String, dynamic> item(String id) => store.buscar(colItens, id) ?? (throw const NaoEncontrado('Item não encontrado.'));

  /// Item pelo código da etiqueta (BZ-0042), sem diferenciar maiúsculas.
  Map<String, dynamic>? itemPorCodigo(String codigo) {
    final c = codigo.trim().toUpperCase();
    return store.listar(colItens).where((i) => i['codigo'] == c).firstOrNull;
  }

  /// A edição aberta; senão a próxima planejada; senão nenhuma.
  Map<String, dynamic>? edicaoAtual() {
    final todas = store.listar(colEdicoes);
    final aberta = todas.where((e) => e['estado'] == 'aberta').firstOrNull;
    if (aberta != null) return aberta;
    final planejadas = [for (final e in todas) if (e['estado'] == 'planejada') e]
      ..sort((a, b) => (a['inicio'] as String).compareTo(b['inicio'] as String));
    return planejadas.firstOrNull;
  }

  // ---------- validação ----------

  static String _texto(Object? v, String campo, {int maximo = 160, bool obrigatorio = false}) {
    if (v != null && v is! String) throw FormatException('$campo inválido.');
    final s = (v as String? ?? '').trim();
    if (obrigatorio && s.isEmpty) throw FormatException('Preencha: $campo.');
    if (s.length > maximo) throw FormatException('$campo: no máximo $maximo caracteres.');
    return s;
  }

  static String _data(Object? v, String campo) {
    final s = _texto(v, campo, maximo: 10, obrigatorio: true);
    final d = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ? DateTime.tryParse(s) : null;
    if (d == null || d.year < 2000 || d.year > 2200 || _iso(d) != s) throw FormatException('$campo inválida.');
    return s;
  }

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static int _inteiro(Object? v, String campo, {int minimo = 0, int maximo = quantidadeMaxima}) {
    if (v is! int || v < minimo || v > maximo) throw FormatException('$campo inválida.');
    return v;
  }

  static int _preco(Object? v) {
    if (v is! int || v <= 0 || v > precoMaximo) throw const FormatException('Preço inválido. Informe um valor maior que zero.');
    return v;
  }

  // ---------- edições ----------

  Map<String, dynamic> _camposEdicao(Map<String, dynamic> corpo) {
    final inicio = _data(corpo['inicio'], 'Data de início');
    final fim = _data(corpo['fim'] ?? corpo['inicio'], 'Data de término');
    if (fim.compareTo(inicio) < 0) throw const FormatException('O término não pode ser antes do início.');
    return {
      'nome': _texto(corpo['nome'], 'Nome da edição', maximo: 80, obrigatorio: true),
      'inicio': inicio,
      'fim': fim,
      'local': _texto(corpo['local'], 'Local', maximo: 100),
      'descricao': _texto(corpo['descricao'], 'Descrição', maximo: 1000),
    };
  }

  void _umaAberta(String estado, {String? exceto}) {
    if (estado != 'aberta') return;
    final outra = store.listar(colEdicoes).where((e) => e['estado'] == 'aberta' && e['id'] != exceto).firstOrNull;
    if (outra != null) throw StateError('Já existe uma edição aberta (${outra['nome']}). Encerre-a antes de abrir outra.');
  }

  Future<Map<String, dynamic>> criarEdicao(Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final estado = corpo['estado'] ?? 'planejada';
        if (!estadosEdicao.contains(estado)) throw const FormatException('Situação da edição inválida.');
        _umaAberta(estado as String);
        final doc = {
          'id': novoId(), ..._camposEdicao(corpo), 'estado': estado,
          'criadoEm': _agoraIso(), 'criadoPor': por,
        };
        await store.salvar(colEdicoes, doc);
        return doc;
      });

  Future<Map<String, dynamic>> editarEdicao(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = store.buscar(colEdicoes, id) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        final estado = corpo['estado'] ?? atual['estado'];
        if (!estadosEdicao.contains(estado)) throw const FormatException('Situação da edição inválida.');
        _umaAberta(estado as String, exceto: id);
        final doc = {...atual, ..._camposEdicao({...atual, ...corpo}), 'estado': estado, 'alteradoEm': _agoraIso(), 'alteradoPor': por};
        await store.salvar(colEdicoes, doc);
        return doc;
      });

  // ---------- doações ----------

  Map<String, dynamic> _camposDoacao(Map<String, dynamic> corpo) {
    final agradecido = corpo['agradecido'] ?? false;
    if (agradecido is! bool) throw const FormatException('Agradecimento inválido.');
    final telefone = _texto(corpo['telefone'], 'Telefone', maximo: 30);
    if (telefone.isNotEmpty && !RegExp(r'^[0-9()+\-\s.]{8,30}$').hasMatch(telefone)) {
      throw const FormatException('Telefone inválido.');
    }
    return {
      'doador': _texto(corpo['doador'], 'Doador', maximo: 100, obrigatorio: true),
      'telefone': telefone,
      'data': _data(corpo['data'], 'Data da doação'),
      'descricao': _texto(corpo['descricao'], 'O que chegou', maximo: 300),
      'observacao': _texto(corpo['observacao'], 'Observação', maximo: 1000),
      'agradecido': agradecido,
    };
  }

  Future<Map<String, dynamic>> criarDoacao(Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final doc = {'id': novoId(), ..._camposDoacao(corpo), 'criadoEm': _agoraIso(), 'criadoPor': por};
        await store.salvar(colDoacoes, doc);
        return doc;
      });

  Future<Map<String, dynamic>> editarDoacao(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = store.buscar(colDoacoes, id) ?? (throw const NaoEncontrado('Doação não encontrada.'));
        final doc = {...atual, ..._camposDoacao({...atual, ...corpo}), 'alteradoEm': _agoraIso(), 'alteradoPor': por};
        await store.salvar(colDoacoes, doc);
        return doc;
      });

  Future<void> excluirDoacao(String id) => _serial(() async {
        if (store.buscar(colDoacoes, id) == null) throw const NaoEncontrado('Doação não encontrada.');
        final itens = store.listar(colItens).where((i) => i['doacaoId'] == id).length;
        if (itens > 0) throw StateError('Esta doação tem $itens item(ns) no estoque. Tire os itens da doação antes de excluir.');
        await store.excluir(colDoacoes, id);
      });

  // ---------- itens ----------

  String? _doacao(Object? v) {
    if (v == null || v == '') return null;
    if (v is! String || store.buscar(colDoacoes, v) == null) throw const FormatException('Doação não encontrada.');
    return v;
  }

  static String _situacao(String tipo, int quantidade, List movimentos) {
    if (quantidade > 0) return 'disponivel';
    if (tipo == 'quantidade') return 'esgotado';
    final ultimo = movimentos.isEmpty ? null : movimentos.last as Map;
    return ultimo?['tipo'] == 'venda' ? 'vendido' : 'baixado';
  }

  Map<String, dynamic> _comMovimento(Map<String, dynamic> item, Map<String, dynamic> movimento) {
    final quantidade = (item['quantidade'] as int) + (movimento['quantidade'] as int);
    final movimentos = [...(item['movimentos'] as List? ?? const []), movimento];
    return {...item, 'quantidade': quantidade, 'movimentos': movimentos,
      'situacao': _situacao(item['tipo'] as String, quantidade, movimentos)};
  }

  Future<Map<String, dynamic>> criarItem(Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final tipo = corpo['tipo'] ?? 'unico';
        if (!tipos.contains(tipo)) throw const FormatException('Tipo de item inválido.');
        final quantidade = tipo == 'unico' ? 1 : _inteiro(corpo['quantidade'], 'Quantidade', minimo: 1);
        final numero = store.listar(colItens).fold<int>(0, (m, i) => (i['numero'] as int) > m ? i['numero'] as int : m) + 1;
        final em = _agoraIso();
        final doc = {
          'id': novoId(),
          'numero': numero,
          'codigo': 'BZ-${numero.toString().padLeft(4, '0')}',
          'nome': _texto(corpo['nome'], 'Descrição', maximo: 120, obrigatorio: true),
          'categoria': _texto(corpo['categoria'], 'Categoria', maximo: 40, obrigatorio: true),
          'tipo': tipo,
          'precoCentavos': _preco(corpo['precoCentavos']),
          'quantidade': quantidade,
          'doacaoId': _doacao(corpo['doacaoId']),
          'observacao': _texto(corpo['observacao'], 'Observação', maximo: 500),
          'etiquetaImpressa': false,
          'situacao': 'disponivel',
          'criadoEm': em,
          'criadoPor': por,
          'movimentos': [{'tipo': 'entrada', 'quantidade': quantidade, 'em': em, 'por': por}],
        };
        await store.salvar(colItens, doc);
        return doc;
      });

  /// Muda descrição, categoria, preço, doação e observação. A quantidade só muda por
  /// entrada, baixa, ajuste de inventário ou venda, para ficar no histórico.
  Future<Map<String, dynamic>> editarItem(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = item(id);
        final preco = corpo.containsKey('precoCentavos') ? _preco(corpo['precoCentavos']) : atual['precoCentavos'];
        final doc = {
          ...atual,
          'nome': _texto(corpo['nome'] ?? atual['nome'], 'Descrição', maximo: 120, obrigatorio: true),
          'categoria': _texto(corpo['categoria'] ?? atual['categoria'], 'Categoria', maximo: 40, obrigatorio: true),
          'precoCentavos': preco,
          'doacaoId': corpo.containsKey('doacaoId') ? _doacao(corpo['doacaoId']) : atual['doacaoId'],
          'observacao': _texto(corpo['observacao'] ?? atual['observacao'], 'Observação', maximo: 500),
          // Preço novo pede etiqueta nova.
          if (preco != atual['precoCentavos']) 'etiquetaImpressa': false,
          'alteradoEm': _agoraIso(),
          'alteradoPor': por,
        };
        await store.salvar(colItens, doc);
        return doc;
      });

  /// Repõe a quantidade de um produto (chegou mais bolo, mais livros).
  Future<Map<String, dynamic>> entrada(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = item(id);
        if (atual['tipo'] != 'quantidade') throw StateError('Peça única não recebe reposição. Cadastre outra peça.');
        final qtd = _inteiro(corpo['quantidade'], 'Quantidade', minimo: 1);
        if ((atual['quantidade'] as int) + qtd > quantidadeMaxima) throw const FormatException('Quantidade inválida.');
        final doc = _comMovimento(atual, {'tipo': 'entrada', 'quantidade': qtd,
          'observacao': _texto(corpo['observacao'], 'Observação', maximo: 300), 'em': _agoraIso(), 'por': por});
        await store.salvar(colItens, doc);
        return doc;
      });

  /// Saída sem venda: doado a outra instituição, descartado, perdido.
  Future<Map<String, dynamic>> baixa(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = item(id);
        final disponivel = atual['quantidade'] as int;
        if (disponivel <= 0) throw StateError('Não há quantidade disponível para dar baixa.');
        final qtd = atual['tipo'] == 'unico' ? 1 : _inteiro(corpo['quantidade'], 'Quantidade', minimo: 1);
        if (qtd > disponivel) throw StateError('Só há $disponivel disponível(is).');
        final motivo = corpo['motivo'];
        if (!motivosBaixa.containsKey(motivo)) throw const FormatException('Escolha o motivo da baixa.');
        final doc = _comMovimento(atual, {'tipo': 'baixa', 'quantidade': -qtd, 'motivo': motivo,
          'observacao': _texto(corpo['observacao'], 'Observação', maximo: 300), 'em': _agoraIso(), 'por': por});
        await store.salvar(colItens, doc);
        return doc;
      });

  /// Inventário: a contagem física vira a quantidade, e a diferença fica registrada.
  Future<Map<String, dynamic>> ajustar(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = item(id);
        final contagem = _inteiro(corpo['contagem'], 'Contagem', maximo: atual['tipo'] == 'unico' ? 1 : quantidadeMaxima);
        final diferenca = contagem - (atual['quantidade'] as int);
        if (diferenca == 0) return atual;
        final doc = _comMovimento(atual, {'tipo': 'ajuste', 'quantidade': diferenca,
          'observacao': _texto(corpo['observacao'], 'Observação', maximo: 300), 'em': _agoraIso(), 'por': por});
        await store.salvar(colItens, doc);
        return doc;
      });

  /// Só itens cadastrados por engano: nenhuma movimentação além da entrada inicial.
  Future<void> excluirItem(String id) => _serial(() async {
        final atual = item(id);
        final movimentos = atual['movimentos'] as List? ?? const [];
        if (movimentos.length > 1) {
          throw StateError('Este item já teve movimentação. Use a baixa em vez de excluir, para manter o histórico.');
        }
        await store.excluir(colItens, id);
      });

  /// Itens para a folha de etiquetas: os escolhidos, ou os disponíveis ainda sem etiqueta.
  List<Map<String, dynamic>> itensParaEtiquetas({List<String>? ids}) {
    final todos = store.listar(colItens);
    final lista = ids != null
        ? [for (final id in ids) ...todos.where((i) => i['id'] == id)]
        : [for (final i in todos) if (i['etiquetaImpressa'] != true && (i['quantidade'] as int) > 0) i];
    return lista..sort((a, b) => (a['numero'] as int).compareTo(b['numero'] as int));
  }

  Future<int> marcarEtiquetasImpressas(Object? ids) => _serial(() async {
        if (ids is! List || ids.isEmpty || ids.length > 1000 || ids.any((i) => i is! String)) {
          throw const FormatException('Lista de itens inválida.');
        }
        final alvo = ids.cast<String>().toSet();
        final docs = [for (final i in store.listar(colItens)) if (alvo.contains(i['id']) && i['etiquetaImpressa'] != true)
          {...i, 'etiquetaImpressa': true}];
        if (docs.isNotEmpty) await store.salvarVarios(colItens, docs);
        return docs.length;
      });

  /// Confere um documento do backup antes de restaurar.
  static void validarBackup(String colecao, Map<String, dynamic> doc) {
    final ok = doc['id'] is String && switch (colecao) {
      colEdicoes => doc['nome'] is String && doc['inicio'] is String && doc['fim'] is String && estadosEdicao.contains(doc['estado']),
      colItens => doc['numero'] is int && doc['codigo'] is String && tipos.contains(doc['tipo']) &&
          doc['precoCentavos'] is int && doc['quantidade'] is int && doc['movimentos'] is List,
      colDoacoes => doc['doador'] is String && doc['data'] is String,
      _ => false,
    };
    if (!ok) throw const FormatException('Registro do Bazar inválido.');
  }
}
