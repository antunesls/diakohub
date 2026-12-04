import 'membro.dart';
import 'visita.dart' show diaIso;

/// As escalas do culto. Cada uma tem permissões próprias de ver e de montar.
enum TipoEscala {
  pastoral('Pastoral', 'pastoral', ['Direção', 'Pregação', 'Oração e ofertas', funcaoCeia]),
  louvor('Louvor', 'do louvor', ['Ministro', 'Vocal', 'Teclado', 'Violão', 'Guitarra', 'Baixo', 'Bateria', 'Técnico de som', 'Projeção']),
  infantil('Infantil', 'do infantil', ['Professor(a)', 'Auxiliar', 'Berçário']),
  recepcao('Recepção', 'da recepção', ['Porta', 'Boas-vindas', 'Estacionamento', 'Café']);

  const TipoEscala(this.nome, this.complemento, this.funcoes);
  final String nome;

  /// "pastoral", "do louvor": o que vem depois de "Escala" numa frase.
  final String complemento;

  /// Todas as funções desta escala, na ordem das colunas.
  final List<String> funcoes;

  /// "Escala pastoral", "Escala do louvor".
  String get titulo => 'Escala $complemento';

  /// Campo gravado no culto quando ele não participa desta escala ("escalaPastoral": false).
  String get campoParticipa => 'escala${name[0].toUpperCase()}${name.substring(1)}';

  static TipoEscala? porNome(Object? nome) => values.where((t) => t.name == nome).firstOrNull;
}

/// Função da escala pastoral que só existe no culto de Santa Ceia.
const funcaoCeia = 'Santa Ceia';

/// Uma música do culto, na ordem do ministro.
class Musica {
  Musica(this.titulo, {this.tom = '', this.repertorioId = ''});

  final String titulo;
  final String tom;
  /// Vazio apenas para músicas históricas ainda não vinculadas ao repertório.
  final String repertorioId;

  Map<String, dynamic> toJson() => {'titulo': titulo, if (tom.isNotEmpty) 'tom': tom,
    if (repertorioId.isNotEmpty) 'repertorioId': repertorioId};

  factory Musica.fromJson(Map<String, dynamic> j) {
    final titulo = (j['titulo'] as String? ?? '').trim();
    if (titulo.isEmpty || titulo.length > 120) throw const FormatException('Música sem título (ou longo demais).');
    final tom = (j['tom'] as String? ?? '').trim();
    if (tom.length > 12) throw const FormatException('Tom da música longo demais.');
    final repertorioId = (j['repertorioId'] as String? ?? '').trim();
    if (repertorioId.length > 100) throw const FormatException('Referência de repertório inválida.');
    return Musica(titulo, tom: tom, repertorioId: repertorioId);
  }
}

/// Um culto do mês com quem serve em cada função: por escala, função → ids de membros.
/// [pastoral], [louvor], [escalaPastoral] e [escalaLouvor] são atalhos das duas escalas mais antigas.
class CultoEscala {
  CultoEscala({
    required this.id,
    required this.data,
    required this.hora,
    this.nome = 'Culto',
    this.ceia = false,
    this.tema = '',
    bool escalaPastoral = true,
    bool escalaLouvor = true,
    Map<String, List<String>>? pastoral,
    Map<String, List<String>>? louvor,
    Map<TipoEscala, Map<String, List<String>>>? escalas,
    Map<TipoEscala, bool>? participacao,
    List<Musica>? musicas,
    Map<TipoEscala, String>? observacoes,
    Map<TipoEscala, String>? observacoesInternas,
    Set<TipoEscala>? observacoesDestaque,
  })  : observacoes = {for (final e in (observacoes ?? const <TipoEscala, String>{}).entries) if (e.value.trim().isNotEmpty) e.key: e.value.trim()},
        // Só vale para escala com observação: apagar o texto apaga o destaque junto.
        observacoesDestaque = {
          for (final t in observacoesDestaque ?? const <TipoEscala>{})
            if ((observacoes?[t] ?? '').trim().isNotEmpty) t
        },
        observacoesInternas = {
          for (final e in (observacoesInternas ?? const <TipoEscala, String>{}).entries)
            if (e.value.trim().isNotEmpty) e.key: e.value.trim()
        },
        _escalas = {
          for (final t in TipoEscala.values)
            t: switch (t) {
              TipoEscala.pastoral => pastoral ?? escalas?[t] ?? {},
              TipoEscala.louvor => louvor ?? escalas?[t] ?? {},
              _ => escalas?[t] ?? {},
            },
        },
        _participa = {
          for (final t in TipoEscala.values)
            t: (participacao?[t] ?? true) &&
                switch (t) { TipoEscala.pastoral => escalaPastoral, TipoEscala.louvor => escalaLouvor, _ => true },
        },
        musicas = musicas ?? [];

  final String id;

  /// aaaa-mm-dd
  final String data;

  /// hh:mm
  final String hora;
  final String nome;
  final bool ceia;

  /// Tema da pregação (opcional).
  final String tema;
  final Map<TipoEscala, Map<String, List<String>>> _escalas;
  final Map<TipoEscala, bool> _participa;
  final List<Musica> musicas;

  /// Observação de cada escala para quem serve nela ("Ensaio sábado 17h"). Só as não vazias.
  final Map<TipoEscala, String> observacoes;

  /// Tamanho máximo de uma observação.
  static const maximoObservacao = 500;

  /// Escalas cuja observação sai em destaque (negrito e vermelho) no painel, na Minha Escala,
  /// no convidado, na imagem e no PDF. Opcional: quem escreve a observação escolhe.
  final Set<TipoEscala> observacoesDestaque;

  /// Anotação de cada escala só para quem a monta no painel ("Fulano pediu folga em março").
  /// Nunca vai para a Minha Escala, o convidado, o WhatsApp, o PDF ou o Modo Culto.
  final Map<TipoEscala, String> observacoesInternas;

  /// Tamanho máximo de uma observação interna.
  static const maximoObservacaoInterna = 2000;

  Map<String, List<String>> get pastoral => da(TipoEscala.pastoral);
  Map<String, List<String>> get louvor => da(TipoEscala.louvor);
  bool get escalaPastoral => participa(TipoEscala.pastoral);
  bool get escalaLouvor => participa(TipoEscala.louvor);

  Map<String, List<String>> da(TipoEscala tipo) => _escalas[tipo]!;

  bool participa(TipoEscala tipo) => _participa[tipo]!;

  /// Participa de pelo menos uma escala (senão o culto nem aparece).
  bool get participaDeAlguma => TipoEscala.values.any(participa);

  /// Cópia sem as pessoas das escalas fora de [visiveis]: quem não pode ver uma escala não
  /// recebe nem os nomes nem os avisos ("Também na porta") que viriam dela.
  CultoEscala soComEscalas(Set<TipoEscala> visiveis) => copiar(
        escalas: {for (final t in TipoEscala.values) if (!visiveis.contains(t)) t: const {}},
        observacoes: {for (final t in TipoEscala.values) if (!visiveis.contains(t)) t: ''},
        observacoesInternas: {for (final t in TipoEscala.values) if (!visiveis.contains(t)) t: ''},
      );

  /// Funções deste culto: a Santa Ceia só aparece no culto de ceia.
  List<String> funcoes(TipoEscala tipo) => [
        for (final f in tipo.funcoes)
          if (participa(tipo) && (f != funcaoCeia || ceia)) f,
      ];

  /// Quem serve neste culto, em qualquer função de qualquer escala.
  Iterable<({TipoEscala tipo, String funcao, String membroId})> get servindo sync* {
    for (final tipo in TipoEscala.values) {
      for (final f in funcoes(tipo)) {
        for (final id in da(tipo)[f] ?? const <String>[]) {
          yield (tipo: tipo, funcao: f, membroId: id);
        }
      }
    }
  }

  DateTime get dia => DateTime.parse(data);

  CultoEscala copiar({
    String? nome,
    String? hora,
    bool? ceia,
    String? tema,
    /// Só as escalas que mudam; as outras ficam como estão.
    Map<TipoEscala, Map<String, List<String>>>? escalas,
    Map<TipoEscala, bool>? participacao,
    List<Musica>? musicas,
    /// Só as escalas que mudam; '' apaga a observação daquela escala.
    Map<TipoEscala, String>? observacoes,
    /// Idem, para a observação interna.
    Map<TipoEscala, String>? observacoesInternas,
    /// Só as escalas que mudam: true destaca a observação, false tira o destaque.
    Map<TipoEscala, bool>? destaques,
  }) =>
      CultoEscala(
        id: id,
        data: data,
        hora: hora ?? this.hora,
        nome: nome ?? this.nome,
        ceia: ceia ?? this.ceia,
        tema: tema ?? this.tema,
        escalas: {..._escalas, ...?escalas},
        participacao: {..._participa, ...?participacao},
        musicas: musicas ?? this.musicas,
        observacoes: {...this.observacoes, ...?observacoes},
        observacoesInternas: {...this.observacoesInternas, ...?observacoesInternas},
        observacoesDestaque: {
          for (final t in TipoEscala.values)
            if (destaques?[t] ?? observacoesDestaque.contains(t)) t
        },
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'data': data,
        'hora': hora,
        'nome': nome,
        for (final t in TipoEscala.values) if (!participa(t)) t.campoParticipa: false,
        if (ceia) 'ceia': true,
        if (tema.isNotEmpty) 'tema': tema,
        for (final t in TipoEscala.values)
          t.name: {for (final e in da(t).entries) if (e.value.isNotEmpty) e.key: e.value},
        if (musicas.isNotEmpty) 'musicas': [for (final m in musicas) m.toJson()],
        if (observacoes.isNotEmpty) 'observacoes': {for (final e in observacoes.entries) e.key.name: e.value},
        if (observacoesInternas.isNotEmpty)
          'observacoesInternas': {for (final e in observacoesInternas.entries) e.key.name: e.value},
        if (observacoesDestaque.isNotEmpty)
          'observacoesDestaque': [for (final t in TipoEscala.values) if (observacoesDestaque.contains(t)) t.name],
      };

  /// Valida tudo: data, hora, funções conhecidas, ids e músicas.
  factory CultoEscala.fromJson(Map<String, dynamic> j) {
    final id = j['id'];
    if (id is! String || id.isEmpty) throw const FormatException('Culto sem id.');
    final data = dataEscala(j['data']);
    final hora = horaEscala(j['hora']);
    if (data == null) throw const FormatException('Data do culto inválida.');
    if (hora == null) throw const FormatException('Horário do culto inválido.');
    final nome = (j['nome'] as String? ?? '').trim();
    if (nome.length > 80) throw const FormatException('Nome do culto longo demais.');
    final tema = (j['tema'] as String? ?? '').trim();
    if (tema.length > 120) throw const FormatException('Tema longo demais.');
    return CultoEscala(
      id: id,
      data: data,
      hora: hora,
      nome: nome.isEmpty ? 'Culto' : nome,
      ceia: j['ceia'] == true,
      tema: tema,
      participacao: {for (final t in TipoEscala.values) t: j[t.campoParticipa] != false},
      escalas: {for (final t in TipoEscala.values) t: lerFuncoes(t, j[t.name])},
      musicas: [for (final m in (j['musicas'] as List? ?? const [])) Musica.fromJson(Map<String, dynamic>.from(m as Map))],
      observacoes: lerObservacoes(j['observacoes']),
      observacoesInternas: lerObservacoes(j['observacoesInternas'], maximo: maximoObservacaoInterna),
      observacoesDestaque: {
        for (final n in (j['observacoesDestaque'] is List ? j['observacoesDestaque'] as List : const []))
          if (TipoEscala.porNome(n) case final t?) t
      },
    );
  }

  /// {escala: texto}: só escalas conhecidas e textos até [maximo] letras.
  static Map<TipoEscala, String> lerObservacoes(Object? valor, {int maximo = maximoObservacao}) {
    if (valor == null) return {};
    if (valor is! Map) throw const FormatException('Observações inválidas.');
    final r = <TipoEscala, String>{};
    for (final e in valor.entries) {
      final tipo = TipoEscala.porNome(e.key);
      if (tipo == null || e.value is! String) throw const FormatException('Observações inválidas.');
      final texto = (e.value as String).trim();
      if (texto.length > maximo) throw FormatException('Observação longa demais (até $maximo letras).');
      if (texto.isNotEmpty) r[tipo] = texto;
    }
    return r;
  }

  /// {função: [ids]} só com funções conhecidas da escala, sem ids repetidos.
  static Map<String, List<String>> lerFuncoes(TipoEscala tipo, Object? valor) {
    if (valor == null) return {};
    if (valor is! Map) throw const FormatException('Escala inválida.');
    final r = <String, List<String>>{};
    for (final e in valor.entries) {
      if (!tipo.funcoes.contains(e.key)) throw FormatException('Função desconhecida: ${e.key}.');
      final ids = e.value;
      if (ids is! List || ids.any((i) => i is! String || i.isEmpty)) throw const FormatException('Pessoas da escala inválidas.');
      final unicos = <String>[for (final i in ids.cast<String>()) i].toSet().toList();
      if (unicos.length > 8) throw const FormatException('Pessoas demais numa função.');
      if (unicos.isNotEmpty) r[e.key as String] = unicos;
    }
    return r;
  }
}

/// Período em que a pessoa avisou que não pode servir (datas aaaa-mm-dd, inclusive).
class Indisponibilidade {
  Indisponibilidade({required this.id, required this.membroId, required this.de, required this.ate, this.motivo = ''});

  final String id;
  final String membroId;
  final String de;
  final String ate;
  final String motivo;

  bool cobre(String data) => de.compareTo(data) <= 0 && ate.compareTo(data) >= 0;

  Map<String, dynamic> toJson() =>
      {'id': id, 'membroId': membroId, 'de': de, 'ate': ate, if (motivo.isNotEmpty) 'motivo': motivo};

  factory Indisponibilidade.fromJson(Map<String, dynamic> j) {
    final id = j['id'], membroId = j['membroId'];
    final de = dataEscala(j['de']), ate = dataEscala(j['ate']);
    if (id is! String || membroId is! String || membroId.isEmpty) throw const FormatException('Indisponibilidade inválida.');
    if (de == null || ate == null || ate.compareTo(de) < 0) throw const FormatException('Período inválido.');
    final motivo = (j['motivo'] as String? ?? '').trim();
    if (motivo.length > 80) throw const FormatException('Motivo longo demais.');
    return Indisponibilidade(id: id, membroId: membroId, de: de, ate: ate, motivo: motivo);
  }
}

/// Aceita aaaa-mm-dd ou dd/mm/aaaa (data real); devolve aaaa-mm-dd.
String? dataEscala(Object? v) => Membro.dataDe(v);

/// "19h", "19h30", "19:30" ou "9:00" → "19:00", "19:30", "09:00".
String? horaEscala(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^\s*(\d{1,2})\s*(?:h|:)\s*(\d{2})?\s*(?:h|min)?\s*$', caseSensitive: false).firstMatch(v);
  if (m == null) return null;
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2) ?? '0');
  if (h > 23 || min > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

/// "19:00" → "19h", "19:30" → "19h30".
String horaCurtaEscala(String hora) {
  final p = hora.split(':');
  return p.length == 2 && p[1] != '00' ? '${int.parse(p[0])}h${p[1]}' : '${int.parse(p[0])}h';
}

const _diasSemana = ['segunda', 'terca', 'quarta', 'quinta', 'sexta', 'sabado', 'domingo'];
const _diasCurtos = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const nomesMeses = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro',
  'outubro', 'novembro', 'dezembro'];

/// "Dom 01/11".
String rotuloDia(String data) {
  final d = DateTime.parse(data);
  return '${_diasCurtos[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

/// Segunda-feira da semana do dia (aaaa-mm-dd): a semana da escala vai de segunda a domingo.
String segundaDaSemana(String data) {
  final d = DateTime.utc(int.parse(data.substring(0, 4)), int.parse(data.substring(5, 7)), int.parse(data.substring(8, 10)));
  return diaIso(d.subtract(Duration(days: d.weekday - 1)));
}

/// "07/12 a 13/12" para a semana que começa na segunda [segunda].
String rotuloSemana(String segunda) {
  final d = DateTime.utc(int.parse(segunda.substring(0, 4)), int.parse(segunda.substring(5, 7)), int.parse(segunda.substring(8, 10)));
  String f(DateTime x) => '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}';
  return '${f(d)} a ${f(d.add(const Duration(days: 6)))}';
}

/// Um culto que se repete toda semana.
typedef HorarioCulto = ({int diaSemana, String hora, String nome});

/// Horários da página inicial ("Domingo — 19h", "Quarta-feira | 20h — Culto de oração", um por linha)
/// em cultos semanais. Linhas sem dia da semana ou sem hora reconhecível são ignoradas.
List<HorarioCulto> horariosDosCultos(String texto) {
  final r = <HorarioCulto>[];
  for (final linha in texto.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty)) {
    final partes = linha.split(RegExp(r'\s*(?:—|–|\||\s-\s)\s*'));
    final dia = semAcento(partes.first.toLowerCase()) ?? '';
    final i = _diasSemana.indexWhere((d) => dia.startsWith(d));
    if (i < 0) continue;
    String? hora;
    final nome = <String>[];
    for (final p in partes.skip(1)) {
      hora ??= horaEscala(p);
      if (horaEscala(p) == null && p.isNotEmpty) nome.add(p);
    }
    if (hora == null) continue;
    r.add((diaSemana: i + 1, hora: hora, nome: nome.isEmpty ? 'Culto' : nome.join(' · ')));
  }
  return r;
}

/// Os cultos do mês ([mes] 1–12) a partir dos horários semanais, em ordem.
/// O primeiro domingo do mês vem marcado como Santa Ceia.
List<({String data, String hora, String nome, bool ceia})> cultosDoMes(int ano, int mes, List<HorarioCulto> horarios) {
  final r = <({String data, String hora, String nome, bool ceia})>[];
  for (var d = DateTime(ano, mes, 1); d.month == mes; d = DateTime(d.year, d.month, d.day + 1)) {
    for (final h in horarios) {
      if (h.diaSemana != d.weekday) continue;
      r.add((data: diaEscala(d), hora: h.hora, nome: h.nome, ceia: d.weekday == DateTime.sunday && d.day <= 7));
    }
  }
  r.sort((a, b) => '${a.data} ${a.hora}'.compareTo('${b.data} ${b.hora}'));
  return r;
}

String diaEscala(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Qual ocorrência do dia da semana no mês (1ª quarta = 1): para repetir o mês anterior.
int ocorrenciaNoMes(String data) => (DateTime.parse(data).day - 1) ~/ 7 + 1;

const _funcoesPastorais = ['pastor', 'pastora', 'presbitero', 'presbitera', 'diacono', 'diaconisa', 'evangelista',
  'missionario', 'missionaria', 'bispo', 'apostolo'];

/// A pessoa aparece na lista para escalar: membro ou congregado (visitante não) e com o ministério (ou função) da escala na ficha.
bool podeServir(Membro m, TipoEscala tipo) {
  if (!m.ativo) return false;
  final ministerios = [for (final x in m.ministerios) semAcento(x.toLowerCase()) ?? ''];
  bool tem(List<String> partes) => ministerios.any((x) => partes.any(x.contains));
  switch (tipo) {
    case TipoEscala.louvor:
      return tem(['louvor', 'musica']);
    case TipoEscala.infantil:
      return tem(['infantil', 'kids', 'crianca']);
    case TipoEscala.recepcao:
      return tem(['recepcao', 'acolhimento']);
    case TipoEscala.pastoral:
      break;
  }
  final funcao = semAcento((m.funcao ?? '').toLowerCase()) ?? '';
  return ministerios.any((x) => x.contains('pastoral') || x.contains('lideranca')) ||
      _funcoesPastorais.any((f) => RegExp('\\b$f\\b').hasMatch(funcao));
}

/// "na pregação", "no violão": a função numa frase.
String naFuncao(String funcao) => switch (funcao) {
      'Direção' => 'na direção',
      'Pregação' => 'na pregação',
      'Oração e ofertas' => 'na oração e ofertas',
      funcaoCeia => 'na Santa Ceia',
      'Ministro' => 'como ministro',
      'Bateria' => 'na bateria',
      'Guitarra' => 'na guitarra',
      'Técnico de som' => 'na mesa de som',
      'Projeção' => 'na projeção',
      'Professor(a)' => 'como professor(a)',
      'Auxiliar' => 'como auxiliar',
      'Porta' => 'na porta',
      'Boas-vindas' => 'nas boas-vindas',
      _ => 'no ${funcao.toLowerCase()}',
    };

/// Aviso sobre uma pessoa escalada num culto ("Indisponível", "Também no violão"), ou null.
String? avisoDaPessoa(CultoEscala c, TipoEscala tipo, String funcao, String membroId, List<Indisponibilidade> indisponiveis) {
  if (indisponiveis.any((i) => i.membroId == membroId && i.cobre(c.data))) return 'Indisponível';
  final outra = c.servindo.where((s) => s.membroId == membroId && !(s.tipo == tipo && s.funcao == funcao)).firstOrNull;
  return outra == null ? null : 'Também ${naFuncao(outra.funcao)}';
}

/// Um aviso do mês para o quadro "Avisos do mês".
typedef AvisoEscala = ({String tipo, String titulo, String texto});

/// Conflitos, indisponibilidades e funções vazias de uma escala no mês.
List<AvisoEscala> avisosDoMes(
  List<CultoEscala> cultos,
  TipoEscala tipo,
  String Function(String membroId) nomeDe,
  List<Indisponibilidade> indisponiveis,
) {
  final avisos = <AvisoEscala>[];
  final vazias = <String, List<String>>{};
  for (final c in cultos) {
    final dia = rotuloDia(c.data).substring(4);
    for (final f in c.funcoes(tipo)) {
      final ids = c.da(tipo)[f] ?? const [];
      if (ids.isEmpty) (vazias[f] ??= []).add(dia);
      for (final id in ids) {
        final ind = indisponiveis.where((i) => i.membroId == id && i.cobre(c.data)).firstOrNull;
        if (ind != null) {
          avisos.add((
            tipo: 'indisponivel',
            titulo: '${nomeDe(id)} marcou indisponível em $dia',
            texto: '${ind.motivo.isEmpty ? '' : 'Motivo: ${ind.motivo}. '}Está escalado(a) ${naFuncao(f)}.',
          ));
          continue;
        }
        final outras = c.servindo.where((s) => s.membroId == id && !(s.tipo == tipo && s.funcao == f)).toList();
        // Conflito dentro da mesma escala aparece uma vez só (na primeira função).
        final jaContado = outras.any((s) => s.tipo == tipo && tipo.funcoes.indexOf(s.funcao) < tipo.funcoes.indexOf(f));
        if (outras.isEmpty || jaContado) continue;
        avisos.add((
          tipo: 'conflito',
          titulo: '${nomeDe(id)} em duas funções no dia $dia',
          texto: 'Escalado(a) ${[naFuncao(f), for (final s in outras) naFuncao(s.funcao)].join(' e ')} do mesmo culto.',
        ));
      }
    }
  }
  if (vazias.isNotEmpty) {
    avisos.add((
      tipo: 'vazias',
      titulo: 'Funções vazias',
      texto: [for (final f in tipo.funcoes) if (vazias[f] != null) '$f em ${vazias[f]!.join(', ')}'].join(' · '),
    ));
  }
  return avisos;
}

/// Nome curto para o WhatsApp: primeiro e último nome ("Ana Maria Souza" → "Ana Souza").
String nomeCurto(String nome) {
  final p = nome.trim().split(RegExp(r'\s+'));
  return p.length <= 2 ? p.join(' ') : '${p.first} ${p.last}';
}

/// Só o primeiro nome, como a escala mostra ("Ana Maria Souza" → "Ana"). Título de ministério
/// fica junto ("Pr. João Silva" → "Pr. João").
String primeiroNomeEscala(String nome) {
  final p = nome.trim().split(RegExp(r'\s+'));
  final titulo = RegExp(r'^(pr|pra|pb|dc|dca|ev|miss|ap)\.?$', caseSensitive: false);
  return p.length > 1 && titulo.hasMatch(p.first) ? '${p[0]} ${p[1]}' : p.first;
}

/// Nome curto de cada pessoa ([nomes]: id → nome completo): só o primeiro nome; quando duas
/// pessoas diferentes têm o mesmo, entra a inicial do sobrenome ("Ana S." e "Ana L."). Igual à grade.
Map<String, String> nomesCurtosEscala(Map<String, String> nomes) {
  final porPrimeiro = <String, int>{};
  for (final nome in nomes.values) {
    final chave = primeiroNomeEscala(nome).toLowerCase();
    porPrimeiro[chave] = (porPrimeiro[chave] ?? 0) + 1;
  }
  return {
    for (final MapEntry(key: id, value: nome) in nomes.entries)
      id: () {
        final curto = primeiroNomeEscala(nome);
        final partes = nome.trim().split(RegExp(r'\s+'));
        final repetido = porPrimeiro[curto.toLowerCase()]! > 1 && partes.length > curto.split(' ').length;
        return repetido ? '$curto ${partes.last[0].toUpperCase()}.' : curto;
      }(),
  };
}

/// "Ana", "Ana e Bruno", "Ana, Bruno e Carla".
String listaNomes(List<String> nomes) =>
    nomes.length <= 1 ? nomes.join() : '${nomes.sublist(0, nomes.length - 1).join(', ')} e ${nomes.last}';

/// A função que abre o cartão de cada culto e o resumo do mês.
const funcaoPrincipal = {
  TipoEscala.pastoral: 'Pregação',
  TipoEscala.louvor: 'Ministro',
  TipoEscala.infantil: 'Professor(a)',
  TipoEscala.recepcao: 'Porta',
};

/// Linha que separa os cultos (e o link do fim) no texto do WhatsApp.
const separadorWhatsapp = '────────────';

/// Observação da escala dentro do cartão do culto: cada linha com "> ", a primeira com 📝.
List<String> linhasObservacaoWhatsapp(String observacao) => [
      for (final (i, l) in observacao.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).indexed)
        '> ${i == 0 ? '📝 ' : ''}$l',
    ];

/// Texto da escala do mês para o grupo do WhatsApp (o envio é feito pela pessoa). Resumo de uma
/// linha por culto e, para cada culto, o cartão da equipe (citação do WhatsApp) e, no louvor, o
/// repertório logo abaixo e fora do cartão. Só o primeiro nome; o link entra no painel.
String textoEscalaWhatsapp(List<CultoEscala> cultos, TipoEscala tipo, int mes, String Function(String membroId) nomeDe) {
  final principal = funcaoPrincipal[tipo]!;
  final doMes = [
    for (final c in cultos)
      if (c.participa(tipo) &&
          (c.funcoes(tipo).any((f) => (c.da(tipo)[f] ?? const []).isNotEmpty) || (tipo == TipoEscala.louvor && c.musicas.isNotEmpty)))
        c,
  ];
  final curtos = nomesCurtosEscala({
    for (final c in doMes)
      for (final ids in c.da(tipo).values)
        for (final id in ids) id: nomeDe(id),
  });
  List<String> pessoas(CultoEscala c, String f) => [for (final id in c.da(tipo)[f] ?? const <String>[]) curtos[id] ?? nomeDe(id)];
  List<String> extras(CultoEscala c) => [if (c.ceia) 'Santa Ceia', if (c.nome != 'Culto') c.nome];
  String quem(CultoEscala c) {
    final p = pessoas(c, principal);
    return p.isEmpty ? '_${principal.toLowerCase()} a definir_' : listaNomes(p);
  }

  final linhas = <String>['*${tipo.nome} · ${nomesMeses[mes - 1]}* (${doMes.length} ${doMes.length == 1 ? 'culto' : 'cultos'})'];
  if (doMes.isNotEmpty) linhas.add('');
  for (final c in doMes) {
    linhas.add(['▸ ${rotuloDia(c.data)}', if (c.funcoes(tipo).contains(principal)) quem(c), ...extras(c)].join(' · '));
  }
  for (final c in doMes) {
    final extra = extras(c);
    linhas
      ..addAll(['', separadorWhatsapp, ''])
      ..add('📅 *${rotuloDia(c.data)} · ${horaCurtaEscala(c.hora)}*${extra.isEmpty ? '' : ' — ${extra.join(' · ')}'}');
    if (c.funcoes(tipo).contains(principal)) {
      final p = pessoas(c, principal);
      linhas.add('> *$principal:* ${p.isEmpty ? '_a definir_' : listaNomes(p)}');
    }
    for (final f in c.funcoes(tipo)) {
      if (f == principal) continue;
      final p = pessoas(c, f);
      if (p.isNotEmpty) linhas.add('> $f: ${listaNomes(p)}');
    }
    if (tipo == TipoEscala.pastoral && c.tema.isNotEmpty) linhas.add('> Tema: ${c.tema}');
    linhas.addAll(linhasObservacaoWhatsapp(c.observacoes[tipo] ?? ''));
    if (tipo == TipoEscala.louvor) {
      linhas.addAll(['', '🎵 _Repertório_']);
      if (c.musicas.isEmpty) linhas.add('_O ministro ainda vai escolher._');
      for (final (i, m) in c.musicas.indexed) {
        linhas.add('${i + 1}. ${m.titulo}${m.tom.isEmpty ? '' : ' — `${m.tom}`'}');
      }
    }
  }
  return linhas.join('\n');
}
