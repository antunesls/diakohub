import 'dart:convert';
import 'dart:io';

import 'package:diako_server/migracao_biografias.dart';
import 'package:diako_server/backup.dart';
import 'package:diako_server/store.dart';
import 'package:test/test.dart';

Map<String, dynamic> musica(String id, String cantor, {String bio = '', String compositor = '', String bioCompositor = ''}) => {
  'id': id, 'titulo': 'Música $id', 'cantor': cantor, 'compositor': compositor,
  'biografiaCantor': bio, 'biografiaCompositor': bioCompositor, 'status': 'OK', 'ativo': true,
};

void main() {
  test('prévia reúne nomes claros e as duas funções, sem modificar os dados de origem', () {
    final dados = [musica('1', 'Ana', bio: 'Sua biografia', compositor: 'Ana', bioCompositor: 'Sua biografia'),
      musica('2', ' ANA ', bio: 'Sua biografia')];
    final antes = jsonEncode(dados);
    final plano = planejarBiografias(dados, []);
    expect(jsonEncode(dados), antes);
    expect(plano.artistas, hasLength(1));
    expect(plano.artistas.single['biografia'], 'Sua biografia');
    final id = plano.artistas.single['id'];
    expect(plano.musicas.first['cantorIds'], [id]);
    expect(plano.musicas.first['compositorIds'], [id]);
    expect(plano.musicas.last['cantorIds'], [id]);
    expect(plano.musicas.first.containsKey('biografiaCantor'), isFalse);
    expect(plano.pendencias, isEmpty);
    expect(planejarBiografias(plano.musicas, plano.artistas).alterou, isFalse);
  });

  test('reutiliza perfil, preenche só biografia vazia e preserva os demais campos', () {
    final plano = planejarBiografias([musica('1', 'Ana', bio: 'Texto')], [
      {'id': 'existente', 'nome': 'ANA', 'biografia': '', 'foto': 'https://example.com/foto', 'links': ['https://example.com']}
    ]);
    expect(plano.artistas, hasLength(1));
    expect(plano.artistas.single['biografia'], 'Texto');
    expect(plano.artistas.single['foto'], 'https://example.com/foto');
    expect(plano.musicas.single['cantorIds'], ['existente']);
  });

  test('nomes compostos ambíguos, placeholders e textos diferentes ficam intactos para revisão', () {
    final dados = [musica('1', 'Ana / Bia', bio: 'Texto coletivo'), musica('2', 'Não localizado', bio: 'Texto'),
      musica('3', 'Ana', bio: 'Versão A'), musica('4', 'Ana', bio: 'Versão B')];
    final plano = planejarBiografias(dados, []);
    expect(plano.artistas, isEmpty);
    expect(plano.musicas, dados);
    expect(plano.pendencias, hasLength(4));
    expect(plano.alterou, isFalse);
  });

  test('conflitos com perfil existente, homônimos e vínculos divergentes nunca sobrescrevem dados', () {
    final dados = [musica('1', 'Ana', bio: 'Antiga'), musica('2', 'Bia', bio: 'Texto'),
      {...musica('3', 'Clara', bio: 'Texto'), 'cantorIds': ['outro']}];
    final artistas = [
      {'id': 'a', 'nome': 'Ana', 'biografia': 'Revisada'},
      {'id': 'b1', 'nome': 'Bia', 'biografia': ''}, {'id': 'b2', 'nome': 'BIA', 'biografia': ''},
      {'id': 'c', 'nome': 'Clara', 'biografia': ''}, {'id': 'outro', 'nome': 'Outra pessoa', 'biografia': ''},
    ];
    final plano = planejarBiografias(dados, artistas);
    expect(plano.musicas, dados); expect(plano.artistas, artistas);
    expect(plano.pendencias, hasLength(3));
  });

  test('nome incompleto não toma perfil pelo nome completo e IDs são estáveis entre prévias', () {
    final dados = [musica('1', 'Ana Maria', bio: 'Texto')];
    final artistas = [{'id': 'a', 'nome': 'Ana', 'nomeCompleto': 'Ana Maria', 'biografia': 'Outro texto'}];
    final um = planejarBiografias(dados, artistas);
    expect(um.artistas, artistas); expect(um.musicas, dados);
    expect(um.pendencias, hasLength(1));
    expect(planejarBiografias([musica('2', 'Clara')], []).artistas,
      planejarBiografias([musica('2', 'Clara')], []).artistas);
  });

  test('aplicação faz backup e relatório antes de gravar e não duplica ao repetir', () async {
    final pasta = await Directory.systemTemp.createTemp('biografias-teste');
    final store = Store(pasta.path); await store.carregar();
    try {
      await store.salvar('repertorio', musica('1', 'Ana', bio: 'Texto'));
      final resultado = await migrarBiografias(store);
      expect(resultado.alterou, isTrue);
      expect(store.listar('artistasRepertorio'), hasLength(1));
      expect(store.listar('repertorio').single.containsKey('biografiaCantor'), isFalse);
      final registro = store.listar('migracoesBiografias').single;
      expect((registro['repertorio'] as List).single['biografiaCantor'], 'Texto');
      expect(registro['estado'], 'concluido');
      final backup = Backup(pastaDados: pasta.path, pastaDestino: '${pasta.path}/backups', horario: () => '03:00', manter: () => 3);
      final zip = await backup.gerarZip();
      await store.substituir('migracoesBiografias', []);
      await Restauracao(store: store, backup: backup, pastaDados: pasta.path, pastaCartazes: '${pasta.path}/cartazes').restaurar(zip);
      expect(store.listar('migracoesBiografias').single['repertorio'], registro['repertorio']);
      expect((await migrarBiografias(store)).alterou, isFalse);
    } finally { await store.fechar(); await pasta.delete(recursive: true); }
  });

  test('falha ao gravar artistas não remove biografias da música', () async {
    final pasta = await Directory.systemTemp.createTemp('biografias-falha');
    var falhar = false;
    final store = Store(pasta.path, gravar: (caminho, conteudo) async {
      if (falhar && caminho.endsWith('artistasRepertorio.json')) throw const FileSystemException('Falha simulada');
      await Store.gravarArquivo(caminho, conteudo);
    });
    await store.carregar();
    try {
      await store.salvar('repertorio', musica('1', 'Ana', bio: 'Texto')); falhar = true;
      await expectLater(migrarBiografias(store), throwsA(isA<FileSystemException>()));
      expect(store.listar('repertorio').single['biografiaCantor'], 'Texto');
    } finally { await store.fechar(); await pasta.delete(recursive: true); }
  });

  test('interrupção após gravar artistas retoma sem duplicar nem perder a origem', () async {
    final pasta = await Directory.systemTemp.createTemp('biografias-retomada');
    var falhar = false;
    final store = Store(pasta.path, gravar: (caminho, conteudo) async {
      if (falhar && caminho.endsWith('repertorio.json')) throw const FileSystemException('Falha simulada');
      await Store.gravarArquivo(caminho, conteudo);
    });
    await store.carregar();
    try {
      await store.salvar('repertorio', musica('1', 'Ana', bio: 'Texto')); falhar = true;
      await expectLater(migrarBiografias(store), throwsA(isA<FileSystemException>()));
      expect(store.listar('artistasRepertorio'), hasLength(1));
      expect(store.listar('repertorio').single['biografiaCantor'], 'Texto');
      falhar = false; await migrarBiografias(store);
      expect(store.listar('artistasRepertorio'), hasLength(1));
      expect(store.listar('repertorio').single.containsKey('biografiaCantor'), isFalse);
    } finally { await store.fechar(); await pasta.delete(recursive: true); }
  });
}
