import 'dart:io';

import 'package:diako_server/email_mensagens.dart';
import 'package:test/test.dart';

void main() {
  final resumo = <String, dynamic>{
    'titulo': 'Canção <script>alert(1)</script>', 'cantor': 'Cantor & Banda',
    'nome': 'Ana "do louvor"', 'enviadaEm': '2026-12-02T10:05:00',
    'referencia': 'https://youtu.be/AbCdEfGhIjK', 'observacoesInternas': 'Não divulgar',
  };
  const url = 'https://exemplo.com/painel?aba=repertorio&musica=123';

  test('retorno ao solicitante confirma recebimento sem observações internas', () {
    final mensagem = montarEmailRetornoSugestaoLouvor({...resumo, 'situacao': 'Em análise', 'justificativa': 'Rascunho reservado'},
      igreja: 'Igreja', remetente: 'diako@example.com', destinatario: 'ana@example.com', urlAcompanhar: 'https://exemplo.com/minha-escala');
    expect(mensagem.recipients, ['ana@example.com']);
    expect(mensagem.ccRecipients, isEmpty);
    expect(mensagem.bccRecipients, isEmpty);
    expect(mensagem.subject, contains('recebida'));
    expect(mensagem.text, contains('Em análise'));
    expect(mensagem.html, contains('Acompanhar sugestão'));
    expect(mensagem.html, contains('&lt;script&gt;'));
    expect(mensagem.html, isNot(contains('<script>')));
    for (final texto in [mensagem.text!, mensagem.html!]) {
      expect(texto, isNot(contains('Não divulgar')));
      expect(texto, isNot(contains('Rascunho reservado')));
      expect(texto, isNot(contains('/painel')));
    }
  });

  test('retorno da deliberação inclui somente decisão e resposta pública escapada', () {
    for (final situacao in ['Aprovada', 'Não aprovada']) {
      final mensagem = montarEmailRetornoSugestaoLouvor({...resumo, 'situacao': situacao,
        'justificativa': 'Resposta <b>pública</b>\nSegunda linha', 'avaliadaEm': '2026-12-03T11:30:00'},
        igreja: 'Igreja', remetente: 'diako@example.com', destinatario: 'ana@example.com', urlAcompanhar: 'https://exemplo.com/minha-escala');
      expect(mensagem.text, contains(situacao));
      expect(mensagem.text, contains('Resposta <b>pública</b>\nSegunda linha'));
      expect(mensagem.html, contains('Resposta &lt;b&gt;pública&lt;/b&gt;'));
      expect(mensagem.html, contains('03/12/2026 às 11:30'));
      expect(mensagem.html, isNot(contains('Não divulgar')));
      expect(mensagem.html, isNot(contains('Revisar sugestão')));
    }
    expect(() => montarEmailRetornoSugestaoLouvor({...resumo, 'situacao': 'Aprovada'}, igreja: 'Igreja',
      remetente: 'diako@example.com', destinatario: 'ana@example.com', urlAcompanhar: 'javascript:alert(1)'), throwsFormatException);
  });

  test('sugestão usa a identidade do aviso de membro e escapa dados', () {
    final html = htmlAvisoSugestaoLouvor(resumo, igreja: 'Igreja & Cia', urlRevisar: url);
    for (final trecho in ['#f7f5f0', '#1f5f5b', 'max-width:560px', 'border-radius:20px',
      'Fraunces', 'Inter', 'cid:logo@diakohub', 'display:none;max-height:0', 'Nova sugestão de louvor',
      'Em análise', 'Revisar sugestão', '02/12/2026 às 10:05', 'Igreja &amp; Cia']) {
      expect(html, contains(trecho));
    }
    expect(html, contains('&lt;script&gt;'));
    expect(html, isNot(contains('<script>')));
    expect(html, contains('href="https://exemplo.com/painel?aba=repertorio&amp;musica=123"'));
    expect(html, contains('https://www.youtube.com/watch?v=AbCdEfGhIjK'));
    expect(html, isNot(contains('Não divulgar')));
    expect(html, isNot(contains('Novo cadastro de membro')));
  });

  test('sem logo usa o nome da igreja e a alternativa em texto acompanha', () {
    final html = htmlAvisoSugestaoLouvor(resumo, igreja: 'Igreja', urlRevisar: url, comLogo: false);
    expect(html, isNot(contains('cid:')));
    expect(html, contains('Igreja'));
    final texto = textoAvisoSugestaoLouvor(resumo, igreja: 'Igreja', urlRevisar: url);
    expect(texto, contains('Cantor & Banda'));
    expect(texto, contains('02/12/2026 às 10:05'));
    expect(texto, contains(url));
    expect(texto, isNot(contains('Não divulgar')));
    final seguro = htmlAvisoSugestaoLouvor({...resumo, 'referencia': 'javascript:alert(1)'}, igreja: 'Igreja', urlRevisar: url);
    expect(seguro, isNot(contains('href="javascript:')));
    expect(() => htmlAvisoSugestaoLouvor(resumo, igreja: 'Igreja', urlRevisar: 'javascript:alert(1)'), throwsFormatException);
  });

  test('mensagem final mantém cópia oculta, texto, HTML e logo inline quando disponível', () async {
    final tmp = await Directory.systemTemp.createTemp('email_louvor');
    addTearDown(() => tmp.delete(recursive: true));
    final logo = File('${tmp.path}/logo.png');
    await logo.writeAsBytes([137, 80, 78, 71]);
    final mensagem = montarEmailSugestaoLouvor(resumo, igreja: 'Igreja', remetente: 'diako@exemplo.com',
      destinatarios: ['a@exemplo.com', 'b@exemplo.com'], urlRevisar: url, arquivoLogo: logo.path);
    expect(mensagem.recipients, isEmpty);
    expect(mensagem.ccRecipients, isEmpty);
    expect(mensagem.bccRecipients, ['a@exemplo.com', 'b@exemplo.com']);
    expect(mensagem.html, contains('cid:logo@diakohub'));
    expect(mensagem.text, contains('Revisar no painel: $url'));
    expect(mensagem.attachments.single.cid, '<logo@diakohub>');
    final semLogo = montarEmailSugestaoLouvor(resumo, igreja: 'Igreja', remetente: 'diako@exemplo.com',
      destinatarios: ['a@exemplo.com'], urlRevisar: url, arquivoLogo: '${tmp.path}/ausente.png');
    expect(semLogo.attachments, isEmpty);
    expect(semLogo.html, isNot(contains('cid:')));
  });
}
