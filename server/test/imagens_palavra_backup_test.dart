import 'dart:io';

import 'package:archive/archive.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/imagens_palavra.dart';
import 'package:diako_server/store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('imagens das Palavras vão no backup e voltam na restauração, sem misturar com os cartazes', () async {
    final tmp = await Directory.systemTemp.createTemp('imagens_palavra_backup');
    final dados = p.join(tmp.path, 'data');
    final cartazes = p.join(dados, 'cartazes');
    final store = Store(dados);
    try {
      await store.carregar();
      await store.salvar('palavras', {'id': 'p1', 'titulo': 'T', 'autorId': 'u'});
      final pasta = Directory(ImagensPalavra(cartazes).pasta);
      await pasta.create(recursive: true);
      const nome = 'abcdef0123456789abcd.jpg';
      final arquivo = File(p.join(pasta.path, nome));
      await arquivo.writeAsBytes([1, 2, 3]);
      await File(p.join(pasta.path, 'outro.txt')).writeAsString('x');

      final backup = Backup(pastaDados: dados, pastaCartazes: cartazes);
      final zip = await backup.gerarZip();
      final conteudo = ZipDecoder().decodeBytes(zip);
      expect(conteudo.findFile('palavras-imagens/$nome'), isNotNull);
      expect(conteudo.files.any((f) => f.name.startsWith('cartazes/') && f.name.contains(nome)), isFalse);
      expect(conteudo.files.any((f) => f.name.contains('outro.txt')), isFalse);

      // Imagem que não estava no backup sai; a do backup volta.
      await arquivo.delete();
      const sobra = '0123456789abcdef0123.jpg';
      await File(p.join(pasta.path, sobra)).writeAsBytes([9]);
      final resumo = await Restauracao(store: store, backup: backup, pastaDados: dados, pastaCartazes: cartazes).restaurar(zip);
      expect(await arquivo.readAsBytes(), [1, 2, 3]);
      expect(File(p.join(pasta.path, sobra)).existsSync(), isFalse);
      expect(resumo.imagensPalavra, 1);
    } finally {
      await store.fechar();
      await tmp.delete(recursive: true);
    }
  });
}
