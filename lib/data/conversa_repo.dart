import 'package:diako_core/diako_core.dart';
import 'package:flutter/foundation.dart';

import '../sync/server_api.dart';

/// Conversa do dia entre a equipe (site) e este tablet. Sem cópia local: fora do culto não interessa.
class ConversaRepo extends ChangeNotifier {
  ConversaRepo({required this.api});

  final ServerApi api;

  List<MensagemPastor> _mensagens = [];
  bool _online = false;
  bool _aberta = false;
  bool _enviando = false;
  int _pedido = 0;

  /// Vistas aqui que o servidor ainda não confirmou: o aviso some na hora, mesmo sem conexão.
  final _vistasAqui = <String>{};

  List<MensagemPastor> get mensagens => List.unmodifiable(_mensagens);

  /// A última conversa com o servidor funcionou (falso também em servidor sem este recurso).
  bool get online => _online;
  bool get enviando => _enviando;

  /// Mensagens da equipe que o pastor ainda não viu, na ordem em que aparecem.
  List<MensagemPastor> get fila => filaDoPastor(_mensagens.where((m) => !_vistasAqui.contains(m.id)));

  /// Gaveta com a conversa do dia.
  bool get aberta => _aberta;
  set aberta(bool v) {
    if (_aberta == v) return;
    _aberta = v;
    notifyListeners();
  }

  Future<void> sincronizar() async {
    final pedido = ++_pedido;
    try {
      final j = await api.conversaPastor();
      if (pedido != _pedido) return; // chegou depois de um pedido mais novo
      _mensagens = [
        for (final m in j['mensagens'] as List) MensagemPastor.fromJson(Map<String, dynamic>.from(m as Map)),
      ];
      _online = true;
      // O servidor já confirmou, ou a mensagem saiu da conversa do dia.
      _vistasAqui.removeWhere((id) => !_mensagens.any((m) => m.id == id && m.vistaEm == null));
      notifyListeners();
      final chegaram = [for (final m in _mensagens) if (!m.doTablet && m.entregueEm == null) m.id];
      if (chegaram.isNotEmpty) await api.conversaRecebidas(chegaram);
      for (final id in [..._vistasAqui]) {
        await api.conversaVista(id);
      }
    } on ErroAmigavel {
      if (pedido != _pedido) return;
      _online = false;
      notifyListeners();
    }
  }

  /// O pastor tocou em Visto. Sem conexão, o servidor fica sabendo na próxima sincronização.
  Future<void> marcarVista(MensagemPastor m) async {
    _vistasAqui.add(m.id);
    notifyListeners();
    try {
      await api.conversaVista(m.id);
    } on ErroAmigavel {
      // Fica em _vistasAqui.
    }
  }

  /// Escreve para a equipe. Responder também marca como vista a mensagem que está em destaque;
  /// se o envio falhar, ela continua na tela e o erro vai para quem chamou.
  Future<void> enviar(String texto) async {
    if (_enviando || texto.trim().isEmpty) return;
    final respondida = fila.firstOrNull;
    _enviando = true;
    notifyListeners();
    try {
      final m = MensagemPastor.fromJson(await api.conversaEnviar(texto.trim()));
      if (!_mensagens.any((x) => x.id == m.id)) _mensagens = [..._mensagens, m];
      if (respondida != null) await marcarVista(respondida);
    } finally {
      _enviando = false;
      notifyListeners();
    }
  }

  /// Ao sair da conta: a conversa não fica na tela de quem entrar depois.
  void limpar() {
    _pedido++;
    _mensagens = [];
    _vistasAqui.clear();
    _online = false;
    _aberta = false;
    notifyListeners();
  }
}
