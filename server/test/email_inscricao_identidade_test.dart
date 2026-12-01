import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:diako_server/config.dart';
import 'package:diako_server/configuracoes.dart';
import 'package:diako_server/email_inscricao.dart';
import 'package:test/test.dart';

// Certificado/chave exclusivos do SMTP local de testes; nunca usados em produção.
const _certificadoTeste = '''-----BEGIN CERTIFICATE-----
MIIBSDCB7qADAgECAgEBMAoGCCqGSM49BAMCMBQxEjAQBgNVBAMMCWxvY2FsaG9z
dDAgFw0yMDAxMDEwMDAwMDBaGA8yMTAwMDEwMTAwMDAwMFowFDESMBAGA1UEAwwJ
bG9jYWxob3N0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEhCUpdq6oDw6drPaN
5fFXkMZbnA3LE5Gv6Nwu0fOeKgd1fk6NN01Ip0zf61TRrtkhuSFn0y6/L5Hpsbd0
Y0bdCKMvMC0wDwYDVR0TAQH/BAUwAwEB/zAaBgNVHREEEzARgglsb2NhbGhvc3SH
BH8AAAEwCgYIKoZIzj0EAwIDSQAwRgIhAKMQr88zB3sAcyNCcZ0eArd9cp2wLqba
srQbRwoAgrqNAiEA5t7hlITdR4y8quYySeF0AePyDUXqYTyueItUAERPdHM=
-----END CERTIFICATE-----''';
const _chaveTeste = '''-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgi8ROPwntGM9vpagu
oYR8hYjm291tY0Flj6d+kbDBKZ2hRANCAASEJSl2rqgPDp2s9o3l8VeQxlucDcsT
ka/o3C7R854qB3V+To03TUinTN/rVNGu2SG5IWfTLr8vkemxt3RjRt0I
-----END PRIVATE KEY-----''';

EmailInscricao _email({
  String situacao = 'confirmada',
  String titulo = 'Encontro de famílias',
  String nome = 'Ana',
  String igreja = 'Igreja & Família',
  int pessoas = 2,
  String? linkCancelar,
  Map<String, dynamic>? encontro,
}) =>
    montarEmailInscricao(
        destinatario: 'ana@example.test',
        nome: nome,
        encontro: encontro ??
            {
              'titulo': titulo,
              'inicio': '2026-12-12T19:30',
              'local': 'Salão principal'
            },
        pessoas: pessoas,
        situacao: situacao,
        igreja: igreja,
        linkCancelar: linkCancelar);

void main() {
  setUpAll(() {
    SecurityContext.defaultContext
        .setTrustedCertificatesBytes(utf8.encode(_certificadoTeste));
  });
  test('contrato aceita fallback HTML sem logo e caminho opcional no envio',
      () {
    expect(
        EmailInscricao.new,
        isA<
            EmailInscricao Function({
              required String destinatario,
              required String assunto,
              required String texto,
              required String html,
              String? htmlSemLogo,
            })>());
    expect(
        enviarEmailInscricao,
        isA<
            Future<void> Function(Configuracoes cfg, EmailInscricao email,
                {String? arquivoLogo})>());
  });
  test('inscrição usa moldura institucional com logo CID e igreja configurada',
      () {
    final email = _email();
    for (final marca in [
      '#f7f5f0',
      '#1f5f5b',
      '#dceae7',
      '#2e2d2a',
      '#e4e0d6',
      'Fraunces',
      'Inter',
      'max-width:600px',
      'role="presentation"',
      'src="cid:logo@diakohub"',
      'alt="Igreja &amp; Família"',
      'Enviado pelo DiakoHub · Igreja &amp; Família',
    ]) {
      expect(email.html, contains(marca), reason: marca);
    }
    expect(email.html, isNot(contains('<link')));
    expect(email.html, isNot(contains('Cancelar assinatura')));
  });

  test('assunto não permite CR ou LF vindos do título', () {
    expect(_email(titulo: 'Encontro\r\nBcc: intruso').assunto,
        'Inscrição confirmada: Encontro  Bcc: intruso');
  });

  test('fallback troca apenas a marca e preserva conteúdo e escape', () {
    final email = _email(
        nome: '<Ana>', linkCancelar: 'https://igreja.test/#cancelar=SEGREDO');
    expect(email.htmlSemLogo, isNot(contains('<img')));
    expect(email.htmlSemLogo, isNot(contains('cid:')));
    expect(email.htmlSemLogo, contains('Igreja &amp; Família'));
    final logo = RegExp(r'<img[^>]+>').firstMatch(email.html)!.group(0)!;
    final marcaTextual =
        RegExp(r'<div style="font-family:Fraunces[^>]+>[^<]+</div>')
            .firstMatch(email.htmlSemLogo)!
            .group(0)!;
    expect(email.html.replaceFirst(logo, 'MARCA'),
        email.htmlSemLogo.replaceFirst(marcaTextual, 'MARCA'));
    for (final html in [email.html, email.htmlSemLogo]) {
      expect(html, contains('&lt;Ana&gt;'));
      final previa = RegExp(r'<div style="display:none[^>]+>(.*?)</div>')
          .firstMatch(html)!
          .group(1)!;
      expect(previa, 'Confira as informações da sua inscrição.');
      expect(previa, isNot(contains('SEGREDO')));
    }
    const manual = EmailInscricao(
        destinatario: 'a@example.test',
        assunto: 'Teste',
        texto: 'Teste',
        html: '<p>Teste</p>');
    expect(manual.htmlSemLogo, manual.html);
  });

  for (final logo in ['presente', 'ausente', 'omitido']) {
    test('transporte SMTP usa logo $logo e alternativa sem imagem quebrada',
        () async {
      final pasta = await Directory.systemTemp.createTemp('email_inscricao_');
      final contexto = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(_certificadoTeste))
        ..usePrivateKeyBytes(utf8.encode(_chaveTeste));
      final servidor = await SecureServerSocket.bind(
          InternetAddress.loopbackIPv4, 0, contexto);
      final recebido = Completer<String>();
      Socket? cliente;
      servidor.listen((socket) {
        cliente = socket;
        socket.write('220 localhost teste\r\n');
        var emDados = false;
        final mensagem = StringBuffer();
        socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((linha) {
          if (emDados) {
            if (linha == '.') {
              emDados = false;
              recebido.complete(mensagem.toString());
              socket.write('250 aceito\r\n');
            } else {
              mensagem.writeln(linha);
            }
          } else if (linha.startsWith('EHLO')) {
            socket.write('250 localhost\r\n');
          } else if (linha == 'DATA') {
            emDados = true;
            socket.write('354 envie a mensagem\r\n');
          } else if (linha == 'QUIT') {
            socket.write('221 fim\r\n');
          } else {
            socket.write('250 OK\r\n');
          }
        });
      });
      try {
        final cfg = await Configuracoes.carregar(
            Config.lerJson('{"senhaAdmin":"senha-teste"}',
                pastaBase: pasta.path),
            urlDetectada: 'https://igreja.test');
        await cfg.atualizar({
          'smtpHost': '127.0.0.1',
          'smtpPorta': servidor.port,
          'smtpRemetente': 'igreja@example.test',
          'smtpSsl': true
        });
        final arquivo = File('${pasta.path}/logo.png');
        if (logo == 'presente') {
          await arquivo.writeAsBytes(base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jucsAAAAASUVORK5CYII='));
        }
        final email =
            _email(linkCancelar: 'https://igreja.test/#cancelar=TOKEN');
        await enviarEmailInscricao(cfg, email,
                arquivoLogo: logo == 'omitido' ? null : arquivo.path)
            .timeout(const Duration(seconds: 10));
        final mensagem =
            await recebido.future.timeout(const Duration(seconds: 10));
        String parte(String tipo) {
          final codificado = RegExp('content-type: $tipo;[^\\n]*\\n'
                  'content-transfer-encoding: base64\\n\\n([A-Za-z0-9+/=\\n]+)')
              .firstMatch(mensagem)!
              .group(1)!;
          return utf8
              .decode(base64Decode(codificado.replaceAll(RegExp(r'\s'), '')))
              .replaceAll('\r\n', '\n')
              .trim();
        }

        expect(parte('text/plain'), email.texto.trim());
        expect(parte('text/html'),
            (logo == 'presente' ? email.html : email.htmlSemLogo).trim());
        expect(mensagem, contains('ana@example.test'));
        if (logo == 'presente') {
          expect(mensagem, contains('content-id: <logo@diakohub>'));
          expect(mensagem, contains('content-disposition: inline'));
          expect(mensagem, contains('image/png'));
        } else {
          expect(parte('text/html'), isNot(contains('cid:logo@diakohub')));
          expect(mensagem, isNot(contains('image/png')));
        }
      } finally {
        cliente?.destroy();
        await servidor.close();
        await pasta.delete(recursive: true);
      }
    });
  }

  const aberturas = {
    'confirmada': 'Sua inscrição está confirmada.',
    'espera':
        'As vagas estão preenchidas, então sua inscrição entrou na lista de espera. '
            'Se abrir vaga, a equipe confirma e você recebe outro e-mail.',
    'promovida':
        'Abriu vaga e a sua inscrição saiu da lista de espera: está confirmada!',
  };
  const assuntos = {
    'confirmada': 'Inscrição confirmada',
    'espera': 'Lista de espera',
    'promovida': 'Vaga confirmada',
  };
  for (final situacao in aberturas.keys) {
    for (final comLink in [false, true]) {
      test('preserva texto e cancelamento: $situacao, link=$comLink', () {
        const link = 'https://igreja.test/encontro#cancelar=TOKEN';
        final email =
            _email(situacao: situacao, linkCancelar: comLink ? link : null);
        expect(email.destinatario, 'ana@example.test');
        expect(email.assunto, '${assuntos[situacao]}: Encontro de famílias');
        expect(
            email.texto,
            [
              'Olá, Ana!',
              aberturas[situacao]!,
              'Encontro de famílias\n12/12/2026 às 19:30\nSalão principal\n2 pessoas nesta inscrição',
              if (comLink)
                'Se não puder ir, cancele por este link para liberar a vaga:\n$link',
              if (!comLink && situacao == 'promovida')
                'Se não puder ir, use o link de cancelamento do e-mail da inscrição ou avise a equipe.',
              'Igreja & Família',
            ].join('\n\n'));
        expect(email.html, contains(aberturas[situacao]!));
        expect(email.html.replaceAll('&#47;', '/'),
            contains('12/12/2026 às 19:30'));
        expect(email.html, contains('Salão principal'));
        expect(email.html, contains('2 pessoas nesta inscrição'));
        expect(email.html.contains('cancelar minha inscrição'), comLink);
        expect(email.html.contains('use o link de cancelamento do e-mail'),
            !comLink && situacao == 'promovida');
        if (comLink)
          expect(email.html.replaceAll('&#47;', '/'), contains('href="$link"'));
      });
    }
  }

  test('preserva singular, título padrão, data ausente e local opcional', () {
    final email = _email(pessoas: 1, encontro: {'local': '  '});
    expect(email.assunto, 'Inscrição confirmada: Encontro');
    expect(email.texto, contains('Encontro\n\n1 pessoa nesta inscrição'));
    expect(email.html, contains('1 pessoa nesta inscrição'));
    expect(email.html, isNot(contains('null')));
    expect(
        _email(encontro: {'inicio': '2026-12-12'})
            .html
            .replaceAll('&#47;', '/'),
        contains('12/12/2026'));
  });

  test('escapa nome, título, local, igreja e atributos de cancelamento', () {
    final email = _email(
        nome: '<Ana>',
        igreja: '<Igreja "Família">',
        encontro: {
          'titulo': '<Título>',
          'local': '<Salão>',
          'inicio': '2026-12-12T19:30'
        },
        linkCancelar: 'https://igreja.test/?id=1&token="segredo"');
    for (final valor in [
      '&lt;Ana&gt;',
      '&lt;Título&gt;',
      '&lt;Salão&gt;',
      '&lt;Igreja &quot;Família&quot;&gt;',
      'href="https://igreja.test/?id=1&amp;token=&quot;segredo&quot;"'
    ]) {
      expect(email.html.replaceAll('&#47;', '/'), contains(valor));
    }
    expect(email.html, isNot(contains('<Ana>')));
    expect(email.texto, contains('<Ana>'));
  });
}
