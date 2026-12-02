import 'dart:convert';
import 'dart:io';

import 'package:diako_server/migracao_biografias.dart';
import 'package:diako_server/store.dart';
import 'package:path/path.dart' as p;

/// Uso: dart run bin/migrar_biografias.dart <pasta-data> [--aplicar-servidor-parado]
/// Por padrão apenas lê as duas coleções e imprime a prévia; não cria arquivos.
Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2 || (args.length == 2 && args[1] != '--aplicar-servidor-parado')) {
    stderr.writeln('Uso: migrar_biografias <pasta-data> [--aplicar-servidor-parado]'); exitCode = 64; return;
  }
  final pasta = args.first;
  Future<List<Map<String, dynamic>>> ler(String nome) async {
    final f = File(p.join(pasta, '$nome.json'));
    if (!await f.exists()) {
      if (nome == 'repertorio') throw const FileSystemException('Repertório não encontrado.');
      return [];
    }
    return [for (final d in jsonDecode(await f.readAsString()) as List) Map<String, dynamic>.from(d as Map)];
  }
  if (args.length == 1) {
    final plano = planejarBiografias(await ler('repertorio'), await ler('artistasRepertorio'));
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(plano.relatorio));
    return;
  }
  await ler('repertorio'); // Recusa caminho errado antes de Store.carregar criar uma pasta vazia.
  final store = Store(pasta); await store.carregar();
  try {
    final plano = await migrarBiografias(store);
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(plano.relatorio));
  } finally { await store.fechar(); }
}
