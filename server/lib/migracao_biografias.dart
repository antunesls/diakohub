import 'dart:convert';
import 'package:crypto/crypto.dart';

import 'repertorio.dart';
import 'store.dart';

/// Prévia determinística: nunca altera os mapas recebidos nem adivinha separações de nomes.
class PlanoBiografias {
  PlanoBiografias(this.musicas, this.artistas, this.pendencias, this.transferencias, this.alterou);
  final List<Map<String, dynamic>> musicas, artistas, pendencias, transferencias;
  final bool alterou;

  Map<String, dynamic> get resumo => {
    'musicas': musicas.length, 'artistas': artistas.length,
    'biografiasTransferidas': transferencias.length, 'pendencias': pendencias.length, 'alterou': alterou,
  };
  Map<String, dynamic> get relatorio => {...resumo, 'transferencias': transferencias, 'revisar': pendencias};
}

String _nome(String valor) => valor.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
String _texto(String valor) => valor.trim().replaceAll(RegExp(r'\s+'), ' ');
bool _nomeClaro(String nome) => nome.isNotEmpty && nome.length <= 120 &&
    !RegExp(r'[/,;|&+()\n\r]|\b(e|com|feat\.?|ft\.?)\b', caseSensitive: false).hasMatch(nome) &&
    !{'não localizado', 'nao localizado', 'desconhecido', 'não informado', 'nao informado',
      'tradicional', 'domínio público', 'dominio publico', 'vários', 'varios', '-', '?', 'n/a'}.contains(_nome(nome));

PlanoBiografias planejarBiografias(List<Map<String, dynamic>> musicas, List<Map<String, dynamic>> artistas) {
  final novas = [for (final m in musicas) Map<String, dynamic>.from(m)];
  final perfis = [for (final a in artistas) Map<String, dynamic>.from(a)];
  final pendencias = <Map<String, dynamic>>[], transferencias = <Map<String, dynamic>>[];
  final grupos = <String, List<({int indice, String nome, String campo, String vinculo, String bio})>>{};
  void pendente(int indice, String campo, String nome, String motivo) {
    pendencias.add({'musicaId': musicas[indice]['id'], 'titulo': musicas[indice]['titulo'],
      'campo': campo, 'nome': nome, 'motivo': motivo});
  }
  for (var i = 0; i < musicas.length; i++) {
    final m = musicas[i];
    for (final (nomeCampo, campo, vinculo) in [
      ('cantor', 'biografiaCantor', 'cantorIds'), ('compositor', 'biografiaCompositor', 'compositorIds'),
    ]) {
      final nome = (m[nomeCampo] as String? ?? '').trim(), bio = m[campo] as String? ?? '';
      if (!_nomeClaro(nome)) {
        if (nome.isNotEmpty || bio.isNotEmpty) pendente(i, campo, nome, 'Nome ausente, composto ou ambíguo; revisar sem separar automaticamente.');
        continue;
      }
      grupos.putIfAbsent(_nome(nome), () => []).add((indice: i, nome: nome, campo: campo, vinculo: vinculo, bio: bio));
    }
  }
  for (final grupo in grupos.entries) {
    final refs = grupo.value;
    final encontrados = perfis.where((a) => _nome(a['nome'] as String? ?? '') == grupo.key ||
      ((a['nomeCompleto'] as String? ?? '').isNotEmpty && _nome(a['nomeCompleto'] as String) == grupo.key)).toList();
    String? motivo;
    Map<String, dynamic>? perfil;
    if (encontrados.length > 1) motivo = 'Mais de um cadastro corresponde ao nome.';
    else if (encontrados.length == 1) {
      perfil = encontrados.single;
      if (_nome(perfil['nome'] as String? ?? '') != grupo.key) motivo = 'Coincide apenas com nome completo; confirmar identidade.';
    }
    final bios = refs.map((r) => r.bio).where((b) => b.trim().isNotEmpty).toList();
    final textos = {for (final b in bios) _texto(b)};
    final atual = perfil?['biografia'] as String? ?? '';
    if (textos.length > 1 || (atual.isNotEmpty && textos.any((b) => b != _texto(atual)))) {
      motivo ??= 'Biografias diferentes; manter os textos para revisão.';
    }
    if (bios.any((b) => b.trim().length > 10000)) motivo ??= 'Biografia excede o limite do cadastro do artista.';
    if (refs.any((r) {
      final ids = musicas[r.indice][r.vinculo] as List? ?? const [];
      return ids.isNotEmpty && (perfil == null || ids.length != 1 || ids.single != perfil['id']);
    })) motivo ??= 'Vínculo existente diverge do nome ou indica múltiplos artistas.';
    if (motivo != null) {
      for (final r in refs) pendente(r.indice, r.campo, r.nome, motivo);
      continue;
    }
    if (perfil == null) {
      final id = 'bio-${sha256.convert(utf8.encode(grupo.key))}';
      if (perfis.any((a) => a['id'] == id)) {
        for (final r in refs) pendente(r.indice, r.campo, r.nome, 'Identificador já usado por outro cadastro.');
        continue;
      }
      perfil = validarArtistaRepertorio({'id': id, 'nome': refs.first.nome, 'biografia': bios.isEmpty ? '' : bios.first});
      perfis.add(perfil);
    } else if (atual.isEmpty && bios.isNotEmpty) {
      perfil['biografia'] = bios.first.trim();
    }
    for (final r in refs) {
      novas[r.indice][r.vinculo] = [perfil['id']];
      novas[r.indice].remove(r.campo);
      // O texto já está no perfil (transferido agora ou idêntico ao revisado); a origem deixa de existir.
      if (r.bio.trim().isNotEmpty) {
        transferencias.add({'musicaId': musicas[r.indice]['id'], 'campo': r.campo, 'artistaId': perfil['id'], 'nome': perfil['nome']});
      }
    }
  }
  return PlanoBiografias(novas, perfis, pendencias, transferencias,
    jsonEncode(novas) != jsonEncode(musicas) || jsonEncode(perfis) != jsonEncode(artistas));
}

/// Executar sem outro processo escrevendo na pasta (startup ou ferramenta offline).
Future<PlanoBiografias> migrarBiografias(Store store) =>
    store.serializarRepertorio(() => migrarBiografiasSerializadas(store));

/// Para operações que já possuem o bloqueio de serializarRepertorio (importação).
/// Os snapshots e o relatório ficam na coleção migracoesBiografias, incluída no backup completo.
/// Artistas são gravados primeiro; uma interrupção não remove a única cópia de um texto e pode ser retomada.
Future<PlanoBiografias> migrarBiografiasSerializadas(Store store) async {
  final musicas = store.listar('repertorio'), artistas = store.listar('artistasRepertorio');
  final plano = planejarBiografias(musicas, artistas);
  if (!plano.alterou) return plano;
  final id = novoId(), em = DateTime.now().toUtc().toIso8601String();
  Map<String, dynamic> registro(String estado) => {
    'id': id, 'em': em, 'estado': estado, 'relatorio': plano.relatorio,
    'repertorio': musicas, 'artistasRepertorio': artistas,
  };
  await store.salvar('migracoesBiografias', registro('preparado'));
  if (jsonEncode(artistas) != jsonEncode(plano.artistas)) await store.substituir('artistasRepertorio', plano.artistas);
  if (jsonEncode(musicas) != jsonEncode(plano.musicas)) await store.substituir('repertorio', plano.musicas);
  await store.salvar('migracoesBiografias', registro('concluido'));
  return plano;
}
