import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'cartazes.dart';

/// Fotos do carrossel da página inicial, gravadas em data/galeria/ (separadas dos cartazes do
/// telão: não vão para o Holyrics nem para o agente). Os dados de cada foto (legenda, ordem,
/// visível) ficam na coleção "galeria" do Store.
class Galeria {
  Galeria(String pastaDados) : pasta = p.join(pastaDados, 'galeria');

  final String pasta;

  static const tamanhoMaximo = 15 * 1024 * 1024;
  static const maximoFotos = 30;
  static const larguraMaxima = 1920;
  static const larguraMiniatura = 480;

  /// Acima disso a foto nem é aberta (memória do servidor).
  static const pixelsMaximos = 40 * 1000 * 1000;

  /// Nomes gerados pelo servidor: "<hex>.jpg" (foto) e "<hex>-m.jpg" (miniatura).
  static bool nomeValido(String nome) => RegExp(r'^[0-9a-f]{20}(-m)?\.jpg$').hasMatch(nome);

  File? arquivo(String nome) => nomeValido(nome) ? File(p.join(pasta, nome)) : null;

  /// Processa e grava a foto. Lança [FormatException] com a mensagem para o usuário.
  Future<({String arquivo, String miniatura, int largura, int altura})> salvar(Uint8List bytes) async {
    if (bytes.isEmpty) throw const FormatException('Arquivo vazio.');
    if (bytes.length > tamanhoMaximo) throw const FormatException('Foto maior que 15 MB.');
    if (Cartazes.tipoImagem(bytes) == null) throw const FormatException('Envie uma foto JPG ou PNG.');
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
}

/// Só a imagem principal de um JPEG: corta no fim dela (marcador EOI depois dos dados).
/// Celulares (Samsung, por exemplo) gravam outras imagens depois da principal no mesmo
/// arquivo, e o decodificador recusa ("Duplicate JPG frame data found"). Lê a estrutura de
/// segmentos, sem confundir com o EOI da miniatura que fica dentro do EXIF. Arquivo que não
/// segue a estrutura volta inteiro.
Uint8List imagemPrincipalJpeg(Uint8List b) {
  final n = b.length;
  if (n < 4 || b[0] != 0xFF || b[1] != 0xD8) return b;
  var i = 2;
  while (i + 1 < n) {
    if (b[i] != 0xFF) return b;
    while (i + 1 < n && b[i + 1] == 0xFF) {
      i++; // bytes de preenchimento antes do marcador
    }
    if (i + 1 >= n) return b;
    final m = b[i + 1];
    i += 2;
    if (m == 0xD9) return i == n ? b : Uint8List.sublistView(b, 0, i);
    if (m == 0x01 || (m >= 0xD0 && m <= 0xD7)) continue; // marcadores sem tamanho
    if (i + 1 >= n) return b;
    final tamanho = (b[i] << 8) | b[i + 1];
    if (tamanho < 2) return b;
    i += tamanho;
    if (m == 0xDA) {
      // Dados da imagem até o próximo marcador de verdade (FF00 é byte escapado; FFD0–D7, reinício).
      while (i + 1 < n) {
        if (b[i] == 0xFF) {
          final x = b[i + 1];
          if (x == 0x00 || (x >= 0xD0 && x <= 0xD7)) {
            i += 2;
            continue;
          }
          if (x == 0xFF) {
            i++;
            continue;
          }
          break;
        }
        i++;
      }
    }
  }
  return b;
}

/// Deixa a foto de pé (orientação do celular), reduz para no máximo [larguraMaxima] px e
/// regrava em JPEG sem os metadados EXIF (que podem trazer a localização GPS de onde foi tirada).
({Uint8List foto, Uint8List miniatura, int largura, int altura}) processarFoto(
  Uint8List bytes, {
  int larguraMaxima = Galeria.larguraMaxima,
  int larguraMiniatura = Galeria.larguraMiniatura,
}) {
  bytes = imagemPrincipalJpeg(bytes);
  final decoder = img.findDecoderForData(bytes);
  img.DecodeInfo? info;
  try {
    info = decoder?.startDecode(bytes);
  } on img.ImageException {
    info = null;
  }
  if (decoder == null || info == null) throw const FormatException('Não foi possível ler a imagem.');
  if (info.width * info.height > Galeria.pixelsMaximos) {
    throw const FormatException('Foto com resolução alta demais. Reduza o tamanho e envie de novo.');
  }
  img.Image? foto;
  try {
    foto = decoder.decode(bytes);
  } on img.ImageException {
    foto = null;
  }
  if (foto == null) throw const FormatException('Não foi possível ler a imagem.');
  foto = img.bakeOrientation(foto);
  if (foto.hasAlpha) {
    // PNG com transparência: fundo branco (o JPEG não tem transparência).
    final fundo = img.Image(width: foto.width, height: foto.height);
    img.fill(fundo, color: img.ColorRgb8(255, 255, 255));
    foto = img.compositeImage(fundo, foto);
  }
  if (foto.width > larguraMaxima) {
    foto = img.copyResize(foto, width: larguraMaxima, interpolation: img.Interpolation.average);
  }
  final miniatura = img.copyResize(foto, width: larguraMiniatura, interpolation: img.Interpolation.average);
  foto.exif = img.ExifData();
  miniatura.exif = img.ExifData();
  return (
    foto: img.encodeJpg(foto, quality: 82),
    miniatura: img.encodeJpg(miniatura, quality: 78),
    largura: foto.width,
    altura: foto.height,
  );
}
