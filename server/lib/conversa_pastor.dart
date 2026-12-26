import 'dart:async';

import 'package:diako_core/diako_core.dart';

import 'store.dart';

/// Conversa entre a equipe (painel) e o tablet do pastor: uma só para todos que têm a permissão.
/// A tela mostra a do dia; tudo é apagado depois de [diasGuardados] dias.
class ConversaPastor {
  ConversaPastor(this._store, this._agora);

  final Store _store;
  final DateTime Function() _agora;

  static const colecao = 'conversaPastor';
  static const colConfig = 'configConversaPastor';
  static const diasGuardados = 30;
  static const maximoFrases = 20;

  static const frasesPadrao = [
    'Faltam 10 minutos',
    'Faltam 5 minutos',
    'Favor encerrar a ministração',
    'O culto começa em 5 min',
    'Microfone com problema',
    'Há um visitante para citar',
  ];

  // Uma alteração por vez: "chegou ao tablet" e "vista" mexem na mesma mensagem quase juntas.
  Future<void> _fila = Future.value();
  Timer? _limpeza;
  int _tablets = 0;

  bool get tabletConectado => _tablets > 0;

  void tabletEntrou() {
    if (++_tablets == 1) _store.avisar(colecao);
  }

  void tabletSaiu() {
    if (--_tablets == 0) _store.avisar(colecao);
  }

  List<String> get frases =>
      (_store.buscar(colConfig, 'geral')?['frases'] as List?)?.cast<String>() ?? frasesPadrao;

  Map<String, dynamic> estado() => {
        'tabletConectado': tabletConectado,
        'frases': frases,
        'mensagens': _doDia(),
      };

  /// As de hoje. Logo depois da meia-noite (culto da virada) ainda mostra as últimas 6 horas.
  List<Map<String, dynamic>> _doDia() {
    final agora = _agora();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final seisHoras = agora.subtract(const Duration(hours: 6));
    final desde = seisHoras.isBefore(hoje) ? seisHoras : hoje;
    return [
      for (final m in _store.listar(colecao))
        if (!DateTime.parse(m['criadoEm'] as String).isBefore(desde)) m,
    ];
  }

  /// Lança [FormatException] com a mensagem para a pessoa.
  Future<Map<String, dynamic>> enviar({
    required String texto,
    required bool doTablet,
    required bool urgente,
    required String autorId,
    required String autorNome,
  }) async {
    final t = _limpar(texto);
    if (t.isEmpty) throw const FormatException('Escreva a mensagem.');
    if (t.length > MensagemPastor.maximo) {
      throw const FormatException('Mensagem muito longa (até ${MensagemPastor.maximo} caracteres).');
    }
    final m = MensagemPastor(
      id: novoId(),
      texto: t,
      criadoEm: _agora(),
      doTablet: doTablet,
      urgente: urgente && !doTablet,
      autorId: autorId,
      autorNome: autorNome,
    ).toJson();
    await _store.salvar(colecao, m);
    return m;
  }

  /// O tablet recebeu estas mensagens.
  Future<void> marcarRecebidas(Iterable<String> ids) => _emFila(() async {
        final agora = _agora().toIso8601String();
        final novas = [
          for (final id in ids.toSet())
            if (_store.buscar(colecao, id) case final m? when m['doTablet'] != true && m['entregueEm'] == null)
              {...m, 'entregueEm': agora},
        ];
        if (novas.isNotEmpty) await _store.salvarVarios(colecao, novas);
      });

  /// O pastor tocou em Visto ou respondeu. Lança [NaoEncontrado].
  Future<Map<String, dynamic>> marcarVista(String id) => _emFila(() async {
        final m = _store.buscar(colecao, id);
        if (m == null || m['doTablet'] == true) throw const NaoEncontrado('Mensagem não encontrada.');
        if (m['vistaEm'] != null) return m;
        final agora = _agora().toIso8601String();
        final nova = {...m, 'entregueEm': m['entregueEm'] ?? agora, 'vistaEm': agora};
        await _store.salvar(colecao, nova);
        return nova;
      });

  /// Frases prontas da equipe. Lista vazia volta às de fábrica.
  Future<List<String>> salvarFrases(List<Object?> novas) async {
    final lista = <String>[];
    for (final f in novas) {
      if (f is! String) throw const FormatException('Frases inválidas.');
      final t = _limpar(f);
      if (t.isEmpty || lista.contains(t)) continue;
      if (t.length > MensagemPastor.maximo) {
        throw const FormatException('Cada frase pode ter até ${MensagemPastor.maximo} caracteres.');
      }
      lista.add(t);
    }
    if (lista.length > maximoFrases) throw const FormatException('Use no máximo $maximoFrases frases.');
    await _store.salvar(colConfig, {'id': 'geral', 'frases': lista.isEmpty ? frasesPadrao : lista});
    return frases;
  }

  Future<void> apagarAntigas() => _emFila(() async {
        final limite = _agora().subtract(const Duration(days: diasGuardados));
        for (final m in _store.listar(colecao)) {
          if (DateTime.parse(m['criadoEm'] as String).isBefore(limite)) {
            await _store.excluir(colecao, m['id'] as String);
          }
        }
      });

  /// Apaga as antigas agora e uma vez por dia.
  Future<void> iniciarLimpeza() async {
    await apagarAntigas();
    _limpeza ??= Timer.periodic(const Duration(days: 1), (_) => unawaited(apagarAntigas().catchError((Object _) {})));
  }

  static String _limpar(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');

  Future<T> _emFila<T>(Future<T> Function() operacao) {
    final r = _fila.then((_) => operacao());
    _fila = r.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return r;
  }
}
