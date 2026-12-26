/// Mensagem trocada entre a equipe (painel do site) e o tablet do pastor durante o culto.
class MensagemPastor {
  const MensagemPastor({
    required this.id,
    required this.texto,
    required this.criadoEm,
    this.doTablet = false,
    this.urgente = false,
    this.autorId = '',
    this.autorNome = '',
    this.entregueEm,
    this.vistaEm,
  });

  /// Tamanho máximo: precisa caber grande na tela do tablet.
  static const maximo = 120;

  final String id;
  final String texto;
  final DateTime criadoEm;

  /// true = o pastor escreveu no tablet; false = a equipe escreveu no site.
  final bool doTablet;
  final bool urgente;
  final String autorId;
  final String autorNome;

  /// Quando chegou ao tablet e quando o pastor tocou em Visto (ou respondeu). Só nas da equipe.
  final DateTime? entregueEm;
  final DateTime? vistaEm;

  factory MensagemPastor.fromJson(Map<String, dynamic> j) => MensagemPastor(
        id: j['id'] as String,
        texto: j['texto'] as String,
        criadoEm: DateTime.parse(j['criadoEm'] as String),
        doTablet: j['doTablet'] == true,
        urgente: j['urgente'] == true,
        autorId: j['autorId'] as String? ?? '',
        autorNome: j['autorNome'] as String? ?? '',
        entregueEm: DateTime.tryParse(j['entregueEm'] as String? ?? ''),
        vistaEm: DateTime.tryParse(j['vistaEm'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'texto': texto,
        'criadoEm': criadoEm.toIso8601String(),
        'doTablet': doTablet,
        'urgente': urgente,
        'autorId': autorId,
        'autorNome': autorNome,
        if (entregueEm != null) 'entregueEm': entregueEm!.toIso8601String(),
        if (vistaEm != null) 'vistaEm': vistaEm!.toIso8601String(),
      };
}

/// O que o pastor ainda não viu, na ordem em que aparece no tablet: urgentes primeiro, depois as mais antigas.
List<MensagemPastor> filaDoPastor(Iterable<MensagemPastor> mensagens) =>
    mensagens.where((m) => !m.doTablet && m.vistaEm == null).toList()
      ..sort((a, b) {
        if (a.urgente != b.urgente) return a.urgente ? -1 : 1;
        final tempo = a.criadoEm.compareTo(b.criadoEm);
        return tempo != 0 ? tempo : a.id.compareTo(b.id);
      });
