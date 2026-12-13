import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';

import 'cartazes.dart';
import 'galeria.dart' show Galeria, processarFoto;

/// Momentos: fotos e vídeos curtos de eventos, mostrados como "stories" no topo da página
/// inicial. Os arquivos ficam em data/momentos/; os dados (título, data, mídias) na coleção
/// "momentos" do Store.
class Momentos {
  Momentos(String pastaDados) : pasta = p.join(pastaDados, 'momentos');

  final String pasta;

  static const fotoMaxima = Galeria.tamanhoMaximo;
  static const videoMaximo = 80 * 1024 * 1024;
  static const midiasPorMomento = 40;
  static const diasNaFaixa = 30;
  static const maximoNaFaixa = 12;
  static const tituloMaximo = 60;
  static const legendaMaxima = 140;

  /// Nomes gerados pelo servidor: "<hex>.jpg", "<hex>-m.jpg", "<hex>.mp4", "<hex>.webm".
  static bool nomeValido(String nome) => RegExp(r'^[0-9a-f]{20}(-m\.jpg|\.jpg|\.mp4|\.webm)$').hasMatch(nome);

  static bool ehVideo(String nome) => nome.endsWith('.mp4') || nome.endsWith('.webm');

  File? arquivo(String nome) => nomeValido(nome) ? File(p.join(pasta, nome)) : null;

  static String _base() {
    final rng = Random.secure();
    return List.generate(10, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// "mp4" (MP4/MOV, caixa ftyp), "webm" (EBML) ou null.
  static String? tipoVideo(List<int> inicio) {
    if (inicio.length >= 12 && inicio[4] == 0x66 && inicio[5] == 0x74 && inicio[6] == 0x79 && inicio[7] == 0x70) {
      return 'mp4';
    }
    if (inicio.length >= 4 && inicio[0] == 0x1A && inicio[1] == 0x45 && inicio[2] == 0xDF && inicio[3] == 0xA3) {
      return 'webm';
    }
    return null;
  }

  /// Foto: mesmo processamento da galeria (de pé, até 1920 px, sem EXIF) e miniatura.
  Future<({String arquivo, String miniatura, int largura, int altura})> salvarFoto(Uint8List bytes) async {
    if (bytes.isEmpty) throw const FormatException('Arquivo vazio.');
    if (bytes.length > fotoMaxima) throw const FormatException('Foto maior que 15 MB.');
    if (Cartazes.tipoImagem(bytes) == null) throw const FormatException('Envie foto JPG ou PNG, ou vídeo MP4.');
    final r = await Isolate.run(() => processarFoto(bytes));
    await Directory(pasta).create(recursive: true);
    final base = _base();
    final arquivo = '$base.jpg', miniatura = '$base-m.jpg';
    await File(p.join(pasta, arquivo)).writeAsBytes(r.foto, flush: true);
    await File(p.join(pasta, miniatura)).writeAsBytes(r.miniatura, flush: true);
    return (arquivo: arquivo, miniatura: miniatura, largura: r.largura, altura: r.altura);
  }

  /// Capa de um vídeo (quadro tirado no navegador): só a miniatura grande, sem EXIF.
  Future<String> salvarCapa(Uint8List bytes) async {
    if (bytes.isEmpty || Cartazes.tipoImagem(bytes) == null) throw const FormatException('Capa inválida.');
    final r = await Isolate.run(() => processarFoto(bytes, larguraMaxima: 1080, larguraMiniatura: 240));
    await Directory(pasta).create(recursive: true);
    final nome = '${_base()}.jpg';
    await File(p.join(pasta, nome)).writeAsBytes(r.foto, flush: true);
    return nome;
  }

  /// Grava o vídeo a partir do [primeiro] pedaço já lido e do resto do [corpo], sem passar de
  /// [videoMaximo]. Lança [FormatException] com a mensagem para o usuário.
  Future<String> salvarVideo(List<int> primeiro, Stream<List<int>> corpo) async {
    final tipo = tipoVideo(primeiro);
    if (tipo == null) throw const FormatException('Envie foto JPG ou PNG, ou vídeo MP4.');
    await Directory(pasta).create(recursive: true);
    final nome = '${_base()}.$tipo';
    final temp = File(p.join(pasta, '$nome.parcial'));
    final saida = temp.openWrite();
    var total = primeiro.length;
    try {
      saida.add(primeiro);
      await for (final parte in corpo) {
        total += parte.length;
        if (total > videoMaximo) throw const FormatException('Vídeo maior que 80 MB.');
        saida.add(parte);
      }
      await saida.flush();
      await saida.close();
      await temp.rename(p.join(pasta, nome));
      return nome;
    } catch (_) {
      await saida.close().catchError((_) {});
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  Future<void> excluir(Iterable<String?> nomes) async {
    for (final nome in nomes) {
      if (nome == null) continue;
      final f = arquivo(nome);
      if (f != null && await f.exists()) await f.delete();
    }
  }

  /// Arquivos de uma mídia (foto, miniatura e capa do vídeo).
  static List<String?> arquivosDa(Map<String, dynamic> midia) =>
      [midia['arquivo'] as String?, midia['miniatura'] as String?, midia['capa'] as String?];
}

/// Data "AAAA-MM-DD" válida ou null.
DateTime? lerDataMomento(Object? v) {
  if (v is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v)) return null;
  final d = DateTime.tryParse(v);
  if (d == null || d.toIso8601String().substring(0, 10) != v) return null;
  return d;
}

/// Momentos que aparecem na faixa da página inicial em [hoje]: ativos, com mídia, data entre
/// [Momentos.diasNaFaixa] dias atrás e hoje; mais recentes primeiro.
List<Map<String, dynamic>> momentosDaFaixa(Iterable<Map<String, dynamic>> todos, DateTime hoje) {
  final dia = DateTime(hoje.year, hoje.month, hoje.day);
  final limite = dia.subtract(const Duration(days: Momentos.diasNaFaixa));
  final lista = [
    for (final m in todos)
      if (m['ativo'] != false && (m['midias'] as List? ?? const []).isNotEmpty)
        if (lerDataMomento(m['data']) case final d? when !d.isBefore(limite) && !d.isAfter(dia)) m,
  ]..sort((a, b) {
      final c = (b['data'] as String).compareTo(a['data'] as String);
      return c != 0 ? c : ((b['criadoEm'] as String?) ?? '').compareTo((a['criadoEm'] as String?) ?? '');
    });
  return lista.take(Momentos.maximoNaFaixa).toList();
}

/// Resposta de arquivo com suporte a "Range" (o Safari só toca vídeo assim).
Future<Response> respostaComRange(Request req, File f, String tipo) async {
  final tamanho = await f.length();
  final headers = {
    'content-type': tipo,
    'accept-ranges': 'bytes',
    'cache-control': 'public, max-age=31536000, immutable',
  };
  final range = req.headers['range'];
  final m = range == null ? null : RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range.trim());
  if (m == null || (m[1]!.isEmpty && m[2]!.isEmpty)) {
    return Response.ok(req.method == 'HEAD' ? null : f.openRead(), headers: {...headers, 'content-length': '$tamanho'});
  }
  int inicio, fim;
  if (m[1]!.isEmpty) {
    // "bytes=-500": os últimos 500 bytes.
    final n = int.parse(m[2]!);
    inicio = max(0, tamanho - n);
    fim = tamanho - 1;
  } else {
    inicio = int.parse(m[1]!);
    fim = m[2]!.isEmpty ? tamanho - 1 : min(int.parse(m[2]!), tamanho - 1);
  }
  if (inicio >= tamanho || inicio > fim) {
    return Response(416, headers: {'content-range': 'bytes */$tamanho'});
  }
  return Response(206,
      body: req.method == 'HEAD' ? null : f.openRead(inicio, fim + 1),
      headers: {...headers, 'content-range': 'bytes $inicio-$fim/$tamanho', 'content-length': '${fim - inicio + 1}'});
}

// ---------- Prévia do link (WhatsApp, Facebook, Telegram...) ----------

/// Largura e altura da imagem da prévia: o formato que o WhatsApp mostra grande.
const larguraPrevia = 1200, alturaPrevia = 630;

String _escaparHtml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Etiquetas Open Graph para a prévia do link. Os robôs dos aplicativos não rodam JavaScript:
/// só leem o HTML que o servidor manda.
String etiquetasPrevia({
  required String titulo,
  required String descricao,
  String? url,
  required String site,
  String? imagem,
  int? largura,
  int? altura,
}) {
  final t = _escaparHtml(titulo), d = _escaparHtml(descricao);
  return [
    '<meta property="og:type" content="website">',
    '<meta property="og:locale" content="pt_BR">',
    '<meta property="og:site_name" content="${_escaparHtml(site)}">',
    '<meta property="og:title" content="$t">',
    '<meta property="og:description" content="$d">',
    if (url != null) '<meta property="og:url" content="${_escaparHtml(url)}">',
    if (imagem != null) ...[
      '<meta property="og:image" content="${_escaparHtml(imagem)}">',
      if (imagem.startsWith('https://')) '<meta property="og:image:secure_url" content="${_escaparHtml(imagem)}">',
      '<meta property="og:image:type" content="${imagem.endsWith('.png') ? 'image/png' : 'image/jpeg'}">',
      if (largura != null) '<meta property="og:image:width" content="$largura">',
      if (altura != null) '<meta property="og:image:height" content="$altura">',
      '<meta property="og:image:alt" content="$t">',
    ],
    '<meta name="twitter:card" content="${imagem != null && (largura ?? 0) >= 600 ? 'summary_large_image' : 'summary'}">',
  ].join('\n');
}

/// Põe [etiquetas] logo no começo do <head> (depois do charset) e troca o <title> (se [titulo] vier).
/// O WhatsApp no celular lê só o começo da página: depois do CSS embutido ele não acha a imagem.
String comPrevia(String html, String etiquetas, {String? titulo}) {
  var r = html;
  if (titulo != null) r = r.replaceFirst(RegExp(r'<title>[^<]*</title>'), '<title>${_escaparHtml(titulo)}</title>');
  final charset = RegExp(r'<meta charset[^>]*>', caseSensitive: false).firstMatch(r);
  final head = RegExp(r'<head(\s[^>]*)?>', caseSensitive: false).firstMatch(r);
  final i = charset?.end ?? head?.end;
  return i == null ? r : '${r.substring(0, i)}\n$etiquetas${r.substring(i)}';
}

/// Recorta a foto para 1200×630 (centro), em JPEG leve: o WhatsApp ignora imagens pesadas.
Uint8List imagemPrevia(Uint8List jpeg) {
  final foto = img.decodeImage(jpeg);
  if (foto == null) throw const FormatException('Imagem inválida.');
  final escala = max(larguraPrevia / foto.width, alturaPrevia / foto.height);
  final redimensionada = img.copyResize(foto,
      width: (foto.width * escala).ceil(), height: (foto.height * escala).ceil(), interpolation: img.Interpolation.average);
  final recorte = img.copyCrop(redimensionada,
      x: (redimensionada.width - larguraPrevia) ~/ 2,
      y: (redimensionada.height - alturaPrevia) ~/ 2,
      width: larguraPrevia,
      height: alturaPrevia);
  return img.encodeJpg(recorte, quality: 78);
}

/// Imagem padrão da prévia sem foto: o logo claro no centro, sobre o fundo escuro do site.
Uint8List imagemPreviaLogo(Uint8List png) {
  final fundo = img.Image(width: larguraPrevia, height: alturaPrevia, numChannels: 3);
  img.fill(fundo, color: img.ColorRgb8(0x12, 0x13, 0x18));
  final logo = img.decodePng(png);
  if (logo != null) {
    final l = img.copyResize(logo, width: 860, interpolation: img.Interpolation.average);
    img.compositeImage(fundo, l, dstX: (larguraPrevia - l.width) ~/ 2, dstY: (alturaPrevia - l.height) ~/ 2);
  }
  return img.encodeJpg(fundo, quality: 85);
}

/// Título e descrição da prévia de cada página pública (as demais usam o <title> da própria página).
const previasPaginas = <String, (String, String)>{
  'oracao.html': ('Pedido de oração', 'Envie seu pedido de oração. A igreja ora por você.'),
  'mensagens.html': ('Caixa de mensagens', 'Mensagens da igreja para você.'),
  'autorizar.html': ('Autorização de uso de dados', 'Leia o termo e confirme a autorização (LGPD).'),
  'minha-escala.html': ('Minha Escala', 'Veja quando você serve, as músicas e ensaie.'),
  'convidado.html': ('Sua escala', 'Veja os cultos em que você vai servir.'),
  'bazar.html': ('Bazar da Igreja', 'Datas, horários e destaques do Bazar da igreja.'),
  'visitante.html': ('Seja bem-vindo', 'Deixe seu contato: queremos conhecer você.'),
  'cadastro.html': ('Cadastro de membros', 'Faça ou atualize o seu cadastro na igreja.'),
  'devocional.html': ('Devocionais', 'Um devocional para você ler hoje.'),
  'inscricao.html': ('Inscrição', 'Faça a sua inscrição.'),
  'painel.html': ('DiakoHub', 'Área da equipe da igreja.'),
  'ajuda-agenda-celular.html': ('Agenda da igreja no celular', 'Coloque a agenda da igreja no calendário do seu celular.'),
};

/// Título da página sem o sufixo (" — DiakoHub", " — Igreja ...").
String tituloDaPagina(String html) {
  final t = RegExp(r'<title>([^<]*)</title>').firstMatch(html)?.group(1)?.trim() ?? '';
  return t.split(' — ').first.trim();
}

/// Texto da prévia: "8 fotos · 13/12/2026" ou "1 vídeo · 13/12/2026".
String descricaoMomento(Map<String, dynamic> m) {
  final midias = (m['midias'] as List? ?? const []).cast<Map>();
  final fotos = midias.where((x) => x['tipo'] == 'foto').length, videos = midias.length - fotos;
  final partes = [
    if (fotos > 0) '$fotos ${fotos == 1 ? 'foto' : 'fotos'}',
    if (videos > 0) '$videos ${videos == 1 ? 'vídeo' : 'vídeos'}',
  ];
  final data = (m['data'] as String).split('-').reversed.join('/');
  return [...partes, data].join(' · ');
}
