import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'cartazes.dart';
import 'galeria.dart';

/// Imagens das Palavras (mapas, fotos, ilustrações) para projetar durante a pregação. Ficam numa
/// subpasta "palavras" da pasta de cartazes: com o servidor no PC do Holyrics, já é a pasta de
/// imagens dele (DiakoHub/palavras); na internet, o agente copia a subpasta para o PC da igreja.
/// Não aparecem na lista de cartazes. Os dados de cada imagem (legenda, legenda no telão) ficam
/// na própria Palavra, em "imagens".
class ImagensPalavra {
  ImagensPalavra(String pastaCartazes) : pasta = p.join(pastaCartazes, subpasta);

  static const subpasta = 'palavras';

  final String pasta;

  static const tamanhoMaximo = 10 * 1024 * 1024;

  /// Nomes gerados pelo servidor: "<hex>.jpg" (imagem) e "<hex>-m.jpg" (miniatura).
  static bool nomeValido(String nome) => Galeria.nomeValido(nome);

  File? arquivo(String nome) => nomeValido(nome) ? File(p.join(pasta, nome)) : null;

  /// Trata (de pé, no máximo 1920 px, sem EXIF) e grava a imagem com a miniatura.
  /// Lança [FormatException] com a mensagem para o usuário.
  Future<({String arquivo, String miniatura, int largura, int altura})> salvar(Uint8List bytes) async {
    if (bytes.isEmpty) throw const FormatException('Arquivo vazio.');
    if (bytes.length > tamanhoMaximo) throw const FormatException('Imagem maior que 10 MB.');
    if (Cartazes.tipoImagem(bytes) == null) throw const FormatException('Envie uma imagem JPG ou PNG.');
    final r = await Isolate.run(() => processarFoto(bytes));
    await Directory(pasta).create(recursive: true);
    final rng = Random.secure();
    final base = List.generate(10, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final arquivo = '$base.jpg', miniatura = '$base-m.jpg';
    await File(p.join(pasta, arquivo)).writeAsBytes(r.foto, flush: true);
    await File(p.join(pasta, miniatura)).writeAsBytes(r.miniatura, flush: true);
    return (arquivo: arquivo, miniatura: miniatura, largura: r.largura, altura: r.altura);
  }

  Future<void> excluir(Iterable<String> nomes) async {
    for (final nome in nomes) {
      final f = arquivo(nome);
      if (f != null && await f.exists()) await f.delete();
    }
  }

  /// Arquivos gravados (para o agente e o backup): nome, tamanho e data.
  Future<List<({String nome, int tamanho, DateTime modificado})>> listar() async {
    final dir = Directory(pasta);
    if (!await dir.exists()) return [];
    final lista = <({String nome, int tamanho, DateTime modificado})>[];
    await for (final e in dir.list()) {
      final nome = p.basename(e.path);
      if (e is! File || !nomeValido(nome)) continue;
      final s = await e.stat();
      lista.add((nome: nome, tamanho: s.size, modificado: s.modified));
    }
    return lista;
  }
}
