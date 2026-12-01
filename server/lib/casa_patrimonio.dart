import 'auth.dart';
import 'gestao_casa.dart';
import 'patrimonio.dart';
import 'permissoes.dart';

/// Ponte entre tarefas e bens. O vínculo mora apenas na Casa; o Patrimônio
/// consulta por bem, sem duplicar tarefas ou conceder acesso ao restante da Casa.
class CasaPatrimonio {
  CasaPatrimonio({required this.casa, required this.patrimonio});

  final GestaoCasa casa;
  final Patrimonio patrimonio;

  void _exigirCasa(Conta conta) {
    if (!conta.pode(Permissao.gestaoCasa)) throw const AcessoPatrimonioNegado();
  }

  /// Só a identificação dos bens já autorizados ao leitor, nunca a ficha privada.
  List<Map<String, dynamic>> bens(Conta conta) {
    _exigirCasa(conta);
    if (!patrimonio.temAcesso(conta)) return [];
    return [
      for (final b in patrimonio.listar(conta)['bens'] as List)
        if (b['estado'] != 'baixado')
          {for (final k in ['id', 'codigo', 'nome', 'localAtual', 'ministerioId']) k: b[k]},
    ];
  }

  void _validarVinculo(Conta conta, Map<String, dynamic> corpo, Map<String, dynamic>? anterior) {
    if (!corpo.containsKey('bemId')) return;
    final valor = corpo['bemId'];
    if (valor != null && valor is! String) throw const FormatException('Bem inválido.');
    final id = (valor as String? ?? '').trim();
    // A equipe pode executar/editar uma tarefa já recebida sem ganhar acesso
    // patrimonial. Só a escolha de outro bem exige autorização patrimonial.
    if (id.isEmpty || id == anterior?['bemId']) return;
    if (id.length > 120) throw const FormatException('Bem inválido.');
    final bem = patrimonio.obter(conta, id);
    if (bem['estado'] == 'baixado') throw const FormatException('Bem baixado não aceita novas tarefas.');
  }

  Future<Map<String, dynamic>> criar(Conta conta, Map<String, dynamic> corpo, {bool rotina = false}) =>
      patrimonio.store.serializarPatrimonio(() async {
        _exigirCasa(conta);
        _validarVinculo(conta, corpo, null);
        return rotina ? casa.criarRotina(corpo, por: conta.nome) : casa.criarTarefa(corpo, por: conta.nome);
      });

  Future<Map<String, dynamic>> editar(Conta conta, String id, Map<String, dynamic> corpo, {bool rotina = false}) =>
      patrimonio.store.serializarPatrimonio(() async {
        _exigirCasa(conta);
        final anterior = patrimonio.store.buscar('gestaoCasa', id);
        _validarVinculo(conta, corpo, anterior);
        return rotina ? casa.editarRotina(id, corpo, por: conta.nome) : casa.editarTarefa(id, corpo, por: conta.nome);
      });

  /// Gestor local solicita, mas não atribui executor, conclui ou administra a Casa.
  Future<Map<String, dynamic>> solicitar(Conta conta, String bemId, Map<String, dynamic> corpo) =>
      patrimonio.store.serializarPatrimonio(() async {
        final bem = patrimonio.obter(conta, bemId);
        if (!patrimonio.podeGerir(conta, bem['ministerioId'] as String)) throw const AcessoPatrimonioNegado();
        if (bem['estado'] == 'baixado') throw const FormatException('Bem baixado não aceita novas tarefas.');
        final local = bem['localAtual'] as String;
        return casa.criarTarefa({
          'tipo': 'pendencia', 'bemId': bemId,
          'titulo': corpo['titulo'], 'prazo': corpo['prazo'],
          'prioridade': corpo['prioridade'] ?? 'normal', 'detalhes': corpo['detalhes'],
          'local': local.length > 100 ? local.substring(0, 100) : local,
        }, por: conta.nome);
      });

  /// Projeção de acompanhamento: não libera anexos privados nem rotas da Casa.
  List<Map<String, dynamic>> tarefas(Conta conta, String bemId) {
    patrimonio.obter(conta, bemId);
    final tarefas = [
      for (final t in casa.listar()['tarefas'] as List)
        if (t['bemId'] == bemId)
          {for (final k in ['id', 'bemId', 'tipo', 'titulo', 'estado', 'prioridade', 'prazo', 'responsavel',
            'detalhes', 'criadoEm', 'concluidaEm', 'executor', 'valor', 'valorEstimado', 'observacao'])
            if (t.containsKey(k)) k: t[k]},
    ];
    tarefas.sort((a, b) => (b['criadoEm'] as String).compareTo(a['criadoEm'] as String));
    return tarefas;
  }
}
