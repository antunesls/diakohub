import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Extrai texto Latin-1 dos streams reais para regressões das fontes base.
/// A renderização externa complementa esta leitura (não é um parser geral de PDF).
String textoPdf(Uint8List bytes) {
  final raw = latin1.decode(bytes);
  final streams = <String>[];
  for (final m in RegExp(r'stream\r?\n').allMatches(raw)) {
    final fim = raw.indexOf('endstream', m.end);
    if (fim < 0) continue;
    var data = bytes.sublist(m.end, fim);
    try {
      data = Uint8List.fromList(zlib.decode(data));
    } catch (_) {}
    streams.add(latin1.decode(data));
  }
  return RegExp(r'\((?:\\.|[^\\)])*\)')
      .allMatches(streams.join('\n'))
      .map((m) => m[0]!
          .substring(1, m[0]!.length - 1)
          .replaceAllMapped(RegExp(r'\\([()\\])'), (m) => m[1]!))
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ');
}
