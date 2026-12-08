import 'csv.dart';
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
  static const colCaixas = 'bazarCaixas';
  static const colVendas = 'bazarVendas';
  /// Caixa próprio do Bazar: entradas e gastos lançados à mão. A parte de cada
  /// edição (percentual do faturamento ou do lucro) é calculada, não gravada aqui.
  static const colFundo = 'bazarFundo';

  static const formas = {'dinheiro': 'Dinheiro', 'pix': 'PIX', 'cartao': 'Cartão'};

  /// Cédulas e moedas do real, em centavos (contagem do fechamento).
  static const cedulas = [20000, 10000, 5000, 2000, 1000, 500, 200, 100, 50, 25, 10, 5];

  static const categoriasVale = {
    'gas': 'Gás', 'alimentacao': 'Alimentação', 'limpeza': 'Limpeza', 'material': 'Material',
    'transporte': 'Transporte', 'outro': 'Outro',
  };
  static const basesParte = {'faturamento': 'do faturamento (total vendido)', 'lucro': 'do lucro líquido (vendido menos despesas)'};
  static const papeisAssinatura = ['pastor1', 'pastor2', 'lider1', 'lider2'];

  static const tipos = {'unico', 'quantidade'};
  static const tiposPromocao = {'percentual', 'precoFixo'};
  static const estadosEdicao = {'planejada', 'aberta', 'encerrada'};

  /// Modo da edição: `simples` só registra os totais de cada dia (sem estoque, doações nem PDV);
  /// `completo` é o Bazar inteiro. Edições antigas, sem o campo, são completas.
  static const modos = {'simples', 'completo'};
  static String modoDe(Map<String, dynamic>? e) => e?['modo'] == 'simples' ? 'simples' : 'completo';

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

  Map<String, dynamic> listar() {
    final vendidoPorDoacao = _vendidoDaDoacao();
    return {
        'edicoes': [
          for (final e in [...store.listar(colEdicoes)]..sort((a, b) => (b['inicio'] as String).compareTo(a['inicio'] as String)))
            {...e, 'modo': modoDe(e)},
        ],
        'itens': [...store.listar(colItens)]..sort((a, b) => (b['numero'] as int).compareTo(a['numero'] as int)),
        'doacoes': [
          for (final d in [...store.listar(colDoacoes)]..sort((a, b) => (b['data'] as String).compareTo(a['data'] as String)))
            {...d, ...vendidoPorDoacao[d['id']] ?? const {'pecasVendidas': 0, 'vendidoCentavos': 0}},
        ],
        'motivosBaixa': motivosBaixa,
        'caixas': [
          for (final c in [...store.listar(colCaixas)]..sort((a, b) => (b['abertoEm'] as String).compareTo(a['abertoEm'] as String)))
            {...c, 'resumo': resumoCaixa(c)},
        ],
      };
  }

  /// Quanto já se vendeu das peças de cada doação (vendas não canceladas, preço pago).
  Map<String, Map<String, int>> _vendidoDaDoacao() {
    final doacaoDoItem = {
      for (final i in store.listar(colItens))
        if (i['doacaoId'] is String) i['id'] as String: i['doacaoId'] as String,
    };
    final r = <String, Map<String, int>>{};
    for (final v in store.listar(colVendas)) {
      if (v['cancelada'] == true) continue;
      for (final l in (v['itens'] as List).cast<Map<String, dynamic>>()) {
        final d = doacaoDoItem[l['itemId']];
        if (d == null) continue;
        final qtd = l['quantidade'] as int;
        final g = r.putIfAbsent(d, () => {'pecasVendidas': 0, 'vendidoCentavos': 0});
        g['pecasVendidas'] = g['pecasVendidas']! + qtd;
        g['vendidoCentavos'] = g['vendidoCentavos']! + ((l['precoFinalCentavos'] ?? l['precoCentavos']) as int) * qtd;
      }
    }
    return r;
  }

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
      'horario': _texto(corpo['horario'], 'Horário', maximo: 120),
      'mostrarNoSite': _bool(corpo['mostrarNoSite'], 'Mostrar no site', padrao: true),
      'mostrarNaTv': _bool(corpo['mostrarNaTv'], 'Mostrar na TV', padrao: true),
      'partePercentual': _inteiro(corpo['partePercentual'] ?? 10, 'Parte do Bazar (%)', maximo: 100),
      'parteBase': () {
        final base = corpo['parteBase'] ?? 'faturamento';
        if (!basesParte.containsKey(base)) throw const FormatException('Escolha se a parte do Bazar sai do faturamento ou do lucro.');
        return base;
      }(),
      'assinaturas': () {
        final a = corpo['assinaturas'] ?? const {};
        if (a is! Map) throw const FormatException('Assinaturas inválidas.');
        return {for (final k in papeisAssinatura) k: _texto(a[k], 'Nome para assinatura', maximo: 80)};
      }(),
    };
  }

  static bool _bool(Object? v, String campo, {required bool padrao}) {
    if (v == null) return padrao;
    if (v is! bool) throw FormatException('$campo inválido.');
    return v;
  }

  void _umaAberta(String estado, {String? exceto}) {
    if (estado != 'aberta') return;
    final outra = store.listar(colEdicoes).where((e) => e['estado'] == 'aberta' && e['id'] != exceto).firstOrNull;
    if (outra != null) throw StateError('Já existe uma edição aberta (${outra['nome']}). Encerre-a antes de abrir outra.');
  }

  /// Edição simplificada nasce aberta, com o Caixa 1 já aberto (troco em `trocoCentavos`), e
  /// fora do site e da TV. A completa nasce como o corpo pedir (padrão: planejada).
  Future<Map<String, dynamic>> criarEdicao(Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final modo = corpo['modo'] ?? 'completo';
        if (!modos.contains(modo)) throw const FormatException('Escolha entre edição simplificada e completa.');
        final simples = modo == 'simples';
        final estado = simples ? 'aberta' : corpo['estado'] ?? 'planejada';
        if (!estadosEdicao.contains(estado)) throw const FormatException('Situação da edição inválida.');
        _umaAberta(estado as String);
        final troco = simples ? _inteiro(corpo['trocoCentavos'] ?? 0, 'Troco inicial', maximo: precoMaximo) : 0;
        final doc = {
          'id': novoId(), ..._camposEdicao(corpo), 'estado': estado, 'modo': modo,
          if (simples) ...{'mostrarNoSite': false, 'mostrarNaTv': false},
          'criadoEm': _agoraIso(), 'criadoPor': por,
        };
        await store.salvar(colEdicoes, doc);
        if (simples) {
          await store.salvar(colCaixas, {
            'id': novoId(), 'edicaoId': doc['id'], 'nome': 'Caixa 1', 'estado': 'aberto', 'trocoCentavos': troco,
            'abertoPor': por, 'abertoEm': _agoraIso(), 'movimentos': [],
          });
        }
        return doc;
      });

  Future<Map<String, dynamic>> editarEdicao(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = store.buscar(colEdicoes, id) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        final estado = corpo['estado'] ?? atual['estado'];
        if (!estadosEdicao.contains(estado)) throw const FormatException('Situação da edição inválida.');
        if (modoDe(atual) == 'simples' && estado != atual['estado']) {
          throw StateError('Na edição simplificada a situação acompanha o caixa: ela encerra quando o caixa é fechado.');
        }
        _umaAberta(estado as String, exceto: id);
        final doc = {...atual, ..._camposEdicao({...atual, ...corpo}), 'estado': estado, 'alteradoEm': _agoraIso(), 'alteradoPor': por};
        await store.salvar(colEdicoes, doc);
        return doc;
      });

  /// Passa a edição simplificada para completa, sem volta: os totais já lançados continuam
  /// valendo (são vendas só valor) e estoque, doações, PDV e vitrine ficam liberados.
  Future<Map<String, dynamic>> promoverParaCompleta(String id, {required String por}) => _serial(() async {
        final atual = store.buscar(colEdicoes, id) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        if (modoDe(atual) != 'simples') throw StateError('Esta edição já é completa.');
        final doc = {...atual, 'modo': 'completo', 'mostrarNoSite': true, 'mostrarNaTv': true,
          'alteradoEm': _agoraIso(), 'alteradoPor': por};
        await store.salvar(colEdicoes, doc);
        return doc;
      });

  /// Exclui a edição com tudo o que é dela: caixas (com vales), vendas e promoções.
  /// As peças vendidas voltam ao estoque e os movimentos dessas vendas saem do histórico
  /// do item. Pede o nome da edição como confirmação. Devolve contagens e os comprovantes
  /// dos vales, para apagar os arquivos.
  Future<Map<String, dynamic>> excluirEdicao(String id, {required Object? confirmacao}) => _serial(() async {
        final e = store.buscar(colEdicoes, id) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        if (confirmacao is! String || confirmacao.trim() != (e['nome'] as String).trim()) {
          throw const FormatException('Digite o nome da edição exatamente como está para confirmar.');
        }
        final vendas = [for (final v in store.listar(colVendas)) if (v['edicaoId'] == id) v];
        final idsVendas = {for (final v in vendas) v['id']};
        final devolver = <String, int>{};
        for (final v in vendas) {
          if (v['cancelada'] == true) continue; // o cancelamento já devolveu
          for (final l in (v['itens'] as List).cast<Map<String, dynamic>>()) {
            devolver[l['itemId'] as String] = (devolver[l['itemId']] ?? 0) + (l['quantidade'] as int);
          }
        }
        final itens = <Map<String, dynamic>>[];
        for (final i in store.listar(colItens)) {
          final movimentos = (i['movimentos'] as List? ?? const []).cast<Map<String, dynamic>>();
          if (!devolver.containsKey(i['id']) && !movimentos.any((m) => idsVendas.contains(m['vendaId']))) continue;
          final restantes = [for (final m in movimentos) if (!idsVendas.contains(m['vendaId'])) m];
          final quantidade = (i['quantidade'] as int) + (devolver[i['id']] ?? 0);
          itens.add({...i, 'quantidade': quantidade, 'movimentos': restantes,
            'situacao': _situacao(i['tipo'] as String, quantidade, restantes)});
        }
        final caixas = [for (final c in store.listar(colCaixas)) if (c['edicaoId'] == id) c];
        final vales = caixas.expand((c) => (c['movimentos'] as List).cast<Map<String, dynamic>>()).where((m) => m['tipo'] == 'vale').toList();
        if (itens.isNotEmpty) await store.salvarVarios(colItens, itens);
        for (final v in vendas) {
          await store.excluir(colVendas, v['id'] as String);
        }
        for (final c in caixas) {
          await store.excluir(colCaixas, c['id'] as String);
        }
        await store.excluir(colEdicoes, id);
        return {
          'nome': e['nome'], 'caixas': caixas.length, 'vendas': vendas.length, 'vales': vales.length,
          'pecasDevolvidas': devolver.values.fold<int>(0, (s, q) => s + q),
          'comprovantes': [for (final v in vales) if (v['comprovante'] != null) v['comprovante']],
        };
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
          'destaque': _bool(corpo['destaque'] ?? atual['destaque'], 'Destaque', padrao: false),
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

  // ---------- caixa ----------

  Map<String, dynamic> caixa(String id) => store.buscar(colCaixas, id) ?? (throw const NaoEncontrado('Caixa não encontrado.'));

  Map<String, dynamic>? _edicaoAberta() => store.listar(colEdicoes).where((e) => e['estado'] == 'aberta').firstOrNull;

  List<Map<String, dynamic>> vendasDoCaixa(String caixaId) =>
      [for (final v in store.listar(colVendas)) if (v['caixaId'] == caixaId) v]..sort((a, b) => (b['numero'] as int).compareTo(a['numero'] as int));

  /// Totais do caixa: vendas por forma e o dinheiro que deveria estar na gaveta.
  Map<String, dynamic> resumoCaixa(Map<String, dynamic> caixa) {
    final porForma = {for (final f in formas.keys) f: 0};
    var vendas = 0, canceladas = 0;
    for (final v in store.listar(colVendas)) {
      if (v['caixaId'] != caixa['id']) continue;
      if (v['cancelada'] == true) {
        canceladas++;
        continue;
      }
      vendas++;
      porForma[v['forma'] as String] = porForma[v['forma']]! + (v['totalCentavos'] as int);
    }
    var sangrias = 0, suprimentos = 0, vales = 0, avulsas = 0;
    for (final v in store.listar(colVendas)) {
      if (v['caixaId'] == caixa['id'] && v['cancelada'] != true && v['avulsa'] == true) avulsas += v['totalCentavos'] as int;
    }
    for (final m in caixa['movimentos'] as List? ?? const []) {
      if (m['tipo'] == 'sangria') sangrias += m['valorCentavos'] as int;
      if (m['tipo'] == 'suprimento') suprimentos += m['valorCentavos'] as int;
      if (m['tipo'] == 'vale' && m['anulado'] != true) vales += m['valorCentavos'] as int;
    }
    return {
      'vendas': vendas,
      'canceladas': canceladas,
      'porForma': porForma,
      'totalCentavos': porForma.values.fold<int>(0, (s, v) => s + v),
      'sangriasCentavos': sangrias,
      'suprimentosCentavos': suprimentos,
      'valesCentavos': vales,
      'semEtiquetaCentavos': avulsas,
      'dinheiroEsperadoCentavos': (caixa['trocoCentavos'] as int) + porForma['dinheiro']! + suprimentos - sangrias - vales,
    };
  }

  Map<String, dynamic> _caixaAberto(Object? id) {
    if (id is! String || id.isEmpty) throw const FormatException('Escolha o caixa.');
    final c = caixa(id);
    if (c['estado'] != 'aberto') throw StateError('O ${c['nome']} já foi fechado.');
    return c;
  }

  Future<Map<String, dynamic>> abrirCaixa(Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final edicao = _edicaoAberta() ?? (throw StateError('Abra uma edição do Bazar antes de abrir o caixa.'));
        final nome = _texto(corpo['nome'] ?? 'Caixa 1', 'Nome do caixa', maximo: 40, obrigatorio: true);
        if (store.listar(colCaixas).any((c) => c['estado'] == 'aberto' && c['nome'] == nome)) {
          throw StateError('O $nome já está aberto.');
        }
        final doc = {
          'id': novoId(), 'edicaoId': edicao['id'], 'nome': nome, 'estado': 'aberto',
          'trocoCentavos': _inteiro(corpo['trocoCentavos'] ?? 0, 'Troco inicial', maximo: precoMaximo),
          'abertoPor': por, 'abertoEm': _agoraIso(), 'movimentos': [],
        };
        await store.salvar(colCaixas, doc);
        return doc;
      });

  /// Sangria (dinheiro que sai da gaveta para o cofre) ou suprimento (troco que entra).
  Future<Map<String, dynamic>> movimentarCaixa(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final c = _caixaAberto(id);
        final tipo = corpo['tipo'];
        if (tipo != 'sangria' && tipo != 'suprimento') throw const FormatException('Escolha sangria ou suprimento.');
        final valor = _inteiro(corpo['valorCentavos'], 'Valor', minimo: 1, maximo: precoMaximo);
        if (tipo == 'sangria') {
          final naGaveta = resumoCaixa(c)['dinheiroEsperadoCentavos'] as int;
          if (valor > naGaveta) throw StateError('A gaveta deveria ter só ${_reais(naGaveta)} em dinheiro.');
        }
        final doc = {...c, 'movimentos': [...c['movimentos'] as List, {
          'tipo': tipo, 'valorCentavos': valor, 'observacao': _texto(corpo['observacao'], 'Observação', maximo: 200),
          'em': _agoraIso(), 'por': por,
        }]};
        await store.salvar(colCaixas, doc);
        return doc;
      });

  // ---------- vales (despesas pagas com o dinheiro da gaveta) ----------

  Map<String, dynamic> _vale(Map<String, dynamic> c, String valeId) =>
      (c['movimentos'] as List).cast<Map<String, dynamic>>().where((m) => m['tipo'] == 'vale' && m['id'] == valeId).firstOrNull ??
      (throw const NaoEncontrado('Vale não encontrado.'));

  /// Vale: dinheiro que sai da gaveta para uma despesa na hora (gás, gelo...).
  /// Entra na prestação de contas como despesa, com quem pegou o dinheiro.
  Future<Map<String, dynamic>> registrarVale(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final c = _caixaAberto(id);
        final valor = _inteiro(corpo['valorCentavos'], 'Valor', minimo: 1, maximo: precoMaximo);
        final categoria = corpo['categoria'] ?? 'outro';
        if (!categoriasVale.containsKey(categoria)) throw const FormatException('Escolha a categoria da despesa.');
        final descricao = _texto(corpo['descricao'], 'Para quê', maximo: 160, obrigatorio: true);
        final recebidoPor = _texto(corpo['recebidoPor'], 'Quem pegou o dinheiro', maximo: 80, obrigatorio: true);
        final naGaveta = resumoCaixa(c)['dinheiroEsperadoCentavos'] as int;
        if (valor > naGaveta) throw StateError('A gaveta deveria ter só ${_reais(naGaveta)} em dinheiro.');
        final numero = store.listar(colCaixas).where((x) => x['edicaoId'] == c['edicaoId'])
            .expand((x) => (x['movimentos'] as List).cast<Map<String, dynamic>>())
            .where((m) => m['tipo'] == 'vale').length + 1;
        final vale = {
          'id': novoId(), 'tipo': 'vale', 'numero': numero, 'valorCentavos': valor, 'categoria': categoria,
          'descricao': descricao, 'recebidoPor': recebidoPor,
          'comprovante': null, 'anulado': false, 'em': _agoraIso(), 'por': por,
        };
        await store.salvar(colCaixas, {...c, 'movimentos': [...c['movimentos'] as List, vale]});
        return vale;
      });

  /// Vale lançado errado: fica no histórico como anulado, e o dinheiro volta para a conta da gaveta.
  Future<Map<String, dynamic>> anularVale(String id, String valeId, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final c = _caixaAberto(id);
        final vale = _vale(c, valeId);
        if (vale['anulado'] == true) throw StateError('Este vale já foi anulado.');
        final motivo = _texto(corpo['motivo'], 'Motivo', maximo: 200, obrigatorio: true);
        final novo = {...vale, 'anulado': true, 'anuladoEm': _agoraIso(), 'anuladoPor': por, 'motivoAnulacao': motivo};
        await store.salvar(colCaixas, {...c, 'movimentos': [
          for (final m in (c['movimentos'] as List).cast<Map<String, dynamic>>()) m['tipo'] == 'vale' && m['id'] == valeId ? novo : m,
        ]});
        return novo;
      });

  /// Foto do comprovante; pode chegar depois, mesmo com o caixa fechado. Devolve a anterior.
  Future<String?> definirComprovante(String id, String valeId, String? nome) => _serial(() async {
        final c = caixa(id);
        final vale = _vale(c, valeId);
        await store.salvar(colCaixas, {...c, 'movimentos': [
          for (final m in (c['movimentos'] as List).cast<Map<String, dynamic>>())
            m['tipo'] == 'vale' && m['id'] == valeId ? {...m, 'comprovante': nome} : m,
        ]});
        return vale['comprovante'] as String?;
      });

  /// Fecha com a contagem da gaveta ({"5000": 2, "200": 7, ...}); a diferença fica registrada.
  Future<Map<String, dynamic>> fecharCaixa(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final c = _caixaAberto(id);
        final bruta = corpo['contagem'];
        if (bruta is! Map) throw const FormatException('Conte o dinheiro da gaveta antes de fechar.');
        final contagem = <String, int>{};
        var contado = 0;
        for (final MapEntry(:key, :value) in bruta.entries) {
          final cedula = int.tryParse('$key');
          if (cedula == null || !cedulas.contains(cedula)) throw const FormatException('Cédula ou moeda inválida.');
          final qtd = _inteiro(value, 'Quantidade de ${_reais(cedula)}', maximo: 100000);
          if (qtd == 0) continue;
          contagem['$cedula'] = qtd;
          contado += cedula * qtd;
        }
        final resumo = resumoCaixa(c);
        final esperado = resumo['dinheiroEsperadoCentavos'] as int;
        final doc = {...c, 'estado': 'fechado', 'fechamento': {
          'contagem': contagem, 'contadoCentavos': contado, 'esperadoCentavos': esperado, 'diferencaCentavos': contado - esperado,
          'resumo': resumo, 'observacao': _texto(corpo['observacao'], 'Observação', maximo: 500),
          'em': _agoraIso(), 'por': por,
        }};
        await store.salvar(colCaixas, doc);
        // Na edição simplificada o caixa é a edição: fechando o último, ela se encerra.
        final e = store.buscar(colEdicoes, c['edicaoId'] as String);
        if (e != null && modoDe(e) == 'simples' && e['estado'] == 'aberta' &&
            !store.listar(colCaixas).any((x) => x['edicaoId'] == e['id'] && x['estado'] == 'aberto')) {
          await store.salvar(colEdicoes, {...e, 'estado': 'encerrada', 'alteradoEm': _agoraIso(), 'alteradoPor': por});
        }
        return doc;
      });

  // ---------- totais do dia (edição simplificada) ----------

  /// Lança o que o dia vendeu por forma de pagamento. Cada forma com valor vira uma venda
  /// "só valor" (sem estoque) do caixa, ligada pelo `lancamentoId`; assim caixa, fechamento,
  /// balanço e relatórios seguem funcionando como sempre.
  Future<Map<String, dynamic>> lancarTotais(String caixaId, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final c = _caixaAberto(caixaId);
        final e = store.buscar(colEdicoes, c['edicaoId'] as String) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        if (modoDe(e) != 'simples') throw StateError('Totais do dia são da edição simplificada. Nesta edição, venda pelo PDV.');
        final dia = _data(corpo['dia'], 'Dia');
        if (dia.compareTo(e['inicio'] as String) < 0 || dia.compareTo(e['fim'] as String) > 0) {
          throw FormatException('O dia precisa estar entre ${_dataBr(e['inicio'] as String)} e ${_dataBr(e['fim'] as String)}. '
              'Para lançar fora desse período, mude as datas da edição.');
        }
        final valores = {
          for (final MapEntry(:key, :value) in formas.entries) key: _inteiro(corpo[key] ?? 0, value, maximo: precoMaximo),
        };
        if (valores.values.every((v) => v == 0)) throw const FormatException('Informe pelo menos um valor maior que zero.');
        final observacao = _texto(corpo['observacao'], 'Observação', maximo: 120);
        final lancamentoId = novoId();
        var numero = _proximoNumeroVenda();
        final registrado = _agoraIso();
        final vendas = [
          for (final MapEntry(:key, :value) in valores.entries)
            if (value > 0)
              {
                'id': novoId(), 'numero': numero++, 'edicaoId': c['edicaoId'], 'caixaId': c['id'],
                'avulsa': true, 'descricao': 'Totais do dia ${_dataBr(dia)}', 'itens': <Map<String, dynamic>>[],
                'totalCentavos': value, 'forma': key, 'vendedor': por, 'em': '${dia}T12:00:00', 'cancelada': false,
                'lancamentoId': lancamentoId, 'dia': dia, 'registradoEm': registrado,
                if (observacao.isNotEmpty) 'observacao': observacao,
              },
        ];
        await store.salvarVarios(colVendas, vendas);
        return _lancamento(vendas);
      });

  static Map<String, dynamic> _lancamento(List<Map<String, dynamic>> vendas) {
    final ativas = [for (final v in vendas) if (v['cancelada'] != true) v];
    final base = vendas.first;
    final porForma = {for (final f in formas.keys) f: 0};
    for (final v in ativas) {
      porForma[v['forma'] as String] = porForma[v['forma']]! + (v['totalCentavos'] as int);
    }
    return {
      'id': base['lancamentoId'], 'dia': base['dia'], 'observacao': base['observacao'] ?? '', 'por': base['vendedor'],
      'em': base['registradoEm'], 'porForma': porForma, 'totalCentavos': porForma.values.fold<int>(0, (s, v) => s + v),
      'anulado': ativas.isEmpty,
      if (ativas.isEmpty) ...{
        'anuladoPor': base['canceladaPor'], 'motivoAnulacao': base['motivoCancelamento'],
      },
    };
  }

  /// Totais lançados em um caixa, do dia mais antigo ao mais novo.
  List<Map<String, dynamic>> lancamentos(String caixaId) {
    final grupos = <String, List<Map<String, dynamic>>>{};
    for (final v in store.listar(colVendas)) {
      if (v['caixaId'] == caixaId && v['lancamentoId'] is String) grupos.putIfAbsent(v['lancamentoId'] as String, () => []).add(v);
    }
    return [for (final g in grupos.values) _lancamento(g)]
      ..sort((a, b) => '${a['dia']}${a['em']}'.compareTo('${b['dia']}${b['em']}'));
  }

  /// Lançamento errado: as vendas dele são canceladas (ficam no histórico, com o motivo).
  Future<Map<String, dynamic>> anularLancamento(String caixaId, String lancamentoId, Map<String, dynamic> corpo, {required String por}) =>
      _serial(() async {
        _caixaAberto(caixaId);
        final vendas = [
          for (final v in store.listar(colVendas)) if (v['caixaId'] == caixaId && v['lancamentoId'] == lancamentoId) v,
        ];
        if (vendas.isEmpty) throw const NaoEncontrado('Lançamento não encontrado.');
        if (vendas.every((v) => v['cancelada'] == true)) throw StateError('Este lançamento já foi anulado.');
        final motivo = _texto(corpo['motivo'], 'Motivo', maximo: 200, obrigatorio: true);
        final em = _agoraIso();
        final novas = [
          for (final v in vendas)
            if (v['cancelada'] != true) {...v, 'cancelada': true, 'canceladaEm': em, 'canceladaPor': por, 'motivoCancelamento': motivo} else v,
        ];
        await store.salvarVarios(colVendas, novas);
        return _lancamento(novas);
      });

  // ---------- vendas ----------

  /// Venda do PDV. O preço vem do cadastro, nunca do aparelho; se o total que o
  /// vendedor viu ([totalEsperado]) não bate, recusa para ele conferir.
  Future<Map<String, dynamic>> vender(Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final c = _caixaAberto(corpo['caixaId']);
        final edicao = store.buscar(colEdicoes, c['edicaoId'] as String);
        final forma = corpo['forma'];
        if (!formas.containsKey(forma)) throw const FormatException('Escolha a forma de pagamento.');
        if (corpo['avulsa'] == true) return _venderAvulsa(c, forma as String, corpo, por: por);
        final pedidos = corpo['itens'];
        if (pedidos is! List || pedidos.isEmpty || pedidos.length > 200) throw const FormatException('O carrinho está vazio.');
        final quantidades = <String, int>{};
        for (final p in pedidos) {
          if (p is! Map || p['itemId'] is! String) throw const FormatException('Item inválido no carrinho.');
          quantidades[p['itemId'] as String] =
              (quantidades[p['itemId']] ?? 0) + _inteiro(p['quantidade'] ?? 1, 'Quantidade', minimo: 1);
        }
        final em = _agoraIso();
        final vendaId = novoId();
        final linhas = <Map<String, dynamic>>[];
        final antes = <Map<String, dynamic>>[];
        final depois = <Map<String, dynamic>>[];
        var total = 0;
        for (final MapEntry(key: id, value: qtd) in quantidades.entries) {
          final i = item(id);
          final disponivel = i['quantidade'] as int;
          if (disponivel < qtd) {
            throw StateError(disponivel == 0
                ? '${i['codigo']} · ${i['nome']} não está mais disponível.'
                : '${i['codigo']} · ${i['nome']}: só há $disponivel.');
          }
          final preco = i['precoCentavos'] as int;
          final (preco: precoFinal, :promocao) = precoAgora(i, edicao);
          total += precoFinal * qtd;
          linhas.add({'itemId': id, 'codigo': i['codigo'], 'nome': i['nome'], 'categoria': i['categoria'],
            'quantidade': qtd, 'precoCentavos': preco, 'precoFinalCentavos': precoFinal, if (promocao != null) 'promocao': promocao});
          antes.add(i);
          depois.add(_comMovimento(i, {'tipo': 'venda', 'quantidade': -qtd, 'vendaId': vendaId, 'em': em, 'por': por}));
        }
        final esperado = corpo['totalEsperado'];
        if (esperado != null && esperado != total) {
          throw StateError('O preço de algum item mudou: o total certo é ${_reais(total)}. Confira e confirme de novo.');
        }
        int? recebido, troco;
        if (forma == 'dinheiro' && corpo['recebidoCentavos'] != null) {
          recebido = _inteiro(corpo['recebidoCentavos'], 'Valor recebido', maximo: precoMaximo);
          if (recebido < total) throw const FormatException('O valor recebido é menor que o total.');
          troco = recebido - total;
        }
        final numero = _proximoNumeroVenda();
        final venda = {
          'id': vendaId, 'numero': numero, 'edicaoId': c['edicaoId'], 'caixaId': c['id'],
          'itens': linhas, 'totalCentavos': total, 'forma': forma,
          if (recebido != null) 'recebidoCentavos': recebido, if (troco != null) 'trocoCentavos': troco,
          'vendedor': por, 'em': em, 'cancelada': false,
        };
        await store.salvarVarios(colItens, depois);
        try {
          await store.salvar(colVendas, venda);
        } catch (_) {
          // Sem a venda gravada, o estoque volta ao que era (tudo roda na fila do Bazar).
          await store.salvarVarios(colItens, antes);
          rethrow;
        }
        return venda;
      });

  int _proximoNumeroVenda() =>
      store.listar(colVendas).fold<int>(0, (m, v) => (v['numero'] as int) > m ? v['numero'] as int : m) + 1;

  /// Venda só com valor (peça sem etiqueta, sacola de roupas): não mexe no estoque.
  Future<Map<String, dynamic>> _venderAvulsa(Map<String, dynamic> c, String forma, Map<String, dynamic> corpo,
      {required String por}) async {
    final total = _inteiro(corpo['valorCentavos'], 'Valor da venda', minimo: 1, maximo: precoMaximo);
    int? recebido, troco;
    if (forma == 'dinheiro' && corpo['recebidoCentavos'] != null) {
      recebido = _inteiro(corpo['recebidoCentavos'], 'Valor recebido', maximo: precoMaximo);
      if (recebido < total) throw const FormatException('O valor recebido é menor que o total.');
      troco = recebido - total;
    }
    final venda = {
      'id': novoId(), 'numero': _proximoNumeroVenda(), 'edicaoId': c['edicaoId'], 'caixaId': c['id'],
      'avulsa': true, 'descricao': _texto(corpo['descricao'], 'O que foi vendido', maximo: 120),
      'itens': <Map<String, dynamic>>[], 'totalCentavos': total, 'forma': forma,
      if (recebido != null) 'recebidoCentavos': recebido, if (troco != null) 'trocoCentavos': troco,
      'vendedor': por, 'em': _agoraIso(), 'cancelada': false,
    };
    await store.salvar(colVendas, venda);
    return venda;
  }

  /// Desfaz uma venda (erro de digitação, cliente desistiu): os itens voltam ao estoque.
  Future<Map<String, dynamic>> cancelarVenda(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final venda = store.buscar(colVendas, id) ?? (throw const NaoEncontrado('Venda não encontrada.'));
        if (venda['cancelada'] == true) throw StateError('Esta venda já foi cancelada.');
        _caixaAberto(venda['caixaId']);
        final motivo = _texto(corpo['motivo'], 'Motivo do cancelamento', maximo: 200, obrigatorio: true);
        final em = _agoraIso();
        final itens = <Map<String, dynamic>>[];
        for (final linha in venda['itens'] as List) {
          final i = store.buscar(colItens, linha['itemId'] as String);
          if (i == null) continue; // item excluído depois: não há estoque para devolver
          itens.add(_comMovimento(i, {'tipo': 'estorno', 'quantidade': linha['quantidade'], 'vendaId': id,
            'observacao': motivo, 'em': em, 'por': por}));
        }
        if (itens.isNotEmpty) await store.salvarVarios(colItens, itens);
        final doc = {...venda, 'cancelada': true, 'canceladaEm': em, 'canceladaPor': por, 'motivoCancelamento': motivo};
        await store.salvar(colVendas, doc);
        return doc;
      });

  /// Tudo o que o celular do caixa precisa, enxuto: edição, caixas abertos e itens à venda.
  Map<String, dynamic> pdv({String? caixaId}) {
    final edicao = _edicaoAberta();
    return {
      'edicao': edicao == null ? null : {'id': edicao['id'], 'nome': edicao['nome']},
      'caixas': [
        for (final c in store.listar(colCaixas))
          if (c['estado'] == 'aberto') {'id': c['id'], 'nome': c['nome'], 'abertoPor': c['abertoPor']},
      ],
      'itens': [
        for (final i in store.listar(colItens))
          if ((i['quantidade'] as int) > 0)
            {
              for (final k in ['id', 'numero', 'codigo', 'nome', 'categoria', 'tipo', 'quantidade']) k: i[k],
              ...() {
                final (:preco, :promocao) = precoAgora(i, edicao);
                return {'precoCentavos': preco, 'precoOriginalCentavos': i['precoCentavos'], if (promocao != null) 'promocao': promocao};
              }(),
            },
      ],
      'promocoes': [for (final p in promocoesVigentes(edicao)) {'nome': p['nome'], 'categoria': p['categoria'], 'fim': p['fim']}],
      if (caixaId != null) 'vendas': vendasDoCaixa(caixaId).take(15).toList(),
    };
  }

  // ---------- promoções ----------

  String _agoraLocal() => _agora().toIso8601String().substring(0, 16);

  static String _dataHora(Object? v, String campo) {
    final s = _texto(v, campo, maximo: 16, obrigatorio: true);
    final d = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$').hasMatch(s) ? DateTime.tryParse(s) : null;
    if (d == null || d.toIso8601String().substring(0, 16) != s) throw FormatException('$campo inválido.');
    return s;
  }

  List<Map<String, dynamic>> promocoesVigentes(Map<String, dynamic>? edicao) {
    if (edicao == null || edicao['estado'] != 'aberta') return const [];
    final agora = _agoraLocal();
    return [
      for (final p in (edicao['promocoes'] as List? ?? const []).cast<Map<String, dynamic>>())
        if ((p['inicio'] as String).compareTo(agora) <= 0 && agora.compareTo(p['fim'] as String) < 0) p,
    ];
  }

  /// Preço do item agora: o do cadastro ou o da melhor promoção vigente da edição aberta.
  ({int preco, String? promocao}) precoAgora(Map<String, dynamic> item, Map<String, dynamic>? edicao) {
    final base = item['precoCentavos'] as int;
    var melhor = base;
    String? nome;
    for (final p in promocoesVigentes(edicao)) {
      if ((p['categoria'] as String).isNotEmpty && p['categoria'] != item['categoria']) continue;
      final valor = p['valor'] as int;
      final preco = p['tipo'] == 'percentual' ? (base * (100 - valor) + 50) ~/ 100 : (valor < base ? valor : base);
      if (preco < melhor) {
        melhor = preco;
        nome = p['nome'] as String;
      }
    }
    return (preco: melhor, promocao: nome);
  }

  Future<Map<String, dynamic>> criarPromocao(String edicaoId, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final e = store.buscar(colEdicoes, edicaoId) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        final atuais = (e['promocoes'] as List? ?? const []);
        if (atuais.length >= 30) throw StateError('Esta edição já tem 30 promoções. Apague as antigas antes.');
        final tipo = corpo['tipo'];
        if (!tiposPromocao.contains(tipo)) throw const FormatException('Escolha o tipo de desconto.');
        final valor = tipo == 'percentual'
            ? _inteiro(corpo['valor'], 'Desconto (%)', minimo: 1, maximo: 90)
            : _preco(corpo['valor']);
        final inicio = _dataHora(corpo['inicio'], 'Início');
        final fim = _dataHora(corpo['fim'], 'Fim');
        if (fim.compareTo(inicio) <= 0) throw const FormatException('O fim da promoção precisa ser depois do início.');
        final promocao = {
          'id': novoId(), 'nome': _texto(corpo['nome'], 'Nome da promoção', maximo: 60, obrigatorio: true),
          'categoria': _texto(corpo['categoria'], 'Categoria', maximo: 40), 'tipo': tipo, 'valor': valor,
          'inicio': inicio, 'fim': fim, 'criadoPor': por, 'criadoEm': _agoraIso(),
        };
        await store.salvar(colEdicoes, {...e, 'promocoes': [...atuais, promocao]});
        return promocao;
      });

  Future<void> excluirPromocao(String edicaoId, String promocaoId) => _serial(() async {
        final e = store.buscar(colEdicoes, edicaoId) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        final atuais = (e['promocoes'] as List? ?? const []);
        if (!atuais.any((p) => p['id'] == promocaoId)) throw const NaoEncontrado('Promoção não encontrada.');
        await store.salvar(colEdicoes, {...e, 'promocoes': [for (final p in atuais) if (p['id'] != promocaoId) p]});
      });

  // ---------- relatórios ----------

  /// Período de uma edição para baixas: do início dela até o início da próxima (sobras
  /// doadas depois do bazar entram nesta edição). Doações: depois do fim da anterior até o fim desta.
  ({String baixasDe, String? baixasAte, String? doacoesDe, String doacoesAte}) _periodo(Map<String, dynamic> e) {
    final todas = [...store.listar(colEdicoes)]..sort((a, b) => (a['inicio'] as String).compareTo(b['inicio'] as String));
    final i = todas.indexWhere((x) => x['id'] == e['id']);
    return (
      baixasDe: e['inicio'] as String,
      baixasAte: i + 1 < todas.length ? todas[i + 1]['inicio'] as String : null,
      doacoesDe: i > 0 ? todas[i - 1]['fim'] as String : null,
      doacoesAte: e['fim'] as String,
    );
  }

  static List<Map<String, dynamic>> _ranking(Map<String, Map<String, dynamic>> grupos) =>
      grupos.values.toList()..sort((a, b) => (b['totalCentavos'] as int).compareTo(a['totalCentavos'] as int));

  Map<String, dynamic> _somar(Map<String, Map<String, dynamic>> grupos, String chave, Map<String, dynamic> base, int total, int qtd) {
    final g = grupos.putIfAbsent(chave, () => {...base, 'quantidade': 0, 'totalCentavos': 0});
    g['quantidade'] = (g['quantidade'] as int) + qtd;
    g['totalCentavos'] = (g['totalCentavos'] as int) + total;
    return g;
  }

  static const semEtiqueta = 'Sem etiqueta (só valor)';

  Map<String, dynamic> relatorio(String edicaoId) {
    final e = store.buscar(colEdicoes, edicaoId) ?? (throw const NaoEncontrado('Edição não encontrada.'));
    final vendas = [for (final v in store.listar(colVendas)) if (v['edicaoId'] == edicaoId) v];
    final ativas = [for (final v in vendas) if (v['cancelada'] != true) v];
    final porForma = {for (final f in formas.keys) f: 0};
    final categorias = <String, Map<String, dynamic>>{};
    final itens = <String, Map<String, dynamic>>{};
    final vendedores = <String, Map<String, dynamic>>{};
    final dias = <String, Map<String, dynamic>>{};
    final horas = <String, Map<String, dynamic>>{};
    final promocoes = <String, Map<String, dynamic>>{};
    var total = 0, pecas = 0, descontos = 0;
    for (final v in ativas) {
      final t = v['totalCentavos'] as int;
      total += t;
      porForma[v['forma'] as String] = porForma[v['forma']]! + t;
      final em = v['em'] as String;
      _somar(vendedores, v['vendedor'] as String, {'vendedor': v['vendedor']}, t, 1);
      _somar(dias, em.substring(0, 10), {'dia': em.substring(0, 10)}, t, 1);
      _somar(horas, em.substring(11, 13), {'hora': int.parse(em.substring(11, 13))}, t, 1);
      if (v['avulsa'] == true) _somar(categorias, semEtiqueta, {'categoria': semEtiqueta}, t, 1);
      for (final l in (v['itens'] as List).cast<Map<String, dynamic>>()) {
        final qtd = l['quantidade'] as int;
        final unit = (l['precoFinalCentavos'] ?? l['precoCentavos']) as int;
        pecas += qtd;
        descontos += ((l['precoCentavos'] as int) - unit) * qtd;
        _somar(categorias, l['categoria'] as String? ?? 'Sem categoria', {'categoria': l['categoria'] ?? 'Sem categoria'}, unit * qtd, qtd);
        _somar(itens, l['itemId'] as String, {'codigo': l['codigo'], 'nome': l['nome']}, unit * qtd, qtd);
        if (l['promocao'] != null) {
          final g = _somar(promocoes, l['promocao'] as String, {'promocao': l['promocao'], 'descontoCentavos': 0}, unit * qtd, qtd);
          g['descontoCentavos'] = (g['descontoCentavos'] as int) + ((l['precoCentavos'] as int) - unit) * qtd;
        }
      }
    }
    final caixas = [
      for (final c in store.listar(colCaixas))
        if (c['edicaoId'] == edicaoId)
          {
            'nome': c['nome'], 'estado': c['estado'], 'abertoEm': c['abertoEm'], 'abertoPor': c['abertoPor'],
            'totalCentavos': resumoCaixa(c)['totalCentavos'],
            if (c['fechamento'] != null) ...{
              'fechadoEm': c['fechamento']['em'], 'fechadoPor': c['fechamento']['por'],
              'contadoCentavos': c['fechamento']['contadoCentavos'], 'diferencaCentavos': c['fechamento']['diferencaCentavos'],
            },
          },
    ]..sort((a, b) => (a['abertoEm'] as String).compareTo(b['abertoEm'] as String));
    final periodo = _periodo(e);
    final baixas = <String, Map<String, dynamic>>{};
    for (final i in store.listar(colItens)) {
      for (final m in (i['movimentos'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        if (m['tipo'] != 'baixa') continue;
        final dia = (m['em'] as String).substring(0, 10);
        if (dia.compareTo(periodo.baixasDe) < 0 || (periodo.baixasAte != null && dia.compareTo(periodo.baixasAte!) >= 0)) continue;
        final qtd = -(m['quantidade'] as int);
        _somar(baixas, m['motivo'] as String, {'motivo': motivosBaixa[m['motivo']] ?? m['motivo']},
            qtd * (i['precoCentavos'] as int), qtd);
      }
    }
    final doacoes = [
      for (final d in store.listar(colDoacoes))
        if ((periodo.doacoesDe == null || (d['data'] as String).compareTo(periodo.doacoesDe!) > 0) &&
            (d['data'] as String).compareTo(periodo.doacoesAte) <= 0) d,
    ];
    final disponiveis = [for (final i in store.listar(colItens)) if ((i['quantidade'] as int) > 0) i];
    final todas = [...store.listar(colEdicoes)]..sort((a, b) => (a['inicio'] as String).compareTo(b['inicio'] as String));
    return {
      'edicao': {for (final k in ['id', 'nome', 'inicio', 'fim', 'local', 'estado']) k: e[k]},
      'totalCentavos': total,
      'vendas': ativas.length,
      'canceladas': vendas.length - ativas.length,
      'ticketMedioCentavos': ativas.isEmpty ? 0 : (total / ativas.length).round(),
      'pecasVendidas': pecas,
      'descontosCentavos': descontos,
      'porForma': porForma,
      'porCategoria': _ranking(categorias),
      'maisVendidos': _ranking(itens).take(15).toList(),
      'porVendedor': _ranking(vendedores),
      'porDia': dias.values.toList()..sort((a, b) => (a['dia'] as String).compareTo(b['dia'] as String)),
      'porHora': horas.values.toList()..sort((a, b) => (a['hora'] as int).compareTo(b['hora'] as int)),
      'promocoes': _ranking(promocoes),
      'caixas': caixas,
      'diferencaCaixasCentavos': caixas.fold<int>(0, (s, c) => s + (c['diferencaCentavos'] as int? ?? 0)),
      'baixas': _ranking(baixas),
      'doacoes': {'quantidade': doacoes.length, 'itens': store.listar(colItens).where((i) => doacoes.any((d) => d['id'] == i['doacaoId'])).length},
      'estoqueHoje': {
        'pecas': disponiveis.fold<int>(0, (s, i) => s + (i['quantidade'] as int)),
        'valorCentavos': disponiveis.fold<int>(0, (s, i) => s + (i['quantidade'] as int) * (i['precoCentavos'] as int)),
      },
      'comparativo': [
        for (final x in todas)
          () {
            final vs = store.listar(colVendas).where((v) => v['edicaoId'] == x['id'] && v['cancelada'] != true).toList();
            final t = vs.fold<int>(0, (s, v) => s + (v['totalCentavos'] as int));
            return {'id': x['id'], 'nome': x['nome'], 'inicio': x['inicio'], 'totalCentavos': t, 'vendas': vs.length,
              'ticketMedioCentavos': vs.isEmpty ? 0 : (t / vs.length).round()};
          }(),
      ],
    };
  }

  /// Painel de entrada do Bazar: a edição atual (aberta ou a próxima), o dia de hoje,
  /// o que precisa de atenção e a equipe de hoje. Os valores em dinheiro só vão para
  /// quem cuida do caixa ou vê relatórios ([comValores]).
  Map<String, dynamic> resumo({required bool comValores}) {
    final e = edicaoAtual();
    final agora = _agoraLocal();
    final hoje = agora.substring(0, 10);
    final itens = store.listar(colItens);
    final disponiveis = [for (final i in itens) if ((i['quantidade'] as int) > 0) i];
    final atencao = <Map<String, String>>[];
    void avisar(String tipo, String texto, String nivel) => atencao.add({'tipo': tipo, 'texto': texto, 'nivel': nivel});

    // Estoque: produtos com quantidade acabando ou esgotados (bolo, livro).
    final produtos = [for (final i in itens) if (i['tipo'] == 'quantidade' && i['situacao'] != 'baixado') i]
      ..sort((a, b) => (a['quantidade'] as int).compareTo(b['quantidade'] as int));
    for (final i in produtos) {
      final q = i['quantidade'] as int;
      if (q > 3) continue;
      avisar('estoque', q == 0 ? '${i['nome']} esgotou' : '${i['nome']} está acabando ($q ${q == 1 ? 'restante' : 'restantes'})',
          q == 0 ? 'alerta' : 'aviso');
    }
    final semEtiqueta = disponiveis.where((i) => i['etiquetaImpressa'] != true).length;
    if (semEtiqueta > 0) {
      avisar('etiquetas', '$semEtiqueta ${semEtiqueta == 1 ? 'peça ainda sem etiqueta' : 'peças ainda sem etiqueta'}', 'primaria');
    }
    final semAgradecer =
        store.listar(colDoacoes).where((d) => d['agradecido'] != true && '${d['telefone'] ?? ''}'.isNotEmpty).length;
    if (semAgradecer > 0) {
      avisar('doacoes', '$semAgradecer ${semAgradecer == 1 ? 'doação espera' : 'doações esperam'} o agradecimento', 'primaria');
    }

    Map<String, dynamic>? vendasHojeResumo;
    final equipeHoje = <Map<String, dynamic>>[];
    var doacoesEdicao = (quantidade: 0, itens: 0);
    if (e != null) {
      final turnos = (e['turnos'] as List? ?? const []).cast<Map<String, dynamic>>();
      final abertos = [for (final c in store.listar(colCaixas)) if (c['estado'] == 'aberto' && c['edicaoId'] == e['id']) c];
      if (e['estado'] == 'aberta' && abertos.isEmpty) {
        avisar('caixa', 'Nenhum caixa aberto: o PDV só registra vendas depois de abrir um', 'alerta');
      }
      // Turnos de hoje e de amanhã sem ninguém escalado.
      final amanha = _iso(_agora().add(const Duration(days: 1)));
      for (final t in turnos) {
        final dia = t['dia'] as String;
        if ((dia == hoje || dia == amanha) && (t['pessoas'] as List).isEmpty) {
          avisar('equipe', '${dia == hoje ? 'Hoje' : 'Amanhã'}, ${t['inicio']}–${t['fim']}: ninguém em ${t['funcao']}', 'alerta');
        }
      }
      for (final p in (e['promocoes'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        final ini = p['inicio'] as String;
        if (ini.compareTo(agora) <= 0) continue;
        final quando = ini.substring(0, 10) == hoje ? 'hoje' : 'em ${ini.substring(8, 10)}/${ini.substring(5, 7)}';
        avisar('promocao', '"${p['nome']}" começa $quando às ${ini.substring(11, 16)}', '');
      }

      final vendasHoje = [
        for (final v in store.listar(colVendas))
          if (v['edicaoId'] == e['id'] && v['cancelada'] != true && (v['em'] as String).startsWith(hoje)) v,
      ];
      for (final t in turnos) {
        if (t['dia'] != hoje) continue;
        final de = '${hoje}T${t['inicio']}', ate = '${hoje}T${t['fim']}';
        equipeHoje.add({
          for (final k in ['inicio', 'fim', 'funcao', 'pessoas']) k: t[k],
          'agora': de.compareTo(agora) <= 0 && agora.compareTo(ate) < 0,
          'vendas': vendasHoje.where((v) {
            final em = (v['em'] as String).substring(0, 16);
            return em.compareTo(de) >= 0 && em.compareTo(ate) < 0;
          }).length,
        });
      }
      if (comValores) {
        final horas = <int, Map<String, dynamic>>{};
        var total = 0, pecas = 0;
        for (final v in vendasHoje) {
          final t = v['totalCentavos'] as int;
          final hora = int.parse((v['em'] as String).substring(11, 13));
          total += t;
          pecas += (v['itens'] as List).fold<int>(0, (s, l) => s + (l['quantidade'] as int));
          final h = horas.putIfAbsent(hora, () => {'hora': hora, 'quantidade': 0, 'totalCentavos': 0});
          h['quantidade'] = (h['quantidade'] as int) + 1;
          h['totalCentavos'] = (h['totalCentavos'] as int) + t;
        }
        vendasHojeResumo = {
          'totalCentavos': total,
          'vendas': vendasHoje.length,
          'pecas': pecas,
          'ticketMedioCentavos': vendasHoje.isEmpty ? 0 : (total / vendasHoje.length).round(),
          'porHora': horas.values.toList()..sort((a, b) => (a['hora'] as int).compareTo(b['hora'] as int)),
          'caixasAbertos': [
            for (final c in abertos)
              {'nome': c['nome'], 'abertoPor': c['abertoPor'], 'abertoEm': c['abertoEm'], 'totalCentavos': resumoCaixa(c)['totalCentavos']},
          ],
        };
      }
      final periodo = _periodo(e);
      final doacoes = {
        for (final d in store.listar(colDoacoes))
          if ((periodo.doacoesDe == null || (d['data'] as String).compareTo(periodo.doacoesDe!) > 0) &&
              (d['data'] as String).compareTo(periodo.doacoesAte) <= 0)
            d['id'],
      };
      doacoesEdicao = (quantidade: doacoes.length, itens: itens.where((i) => doacoes.contains(i['doacaoId'])).length);
    }
    const ordem = {'alerta': 0, 'aviso': 1, 'primaria': 2, '': 3};
    atencao.sort((a, b) => ordem[a['nivel']]!.compareTo(ordem[b['nivel']]!));
    return {
      'edicao': e == null ? null : {for (final k in ['id', 'nome', 'inicio', 'fim', 'horario', 'local', 'estado']) k: e[k] ?? ''},
      'hoje': hoje,
      'vendasHoje': vendasHojeResumo,
      'estoque': {
        'pecas': disponiveis.fold<int>(0, (s, i) => s + (i['quantidade'] as int)),
        'itens': disponiveis.length,
        'categorias': disponiveis.map((i) => i['categoria']).toSet().length,
      },
      'doacoes': {'quantidade': doacoesEdicao.quantidade, 'itens': doacoesEdicao.itens},
      'atencao': atencao.take(12).toList(),
      'equipeHoje': equipeHoje,
    };
  }

  /// Uma linha por item vendido, para planilha.
  String relatorioCsv(String edicaoId) {
    if (store.buscar(colEdicoes, edicaoId) == null) throw const NaoEncontrado('Edição não encontrada.');
    final caixas = {for (final c in store.listar(colCaixas)) c['id']: c['nome']};
    String celula(Object? v, int coluna) => celulaCsv(v, sempreAspas: true, numerico: {0, 9, 10, 11, 13}.contains(coluna));
    String dinheiro(int c) => '${c ~/ 100},${(c.abs() % 100).toString().padLeft(2, '0')}';
    final linhas = [
      ['Venda', 'Data', 'Hora', 'Caixa', 'Vendedor', 'Forma', 'Código', 'Item', 'Categoria', 'Quantidade', 'Preço', 'Preço pago',
        'Promoção', 'Total', 'Situação'],
    ];
    final vendas = [for (final v in store.listar(colVendas)) if (v['edicaoId'] == edicaoId) v]
      ..sort((a, b) => (a['numero'] as int).compareTo(b['numero'] as int));
    for (final v in vendas) {
      final em = v['em'] as String;
      if (v['avulsa'] == true) {
        final t = v['totalCentavos'] as int;
        linhas.add([
          '${v['numero']}', '${em.substring(8, 10)}/${em.substring(5, 7)}/${em.substring(0, 4)}', em.substring(11, 16),
          '${caixas[v['caixaId']] ?? ''}', '${v['vendedor']}', formas[v['forma']] ?? '', '',
          '${(v['descricao'] as String? ?? '').isEmpty ? 'Venda sem etiqueta' : v['descricao']}', semEtiqueta, '1',
          dinheiro(t), dinheiro(t), '', dinheiro(t), v['cancelada'] == true ? 'cancelada' : 'ok',
        ]);
      }
      for (final l in (v['itens'] as List).cast<Map<String, dynamic>>()) {
        final unit = (l['precoFinalCentavos'] ?? l['precoCentavos']) as int;
        linhas.add([
          '${v['numero']}', '${em.substring(8, 10)}/${em.substring(5, 7)}/${em.substring(0, 4)}', em.substring(11, 16),
          '${caixas[v['caixaId']] ?? ''}', '${v['vendedor']}', formas[v['forma']] ?? '', '${l['codigo']}', '${l['nome']}',
          '${l['categoria'] ?? ''}', '${l['quantidade']}', dinheiro(l['precoCentavos'] as int), dinheiro(unit),
          '${l['promocao'] ?? ''}', dinheiro(unit * (l['quantidade'] as int)), v['cancelada'] == true ? 'cancelada' : 'ok',
        ]);
      }
    }
    // Ponto e vírgula e BOM: o Excel em português abre direto, com acentos.
    return '﻿${linhas.map((l) => l.indexed.map((c) => celula(c.$2, c.$1)).join(';')).join('\r\n')}\r\n';
  }

  // ---------- prestação de contas e caixa do Bazar ----------

  /// Contas de uma edição: vendas somadas por forma, vales, dinheiro em espécie e a
  /// parte que fica para o caixa do Bazar. Caixa ainda aberto entra pelo que deveria ter.
  Map<String, dynamic> _contasEdicao(Map<String, dynamic> e) {
    final id = e['id'];
    final caixas = [for (final c in store.listar(colCaixas)) if (c['edicaoId'] == id) c]
      ..sort((a, b) => (a['abertoEm'] as String).compareTo(b['abertoEm'] as String));
    final porForma = {for (final f in formas.keys) f: {'vendas': 0, 'totalCentavos': 0}};
    var vendido = 0, qtd = 0, canceladas = 0, avulsasQtd = 0, avulsasTotal = 0;
    final lancamentosContados = <String>{};
    for (final v in store.listar(colVendas)) {
      if (v['edicaoId'] != id) continue;
      if (v['cancelada'] == true) {
        canceladas++;
        continue;
      }
      final t = v['totalCentavos'] as int;
      final f = porForma[v['forma']]!;
      f['vendas'] = f['vendas']! + 1;
      f['totalCentavos'] = f['totalCentavos']! + t;
      vendido += t;
      // Um lançamento de totais do dia (até 3 vendas, uma por forma) conta como uma venda só.
      if (v['lancamentoId'] is! String || lancamentosContados.add(v['lancamentoId'] as String)) qtd++;
      if (v['avulsa'] == true) {
        avulsasQtd++;
        avulsasTotal += t;
      }
    }
    final vales = <Map<String, dynamic>>[];
    var anulados = 0, troco = 0, sangrias = 0, suprimentos = 0, contado = 0, diferenca = 0;
    final abertos = <String>[];
    for (final c in caixas) {
      troco += c['trocoCentavos'] as int;
      for (final m in (c['movimentos'] as List).cast<Map<String, dynamic>>()) {
        switch (m['tipo']) {
          case 'sangria':
            sangrias += m['valorCentavos'] as int;
          case 'suprimento':
            suprimentos += m['valorCentavos'] as int;
          case 'vale' when m['anulado'] == true:
            anulados++;
          case 'vale':
            vales.add({...m, 'caixa': c['nome'], 'categoriaNome': categoriasVale[m['categoria']] ?? 'Outro'});
        }
      }
      final fechamento = c['fechamento'] as Map<String, dynamic>?;
      if (fechamento == null) {
        abertos.add(c['nome'] as String);
        contado += resumoCaixa(c)['dinheiroEsperadoCentavos'] as int;
      } else {
        contado += fechamento['contadoCentavos'] as int;
        diferenca += fechamento['diferencaCentavos'] as int;
      }
    }
    vales.sort((a, b) => (a['em'] as String).compareTo(b['em'] as String));
    final totalVales = vales.fold<int>(0, (s, v) => s + (v['valorCentavos'] as int));
    final dinheiro = porForma['dinheiro']!['totalCentavos']!;
    final liquido = vendido - totalVales;
    final percentual = e['partePercentual'] as int? ?? 10;
    final base = e['parteBase'] as String? ?? 'faturamento';
    final baseValor = base == 'lucro' ? (liquido < 0 ? 0 : liquido) : vendido;
    final parte = (baseValor * percentual + 50) ~/ 100;
    // Todo o dinheiro em espécie que sai do Bazar (sangrias + gaveta no fim). Primeiro
    // repõe o troco do cofre; o resto é o apurado, de onde sai a parte do Bazar.
    final emEspecie = sangrias + contado;
    final trocoDevolvido = emEspecie < troco ? (emEspecie < 0 ? 0 : emEspecie) : troco;
    final apurado = emEspecie - trocoDevolvido;
    final parteEmDinheiro = parte < apurado ? parte : apurado;
    return {
      'modo': modoDe(e),
      'caixas': [
        for (final c in caixas)
          {'nome': c['nome'], 'estado': c['estado'], 'abertoPor': c['abertoPor'], 'abertoEm': c['abertoEm'],
            'fechadoEm': c['fechamento']?['em'], 'fechadoPor': c['fechamento']?['por']},
      ],
      'caixasAbertos': abertos,
      'porForma': porForma,
      'vendas': qtd,
      'canceladas': canceladas,
      'vendidoCentavos': vendido,
      'semEtiqueta': {'vendas': avulsasQtd, 'totalCentavos': avulsasTotal},
      'vales': vales,
      'valesAnulados': anulados,
      'valesCentavos': totalVales,
      'liquidoCentavos': liquido,
      'parte': {'percentual': percentual, 'base': base, 'baseTexto': basesParte[base], 'baseCentavos': baseValor, 'valorCentavos': parte},
      'repasseIgrejaCentavos': liquido - parte,
      'dinheiro': {
        'trocoCentavos': troco, 'vendasCentavos': dinheiro, 'suprimentosCentavos': suprimentos, 'valesCentavos': totalVales,
        'sangriasCentavos': sangrias, 'esperadoCentavos': troco + dinheiro + suprimentos - totalVales - sangrias,
        'contadoCentavos': contado, 'diferencaCentavos': diferenca,
      },
      'destino': {
        'apuradoCentavos': apurado,
        'parteBazarCentavos': parteEmDinheiro,
        'tesoureiroCentavos': apurado - parteEmDinheiro,
        'trocoCentavos': trocoDevolvido,
        'trocoFaltaCentavos': troco - trocoDevolvido,
        'pixCentavos': porForma['pix']!['totalCentavos'],
        'cartaoCentavos': porForma['cartao']!['totalCentavos'],
        'parteFaltaCentavos': parte - parteEmDinheiro,
      },
    };
  }

  /// Prestação de contas de uma edição, para pastores e líderes assinarem.
  Map<String, dynamic> prestacaoContas(String edicaoId) {
    final e = store.buscar(colEdicoes, edicaoId) ?? (throw const NaoEncontrado('Edição não encontrada.'));
    final assinaturas = e['assinaturas'] as Map? ?? const {};
    return {
      'edicao': {for (final k in ['id', 'nome', 'inicio', 'fim', 'local', 'estado']) k: e[k]},
      ..._contasEdicao(e),
      'assinaturas': {for (final k in papeisAssinatura) k: assinaturas[k] as String? ?? ''},
      'saldoFundoCentavos': fundo()['saldoCentavos'],
    };
  }

  /// Caixa próprio do Bazar: a parte de cada edição mais as entradas, menos os gastos.
  Map<String, dynamic> fundo() {
    final edicoes = [...store.listar(colEdicoes)]..sort((a, b) => (a['inicio'] as String).compareTo(b['inicio'] as String));
    final partes = <Map<String, dynamic>>[];
    for (final e in edicoes) {
      final contas = _contasEdicao(e);
      final parte = contas['parte'] as Map<String, dynamic>;
      if (parte['valorCentavos'] == 0) continue;
      partes.add({'edicaoId': e['id'], 'nome': e['nome'], 'inicio': e['inicio'], 'percentual': parte['percentual'],
        'base': parte['base'], 'valorCentavos': parte['valorCentavos'], 'parcial': (contas['caixasAbertos'] as List).isNotEmpty});
    }
    final lancamentos = [...store.listar(colFundo)]..sort((a, b) => (b['data'] as String).compareTo(a['data'] as String));
    var saldo = partes.fold<int>(0, (s, p) => s + (p['valorCentavos'] as int));
    for (final l in lancamentos) {
      if (l['anulado'] == true) continue;
      saldo += (l['tipo'] == 'gasto' ? -1 : 1) * (l['valorCentavos'] as int);
    }
    return {'saldoCentavos': saldo, 'partes': partes.reversed.toList(), 'lancamentos': lancamentos};
  }

  /// Gasto do caixa do Bazar (araras, cabides...) ou entrada avulsa (saldo inicial, doação em dinheiro).
  Future<Map<String, dynamic>> lancarFundo(Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final tipo = corpo['tipo'];
        if (tipo != 'entrada' && tipo != 'gasto') throw const FormatException('Escolha entrada ou gasto.');
        final valor = _inteiro(corpo['valorCentavos'], 'Valor', minimo: 1, maximo: precoMaximo);
        final descricao = _texto(corpo['descricao'], 'Descrição', maximo: 160, obrigatorio: true);
        final data = _data(corpo['data'] ?? _agora().toIso8601String().substring(0, 10), 'Data');
        if (tipo == 'gasto') {
          final saldo = fundo()['saldoCentavos'] as int;
          if (valor > saldo) throw StateError('O caixa do Bazar tem só ${_reais(saldo < 0 ? 0 : saldo)}.');
        }
        final doc = {'id': novoId(), 'tipo': tipo, 'valorCentavos': valor, 'descricao': descricao, 'data': data,
          'anulado': false, 'em': _agoraIso(), 'por': por};
        await store.salvar(colFundo, doc);
        return doc;
      });

  Future<Map<String, dynamic>> anularLancamentoFundo(String id, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final atual = store.buscar(colFundo, id) ?? (throw const NaoEncontrado('Lançamento não encontrado.'));
        if (atual['anulado'] == true) throw StateError('Este lançamento já foi anulado.');
        final doc = {...atual, 'anulado': true, 'anuladoEm': _agoraIso(), 'anuladoPor': por,
          'motivoAnulacao': _texto(corpo['motivo'], 'Motivo', maximo: 200, obrigatorio: true)};
        await store.salvar(colFundo, doc);
        return doc;
      });


  // ---------- fotos e vitrine ----------

  /// Troca a foto do item; devolve o nome da anterior (para apagar o arquivo).
  Future<String?> definirFoto(String id, String? nome) => _serial(() async {
        final atual = item(id);
        await store.salvar(colItens, {...atual, 'foto': nome});
        return atual['foto'] as String?;
      });

  /// Foto que a vitrine pública pode mostrar: de um item em destaque e à venda.
  bool fotoPublica(String nome) => vitrine() != null &&
      store.listar(colItens).any((i) => i['foto'] == nome && i['destaque'] == true && (i['quantidade'] as int) > 0);

  /// O que a página pública /bazar mostra: a edição aberta (ou a próxima) e os destaques.
  Map<String, dynamic>? vitrine() {
    final e = edicaoAtual();
    if (e == null || e['mostrarNoSite'] == false) return null;
    final destaques = [
      for (final i in [...store.listar(colItens)]..sort((a, b) => (b['numero'] as int).compareTo(a['numero'] as int)))
        if (i['destaque'] == true && (i['quantidade'] as int) > 0) i,
    ].take(24);
    return {
      for (final k in ['nome', 'inicio', 'fim', 'horario', 'local', 'descricao', 'estado']) k: e[k] ?? '',
      'destaques': [
        for (final i in destaques)
          () {
            final (:preco, :promocao) = precoAgora(i, e);
            return {
              'nome': i['nome'], 'categoria': i['categoria'], 'precoCentavos': preco,
              if (promocao != null) ...{'precoOriginalCentavos': i['precoCentavos'], 'promocao': promocao},
              if (i['foto'] != null) 'foto': '/bazar/foto/${i['foto']}',
            };
          }(),
      ],
      'promocoes': [
        for (final p in (e['promocoes'] as List? ?? const []).cast<Map<String, dynamic>>())
          if (_agoraLocal().compareTo(p['fim'] as String) < 0)
            {'nome': p['nome'], 'categoria': p['categoria'], 'inicio': p['inicio'], 'fim': p['fim']},
      ],
    };
  }

  /// Slide da TV: a edição aberta, ou a próxima quando faltam até 21 dias.
  ({String titulo, String texto})? slideTv() {
    final e = edicaoAtual();
    if (e == null || e['mostrarNaTv'] == false) return null;
    final hoje = _agoraLocal().substring(0, 10);
    final limite = Bazar._iso(_agora().add(const Duration(days: 21)));
    if (e['estado'] != 'aberta' && ((e['inicio'] as String).compareTo(limite) > 0 || (e['fim'] as String).compareTo(hoje) < 0)) {
      return null;
    }
    String data(String iso) => '${iso.substring(8, 10)}/${iso.substring(5, 7)}';
    final quando = e['inicio'] == e['fim'] ? data(e['inicio'] as String) : '${data(e['inicio'] as String)} a ${data(e['fim'] as String)}';
    final partes = [
      e['estado'] == 'aberta' ? 'Acontecendo agora' : quando,
      if ((e['horario'] as String? ?? '').isNotEmpty) e['horario'],
      if ((e['local'] as String? ?? '').isNotEmpty) e['local'],
    ];
    return (titulo: e['nome'] as String, texto: '${partes.join(' · ')}. Aponte a câmera para ver os destaques.');
  }

  // ---------- equipe (turnos de voluntários) ----------

  static String _hora(Object? v, String campo) {
    final s = _texto(v, campo, maximo: 5, obrigatorio: true);
    final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(s);
    if (m == null) throw FormatException('$campo inválido (use 08:00).');
    return s;
  }

  /// Substitui os turnos da edição. Cada turno: dia, início, fim, função e as pessoas (nomes).
  Future<Map<String, dynamic>> salvarTurnos(String edicaoId, Map<String, dynamic> corpo, {required String por}) => _serial(() async {
        final e = store.buscar(colEdicoes, edicaoId) ?? (throw const NaoEncontrado('Edição não encontrada.'));
        final lista = corpo['turnos'];
        if (lista is! List || lista.length > 80) throw const FormatException('Turnos inválidos.');
        final turnos = <Map<String, dynamic>>[];
        for (final t in lista) {
          if (t is! Map) throw const FormatException('Turno inválido.');
          final inicio = _hora(t['inicio'], 'Início do turno');
          final fim = _hora(t['fim'], 'Fim do turno');
          if (fim.compareTo(inicio) <= 0) throw const FormatException('O turno precisa terminar depois de começar.');
          final pessoas = t['pessoas'];
          if (pessoas is! List || pessoas.length > 15 || pessoas.any((x) => x is! String || x.trim().isEmpty || x.length > 80)) {
            throw const FormatException('Lista de pessoas do turno inválida.');
          }
          turnos.add({
            'id': t['id'] is String && (t['id'] as String).isNotEmpty ? t['id'] : novoId(),
            'dia': _data(t['dia'], 'Dia do turno'),
            'inicio': inicio,
            'fim': fim,
            'funcao': _texto(t['funcao'], 'Função', maximo: 40, obrigatorio: true),
            'pessoas': [for (final x in pessoas) (x as String).trim()],
          });
        }
        turnos.sort((a, b) => '${a['dia']}${a['inicio']}${a['funcao']}'.compareTo('${b['dia']}${b['inicio']}${b['funcao']}'));
        final doc = {...e, 'turnos': turnos, 'alteradoEm': _agoraIso(), 'alteradoPor': por};
        await store.salvar(colEdicoes, doc);
        return doc;
      });

  /// "2026-12-05" -> "05/12/2026".
  static String dataBr(String iso) => _dataBr(iso);

  static String _dataBr(String iso) => '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

  /// "R$ 1234,50" (para textos e para a auditoria).
  static String reais(int centavos) => _reais(centavos);

  static String _reais(int centavos) => 'R\$ ${centavos ~/ 100},${(centavos % 100).toString().padLeft(2, '0')}';

  /// Confere um documento do backup antes de restaurar.
  static void validarBackup(String colecao, Map<String, dynamic> doc) {
    final ok = doc['id'] is String && switch (colecao) {
      colEdicoes => doc['nome'] is String && doc['inicio'] is String && doc['fim'] is String && estadosEdicao.contains(doc['estado']),
      colItens => doc['numero'] is int && doc['codigo'] is String && tipos.contains(doc['tipo']) &&
          doc['precoCentavos'] is int && doc['quantidade'] is int && doc['movimentos'] is List,
      colDoacoes => doc['doador'] is String && doc['data'] is String,
      colCaixas => doc['nome'] is String && doc['trocoCentavos'] is int && {'aberto', 'fechado'}.contains(doc['estado']) &&
          doc['movimentos'] is List,
      colVendas => doc['numero'] is int && doc['caixaId'] is String && doc['totalCentavos'] is int &&
          formas.containsKey(doc['forma']) && doc['itens'] is List,
      colFundo => {'entrada', 'gasto'}.contains(doc['tipo']) && doc['valorCentavos'] is int && doc['data'] is String,
      _ => false,
    };
    if (!ok) throw const FormatException('Registro do Bazar inválido.');
  }
}
