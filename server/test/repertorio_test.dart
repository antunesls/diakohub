import 'package:diako_server/repertorio.dart';
import 'package:test/test.dart';

void main() {
  test('artista valida nome, limites, links HTTPS e preserva biografia como texto', () {
    final perfil = validarArtistaRepertorio({'nome': '  Ana  ', 'biografia': 'Linha 1\nLinha 2',
      'foto': 'https://example.com/foto.jpg', 'links': [' https://example.com/ana ']});
    expect(perfil['nome'], 'Ana');
    expect(perfil['biografia'], 'Linha 1\nLinha 2');
    expect(perfil['links'], ['https://example.com/ana']);
    for (final dados in <Map<String, dynamic>>[
      {'nome': ''}, {'nome': 12}, {'nome': 'A', 'biografia': 'x' * 10001},
      {'nome': 'A', 'links': 'https://example.com'}, {'nome': 'A', 'links': [1]},
      {'nome': 'A', 'links': List.filled(11, 'https://example.com')},
      {'nome': 'A', 'links': ['javascript:alert(1)']}, {'nome': 'A', 'foto': 'http://example.com/a'},
      {'nome': 'A', 'foto': 'https://usuario:senha@example.com/a'},
    ]) {
      expect(() => validarArtistaRepertorio(dados), throwsFormatException, reason: '$dados');
    }
  });

  test('vínculos aceitam múltiplas funções, ficam imutáveis e rejeitam dados inválidos', () {
    final dados = {'titulo': 'Canção', 'cantor': 'Nome antigo', 'biografiaCantor': 'Biografia antiga',
      'cantorIds': ['a', 'b'], 'compositorIds': ['a']};
    final m = RepertorioMusica.fromJson(dados);
    expect(m.toJson()['cantorIds'], ['a', 'b']);
    expect(m.comId('nova').compositorIds, ['a']);
    expect(m.biografiaCantor, 'Biografia antiga');
    expect(() => m.cantorIds.add('c'), throwsUnsupportedError);
    for (final lista in <Object>['a', ['a', 'a'], [''], [1], List.filled(31, 'a')]) {
      expect(() => RepertorioMusica.fromJson({...dados, 'cantorIds': lista}), throwsFormatException);
    }
    expect(RepertorioMusica.fromJson({...dados, 'cantorIds': []}).cantorIds, isEmpty);
  });

  test('referência do YouTube aceita somente vídeo e domínio confiáveis', () {
    expect(idVideoYoutube('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42'), 'dQw4w9WgXcQ');
    expect(idVideoYoutube('https://youtu.be/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    expect(idVideoYoutube('https://m.youtube.com/shorts/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    expect(idVideoYoutube('https://youtube.com.evil.test/watch?v=dQw4w9WgXcQ'), isNull);
    expect(idVideoYoutube('javascript:alert(1)'), isNull);
    expect(idVideoYoutube('https://youtube.com/redirect?q=https://example.com'), isNull);
  });

  test('tom escolhido substitui sugestão antiga sem apagar anotação importada', () {
    final m = RepertorioMusica.fromJson({
      'titulo': 'Canção', 'cantor': 'Banda', 'tomDiakonia': 'Em\nIntro: C', 'tomSelecionado': 'F#m',
    });
    expect(m.tomPadrao, 'F#m');
    expect(m.tomDiakonia, 'Em\nIntro: C');
    expect(RepertorioMusica.fromJson(m.toJson()).tomPadrao, 'F#m');
    expect(RepertorioMusica.fromJson({...m.toJson(), 'tomSelecionado': ''}).tomPadrao, '');
    expect(() => RepertorioMusica.fromJson({...m.toJson(), 'tomSelecionado': 'H'}), throwsFormatException);
  });

  test('música sem pendência antiga não grava campos de biografia vazios', () {
    final dados = RepertorioMusica(titulo: 'Canção', cantor: 'Ana').toJson();
    expect(dados.containsKey('biografiaCantor'), isFalse);
    expect(dados.containsKey('biografiaCompositor'), isFalse);
  });

  test('importa CSV do Google Sheets com vírgulas, aspas e quebras de linha', () {
    const csv = 'Solicitado por,Link Versão,Louvor,Cantor,Compositor,Ano,Observações,Status,Tom Original,Tom Diakonia,Bpm,Resumo Biografia Cantor,Resumo Biografia Compositor\r\n'
        'Repertório,https://youtu.be/abc,"Santo, Santo",Marine Friesen,Autora,2024,"Nota ""especial""",Ok,E,"G\nComeça com D",120,"Biografia\nlonga",Outra\r\n'
        'Pedido,,Outra canção,Cantor,Autor,2020,,Pendente,F,Am,,,';
    final musicas = lerRepertorioCsv(csv);
    expect(musicas.length, 2);
    expect(musicas.first.titulo, 'Santo, Santo');
    expect(musicas.first.tomDiakonia, 'G\nComeça com D');
    expect(musicas.first.tomPadrao, 'G');
    expect(musicas.first.observacoes, 'Nota "especial"');
    expect(musicas.first.biografiaCantor, 'Biografia\nlonga');
    expect(musicas.first.ativo, isTrue);
    expect(musicas.last.ativo, isFalse);
  });

  test('compara título e cantor sem acentos e espaços extras', () {
    expect(chaveRepertorio('  SÁNTO  Santo ', ' Marine  FRIESEN '),
        chaveRepertorio('santo santo', 'marine friesen'));
  });

  test('extrai o tom musical de anotações longas da planilha', () {
    RepertorioMusica musica(String tom) => RepertorioMusica(titulo: 'Título', cantor: 'Cantor', tomDiakonia: tom);
    expect(musica('Em (Intro: C D Em..)').tomPadrao, 'Em');
    expect(musica('Jéssica: Bb (Intro Bb, Eb/Bb...)').tomPadrao, 'Bb');
    expect(musica('Masculino: A\nFeminino: B').tomPadrao, 'A');
    expect(musica('F#\nComeça com D#m').tomPadrao, 'F#');
  });

  test('primeira nota é gravada como nota e transposta para o tom do culto', () {
    final m = RepertorioMusica.fromJson({'titulo': 'Canção', 'cantor': 'Banda', 'tomSelecionado': 'G', 'primeiraNota': 'Eb'});
    expect(m.primeiraNota, 'D#');
    expect(RepertorioMusica.fromJson(m.toJson()).primeiraNota, 'D#');
    expect(RepertorioMusica.fromJson({'titulo': 'X', 'cantor': 'Y'}).toJson().containsKey('primeiraNota'), isFalse);
    expect(() => RepertorioMusica.fromJson({'titulo': 'X', 'cantor': 'Y', 'primeiraNota': 'Dm'}), throwsFormatException);
    expect(primeiraNotaNoTom('D', 'G', 'G'), 'D');
    expect(primeiraNotaNoTom('D', 'G', 'A'), 'E');
    expect(primeiraNotaNoTom('D', 'G', 'Bb'), 'F');
    expect(primeiraNotaNoTom('G', 'C', 'Eb'), 'Bb');
    expect(primeiraNotaNoTom('B', 'Em', 'F#m'), 'C#');
    expect(primeiraNotaNoTom('D', '', 'A'), 'D');
    expect(primeiraNotaNoTom('D', 'G', ''), 'D');
    expect(primeiraNotaNoTom('', 'G', 'A'), '');
  });

  test('rejeita cabeçalho inválido e CSV incompleto', () {
    expect(() => lerRepertorioCsv('Nome,Cantor\nTeste,Ana'), throwsFormatException);
    expect(() => lerRepertorioCsv('Louvor,Cantor\n"Teste,Ana'), throwsFormatException);
  });
}
