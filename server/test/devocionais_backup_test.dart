import 'dart:io';

import 'package:archive/archive.dart';
import 'package:diako_server/anexos_casa.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('fotos dos devocionais vão no backup e voltam na restauração', () async {
    final tmp = await Directory.systemTemp.createTemp('devocionais_backup');
    final dados = p.join(tmp.path, 'data');
    final store = Store(dados);
    try {
      await store.carregar();
      const nome = 'abcdef0123456789abcd.jpg';
      await store.salvar('devocionais', {'id': 'd1', 'titulo': 'T', 'foto': nome});
      final pasta = Directory(AnexosCasa.devocionais(dados).pasta);
      await pasta.create(recursive: true);
      final arquivo = File(p.join(pasta.path, nome));
      await arquivo.writeAsBytes([1, 2, 3]);
      // Nome fora do padrão nunca entra no ZIP.
      await File(p.join(pasta.path, 'outro.txt')).writeAsString('x');

      final backup = Backup(pastaDados: dados);
      final zip = await backup.gerarZip();
      final conteudo = ZipDecoder().decodeBytes(zip);
      expect(conteudo.findFile('devocionais-fotos/$nome'), isNotNull);
      expect(conteudo.files.any((f) => f.name.contains('outro.txt')), isFalse);

      await arquivo.delete();
      await Restauracao(store: store, backup: backup, pastaDados: dados, pastaCartazes: p.join(dados, 'cartazes'))
          .restaurar(zip);
      expect(await arquivo.readAsBytes(), [1, 2, 3]);
      expect(store.buscar('devocionais', 'd1')?['foto'], nome);
    } finally {
      await store.fechar();
      await tmp.delete(recursive: true);
    }
  });
}
