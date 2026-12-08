import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Trilha de auditoria das alterações do culto: quem mexeu em escalas, repertório,
/// músicas escolhidas, roteiros e indisponibilidades. Uma linha JSON por evento em
/// data/auditoria.jsonl — o arquivo só cresce (nada daqui é apagado ou reescrito pelo
/// servidor), entra no backup e é consultado na aba Auditoria do painel pela administração.
class Auditoria {
  Auditoria(String pastaDados, {DateTime Function()? relogio})
      : arquivo = File(p.join(pastaDados, 'auditoria.jsonl')),
        _agora = relogio ?? DateTime.now;

  final File arquivo;
  final DateTime Function() _agora;
  Future<void> _fila = Future.value();

  /// Tipos de evento (a listagem só aceita estes como filtro).
  static const tipos = ['escala', 'musicas', 'repertorio', 'roteiro', 'indisponibilidade', 'acesso', 'encontro', 'bazar'];

  /// Registra o evento. [usuario] e [perfil] identificam a conta responsável pela
  /// alteração. A gravação é serializada e melhor-esforço: uma falha aqui nunca
  /// derruba a operação que originou o registro, e a fila segue para os próximos.
  Future<void> registrar({
    required String tipo,
    required String acao,
    required String alvo,
    String detalhe = '',
    String usuario = '',
    String perfil = '',
  }) {
    if (!tipos.contains(tipo)) throw ArgumentError('Tipo de auditoria desconhecido: $tipo');
    final linha = jsonEncode({
      'quando': _agora().toIso8601String(),
      'usuario': usuario,
      if (perfil.isNotEmpty) 'perfil': perfil,
      'tipo': tipo,
      'acao': acao,
      'alvo': alvo,
      if (detalhe.isNotEmpty) 'detalhe': detalhe,
    });
    final escrita =
        _fila.then((_) => arquivo.writeAsString('$linha\n', mode: FileMode.append, flush: true));
    // A fila se recupera de falhas para não perder os eventos seguintes; quem aguarda
    // o retorno também não recebe o erro (a auditoria não pode derrubar a operação).
    _fila = escrita.then((_) {}, onError: (_) {});
    return _fila;
  }

  /// Eventos mais recentes primeiro, opcionalmente só de um [tipo].
  Future<List<Map<String, dynamic>>> listar({String? tipo, int limite = 300}) async {
    await _fila;
    if (!await arquivo.exists()) return [];
    final eventos = <Map<String, dynamic>>[];
    for (final l in (await arquivo.readAsLines()).reversed) {
      if (eventos.length >= limite) break;
      try {
        final e = Map<String, dynamic>.from(jsonDecode(l) as Map);
        if (tipo == null || tipo.isEmpty || e['tipo'] == tipo) eventos.add(e);
      } catch (_) {
        // Linha incompleta (ex: queda de energia): ignora.
      }
    }
    return eventos;
  }

  /// Nome de cada tipo como o painel mostra (a busca também acha por ele).
  static const rotulosTipos = {
    'escala': 'Escala', 'musicas': 'Músicas', 'repertorio': 'Repertório', 'roteiro': 'Roteiro',
    'indisponibilidade': 'Indisponibilidade', 'acesso': 'Acesso', 'encontro': 'Encontro', 'bazar': 'Bazar',
  };

  /// Minúsculas e sem acento: "Ação" e "acao" se acham.
  static String _plano(String s) {
    const de = 'áàâãäéèêëíìîïóòôõöúùûüç', para = 'aaaaaeeeeiiiiooooouuuuc';
    return s.toLowerCase().split('').map((c) => de.contains(c) ? para[de.indexOf(c)] : c).join();
  }

  /// O que a busca varre num evento: pessoa, perfil, tipo, ação, alvo, detalhe e a data (dd/mm/aaaa hh:mm).
  static String _textoBusca(Map<String, dynamic> e) {
    final q = DateTime.tryParse('${e['quando']}');
    String d2(int n) => n.toString().padLeft(2, '0');
    final data = q == null ? '' : '${d2(q.day)}/${d2(q.month)}/${q.year} ${d2(q.hour)}:${d2(q.minute)}';
    return _plano([
      e['usuario'], e['perfil'], rotulosTipos[e['tipo']] ?? e['tipo'], '${e['acao']}'.replaceAll('-', ' '),
      e['alvo'], e['detalhe'], data,
    ].where((x) => x != null).join(' | '));
  }

  /// Uma página dos eventos (mais recentes primeiro), com o total que bate com o filtro.
  /// [busca] filtra por qualquer trecho do texto do evento; [pagina] começa em 1.
  Future<({List<Map<String, dynamic>> eventos, int total})> pagina(
      {String? tipo, String busca = '', int pagina = 1, int porPagina = 25}) async {
    await _fila;
    if (!await arquivo.exists()) return (eventos: <Map<String, dynamic>>[], total: 0);
    final termo = _plano(busca.trim());
    final achados = <Map<String, dynamic>>[];
    for (final l in (await arquivo.readAsLines()).reversed) {
      try {
        final e = Map<String, dynamic>.from(jsonDecode(l) as Map);
        if (tipo != null && tipo.isNotEmpty && e['tipo'] != tipo) continue;
        if (termo.isNotEmpty && !_textoBusca(e).contains(termo)) continue;
        achados.add(e);
      } catch (_) {
        // Linha incompleta (ex: queda de energia): ignora.
      }
    }
    final de = ((pagina < 1 ? 1 : pagina) - 1) * porPagina;
    return (eventos: achados.skip(de).take(porPagina).toList(), total: achados.length);
  }

  // ---------- Comparações que viram os detalhes legíveis ----------

  /// "Violão: João, Maria → Maria, Ana" (null quando nada mudou).
  static String? diffFuncao(String funcao, List<String> antes, List<String> depois) {
    if (_mesmaLista(antes, depois)) return null;
    return '$funcao: ${antes.isEmpty ? 'ninguém' : antes.join(', ')}'
        ' → ${depois.isEmpty ? 'ninguém' : depois.join(', ')}';
  }

  /// Mudanças na lista de músicas do culto: "+Título", "-Título" e "tom de Título: Em → G"
  /// (null quando nada mudou; só trocar a ordem também vale mudança).
  static String? diffMusicas(List<Map<String, dynamic>> antes, List<Map<String, dynamic>> depois) {
    String chave(Map m) => '${m['repertorioId'] ?? ''}|${m['titulo']}';
    String tomDe(Map m) => m['tom'] is String && (m['tom'] as String).isNotEmpty ? m['tom'] as String : '—';
    final deAntes = {for (final m in antes) chave(m): m};
    final deDepois = {for (final m in depois) chave(m): m};
    final mudancas = <String>[];
    for (final m in depois) {
      final antiga = deAntes[chave(m)];
      if (antiga == null) {
        mudancas.add('+${m['titulo']}');
      } else if (antiga['tom'] != m['tom']) {
        mudancas.add('tom de ${m['titulo']}: ${tomDe(antiga)} → ${tomDe(m)}');
      }
    }
    for (final m in antes) {
      if (!deDepois.containsKey(chave(m))) mudancas.add('-${m['titulo']}');
    }
    if (mudancas.isNotEmpty) return mudancas.join(' · ');
    if (!_mesmaLista([for (final m in antes) chave(m)], [for (final m in depois) chave(m)])) {
      return 'ordem das músicas alterada';
    }
    return null;
  }

  /// Campos do repertório que mudaram ("tom Diakonia: Em → G"), null quando nada mudou.
  /// "ativo" fica de fora porque acompanha o status (é derivado dele).
  static String? diffRepertorio(Map<String, dynamic> antes, Map<String, dynamic> depois) {
    const campos = {
      'titulo': 'título', 'cantor': 'cantor', 'compositor': 'compositor', 'ano': 'ano',
      'referencia': 'link', 'solicitadoPor': 'solicitado por', 'observacoes': 'observações',
      'observacoesInternas': 'observações internas', 'observacoesDestaque': 'observação em destaque',
      'status': 'status', 'tomOriginal': 'tom original', 'tomDiakonia': 'tom Diakonia',
      'tomSelecionado': 'tom selecionado', 'bpm': 'bpm', 'primeiraNota': 'primeira nota',
      'biografiaCantor': 'biografia do cantor', 'biografiaCompositor': 'biografia do compositor',
      'cantorIds': 'intérpretes vinculados', 'compositorIds': 'compositores vinculados',
    };
    String valor(Object? v) {
      final t = (v == null ? '' : '$v').replaceAll('\n', ' ').trim();
      if (t.isEmpty) return '—';
      return t.length <= 60 ? t : '${t.substring(0, 57)}…';
    }

    final mudancas = [
      for (final e in campos.entries)
        if (e.key.endsWith('Ids')
            ? (antes[e.key] as List? ?? const []).join('|') != (depois[e.key] as List? ?? const []).join('|')
            : antes[e.key] != depois[e.key]) '${e.value}: ${valor(antes[e.key])} → ${valor(depois[e.key])}',
      if ((antes['sugestao'] as Map?)?['justificativa'] != (depois['sugestao'] as Map?)?['justificativa'])
        'Justificativa da sugestão atualizada',
    ];
    return mudancas.isEmpty ? null : mudancas.join(' · ');
  }

  static bool _mesmaLista(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
