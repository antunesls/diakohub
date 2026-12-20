import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:diako_core/diako_core.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../sync/server_api.dart';
import 'blur_cartaz.dart';

const _largura = 1920.0;
const _altura = 1080.0;

/// Pega o cartaz [caminho] no servidor, monta o slide com [titulo] e [texto] por cima (desfocado
/// conforme [nivel]) e envia o PNG ao Holyrics. Retorna o caminho da imagem nova para o ShowImage.
/// Usado pela prévia e pelo Modo Culto, para o telão mostrar o mesmo slide nos dois.
Future<String> cartazComTextoNoServidor({
  required ServerApi api,
  required String caminho,
  required String titulo,
  required String texto,
  required NivelBlur nivel,
  bool negritoTitulo = false,
}) async {
  final cartaz = (await api.cartazes()).where((c) => c.holyrics == caminho).firstOrNull;
  if (cartaz == null) throw ServidorException('O cartaz "$caminho" não está no servidor.');
  final resposta = await http.get(Uri.parse(cartaz.url));
  if (resposta.statusCode != 200) throw ServidorException('Não foi possível ler o cartaz.');
  final png = await montarCartazComTexto(
    cartaz: resposta.bodyBytes,
    titulo: titulo,
    texto: texto,
    nivel: nivel,
    negritoTitulo: negritoTitulo,
  );
  return api.enviarCartaz('recado-${nivel.name}.png', png);
}

/// Monta o slide de um recado sobre o cartaz, no tamanho do telão (1920x1080):
/// o cartaz em tela cheia, desfocado conforme [nivel], escurecido, com título e texto por cima.
/// Retorna um PNG.
Future<Uint8List> montarCartazComTexto({
  required Uint8List cartaz,
  required String titulo,
  required String texto,
  required NivelBlur nivel,
  bool negritoTitulo = false,
}) async {
  final fundo = (await (await ui.instantiateImageCodec(cartaz)).getNextFrame()).image;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, _largura, _altura));

  // Cobre a tela inteira. A margem extra (fora da tela) evita bordas transparentes no desfoque.
  final origem = ui.Rect.fromLTWH(0, 0, fundo.width.toDouble(), fundo.height.toDouble());
  final escala = math.max(_largura / origem.width, _altura / origem.height);
  final cobre = ui.Rect.fromCenter(
    center: const ui.Offset(_largura / 2, _altura / 2),
    width: origem.width * escala,
    height: origem.height * escala,
  ).inflate(nivel.sigma * 3);
  final paint = ui.Paint();
  if (nivel.sigma > 0) {
    paint.imageFilter = ui.ImageFilter.blur(sigmaX: nivel.sigma, sigmaY: nivel.sigma);
  }
  canvas.drawImageRect(fundo, origem, cobre, paint);
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, _largura, _altura),
    ui.Paint()..color = const Color(0x80000000),
  );

  const branco = Color(0xFFFFFFFF);
  final tituloTexto = TextPainter(
    text: TextSpan(
      text: titulo,
      style: TextStyle(color: branco, fontSize: 96, fontWeight: negritoTitulo ? FontWeight.bold : FontWeight.normal),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 1600);
  final corpo = texto.trim();
  final corpoTexto = corpo.isEmpty
      ? null
      : (TextPainter(
          text: TextSpan(text: corpo, style: const TextStyle(color: branco, fontSize: 56)),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 1600));

  final altura = tituloTexto.height + (corpoTexto == null ? 0 : 48 + corpoTexto.height);
  var y = (_altura - altura) / 2;
  tituloTexto.paint(canvas, ui.Offset((_largura - tituloTexto.width) / 2, y));
  if (corpoTexto != null) {
    y += tituloTexto.height + 48;
    corpoTexto.paint(canvas, ui.Offset((_largura - corpoTexto.width) / 2, y));
  }

  final imagem = await recorder.endRecording().toImage(_largura.toInt(), _altura.toInt());
  final png = await imagem.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

/// Baixa a imagem da Palavra, monta o slide com a legenda por cima e envia o PNG ao Holyrics.
/// Retorna o caminho da imagem nova para o ShowImage.
Future<String> imagemComLegendaNoServidor({
  required ServerApi api,
  required String palavraId,
  required ImagemPalavra imagem,
}) async {
  final resposta = await http.get(
    Uri.parse('${api.base}/api/palavras/${Uri.encodeComponent(palavraId)}/imagens/${Uri.encodeComponent(imagem.arquivo)}'),
    headers: api.autorizacao,
  );
  if (resposta.statusCode != 200) throw ServidorException('Não foi possível ler a imagem "${imagem.legenda}".');
  final png = await montarImagemComLegenda(imagem: resposta.bodyBytes, legenda: imagem.legenda);
  return api.enviarCartaz('palavra-legenda.png', png);
}

/// Slide de uma imagem da Palavra com a legenda (1920x1080): a imagem inteira, sem cortar, sobre
/// fundo preto, e a legenda numa faixa escura embaixo. Retorna um PNG.
Future<Uint8List> montarImagemComLegenda({required Uint8List imagem, required String legenda}) async {
  final foto = (await (await ui.instantiateImageCodec(imagem)).getNextFrame()).image;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, _largura, _altura));
  canvas.drawRect(const ui.Rect.fromLTWH(0, 0, _largura, _altura), ui.Paint()..color = const Color(0xFF000000));

  // Cabe inteira na tela (mapas e gráficos não podem perder as bordas).
  final origem = ui.Rect.fromLTWH(0, 0, foto.width.toDouble(), foto.height.toDouble());
  final escala = math.min(_largura / origem.width, _altura / origem.height);
  final destino = ui.Rect.fromCenter(
    center: const ui.Offset(_largura / 2, _altura / 2),
    width: origem.width * escala,
    height: origem.height * escala,
  );
  canvas.drawImageRect(foto, origem, destino, ui.Paint()..filterQuality = ui.FilterQuality.high);

  final texto = TextPainter(
    text: TextSpan(
      text: legenda.trim(),
      style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 64, fontWeight: FontWeight.bold),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    maxLines: 2,
    ellipsis: '…',
  )..layout(maxWidth: 1720);
  final faixa = texto.height + 64;
  canvas.drawRect(ui.Rect.fromLTWH(0, _altura - faixa, _largura, faixa), ui.Paint()..color = const Color(0xA6000000));
  texto.paint(canvas, ui.Offset((_largura - texto.width) / 2, _altura - faixa + 32));

  final pronta = await recorder.endRecording().toImage(_largura.toInt(), _altura.toInt());
  final png = await pronta.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}
