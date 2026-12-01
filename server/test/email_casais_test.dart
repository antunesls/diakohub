import 'package:diako_server/email_casais.dart';
import 'package:test/test.dart';

void main() {
  test('mensagem individual contém nomes, data, singular e HTML escapado', () {
    final email = montarEmailCasais({
      'nome': '<Ana>',
      'conjugeNome': 'Bruno',
      'anos': 1,
      'dataAniversario': '2026-11-18'
    }, destinatario: 'ana@example.test', igreja: 'Igreja & Família');
    expect(email.texto, contains('<Ana> e Bruno'));
    expect(email.texto, contains('1 ano de casamento'));
    expect(email.texto, contains('18/11/2026'));
    expect(email.html, contains('&lt;Ana&gt;'));
    expect(email.html, isNot(contains('<Ana>')));
    expect(email.texto, isNot(contains('assinatura')));
  });
  test('texto editado substitui mensagem padrão sem virar HTML', () {
    final email = montarEmailCasais({},
        destinatario: 'a@example.test',
        igreja: 'Igreja',
        texto: '<script>Oi</script>');
    expect(email.texto, '<script>Oi</script>');
    expect(email.html, contains('&lt;script&gt;'));
  });
  test('cartão acolhedor destaca casal, data e assinatura com segurança', () {
    final email = montarEmailCasais({
      'nome': '<Ana>',
      'conjugeNome': 'Bruno',
      'anos': 10,
      'dataAniversario': '2026-11-18'
    }, destinatario: 'ana@example.test', igreja: 'Igreja & Família');
    expect(
        email.assunto, '💍 <Ana> e Bruno, celebramos seus 10 anos de união!');
    expect(email.texto, contains('🙏'));
    expect(email.texto, contains('companheirismo'));
    expect(email.texto, contains('Ministério de Casais e Família'));
    expect(email.html, contains('Celebrando o amor e a união'));
    expect(email.html, contains('role="presentation"'));
    expect(email.html, contains('10 anos de casamento'));
    expect(email.html, contains('18/11/2026'));
    expect(email.html, contains('Igreja &amp; Família'));
    expect(email.html, contains('<p style='));
    expect(email.html, isNot(contains('<Ana>')));
  });
  test('usa a identidade dos outros e-mails e logo incorporado', () {
    final email = montarEmailCasais({
      'nome': 'Ana',
      'conjugeNome': 'Bruno',
      'anos': 10,
      'dataAniversario': '2026-11-18'
    }, destinatario: 'ana@example.test', igreja: 'Igreja & Família');
    for (final marca in [
      '#f7f5f0',
      '#1f5f5b',
      '#dceae7',
      'Fraunces',
      'Inter',
      'border-radius:20px',
      'Enviado pelo DiakoHub · Igreja &amp; Família'
    ]) {
      expect(email.html, contains(marca));
    }
    expect(email.html, contains('src="cid:logo@diakohub"'));
    expect(email.html, contains('alt="Igreja &amp; Família"'));
    expect(email.html, isNot(contains('#ae8b42')));
    expect(email.html, isNot(contains('Cancelar assinatura')));
    expect(email.htmlSemLogo, isNot(contains('cid:')));
    expect(email.htmlSemLogo, contains('Igreja &amp; Família'));
    expect(email.htmlSemLogo, contains('10 anos de casamento'));
    expect(email.htmlSemLogo, contains('Ministério de Casais e Família'));
    expect(email.htmlSemLogo, contains('Enviado pelo DiakoHub'));
  });
  test('texto editado permanece seguro nas versões com e sem logo', () {
    final email = montarEmailCasais({},
        destinatario: 'ana@example.test',
        igreja: '<Igreja "Família">',
        texto: '<img src=x onerror=alert(1)>\n\nSegundo parágrafo.');
    for (final html in [email.html, email.htmlSemLogo]) {
      expect(html, contains('&lt;img src=x onerror=alert(1)&gt;'));
      expect(html, isNot(contains('<img src=x')));
      expect(html, contains('Segundo parágrafo.'));
      expect(html, isNot(contains('<Igreja')));
    }
  });
}
