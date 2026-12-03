import 'dart:convert';
import 'dart:io';

import 'package:diako_core/diako_core.dart';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

import 'configuracoes.dart';
import 'repertorio.dart';

SmtpServer _servidor(Configuracoes cfg) => SmtpServer(
      cfg.smtpHost,
      port: cfg.smtpPorta,
      username: cfg.smtpUsuario.isEmpty ? null : cfg.smtpUsuario,
      password: cfg.smtpUsuario.isEmpty ? null : cfg.smtpSenha,
      ssl: cfg.smtpSsl,
      allowInsecure: false,
    );

Future<void> enviarEmailMensagem(
    Configuracoes cfg, Mensagem mensagem, String urlPainel) async {
  final tipo = switch (mensagem.tipo) {
    'duvida' => 'dúvida',
    'sugestao' => 'sugestão',
    _ => 'crítica',
  };
  await send(
      Message()
        ..from = Address(cfg.smtpRemetente)
        ..recipients.add(cfg.smtpDestinatario)
        ..subject = 'DiakoHub: nova $tipo na caixa de mensagens'
        ..text =
            'Chegou uma nova $tipo. Abra o painel protegido para ler: $urlPainel',
      _servidor(cfg));
}

Future<void> enviarEmailTeste(Configuracoes cfg) async {
  await send(
      Message()
        ..from = Address(cfg.smtpRemetente)
        ..recipients.add(cfg.smtpDestinatario)
        ..subject = 'DiakoHub: teste de e-mail'
        ..text =
            'A configuração de avisos da caixa de mensagens está funcionando.',
      _servidor(cfg));
}

/// Aviso interno: destinatários em cópia oculta e link exige autenticação no painel.
Future<void> enviarEmailSugestaoLouvor(Configuracoes cfg, Map<String, dynamic> resumo,
    List<String> destinatarios, String urlRevisar, {String? arquivoLogo}) async {
  await send(montarEmailSugestaoLouvor(resumo, igreja: cfg.nomeIgreja, remetente: cfg.smtpRemetente,
      destinatarios: destinatarios, urlRevisar: urlRevisar, arquivoLogo: arquivoLogo), _servidor(cfg));
}

Message montarEmailSugestaoLouvor(Map<String, dynamic> resumo, {required String igreja,
    required String remetente, required List<String> destinatarios, required String urlRevisar, String? arquivoLogo}) {
  final logo = arquivoLogo != null && File(arquivoLogo).existsSync() ? File(arquivoLogo) : null;
  final mensagem = Message()
    ..from = Address(remetente, 'DiakoHub')
    ..bccRecipients.addAll(destinatarios)
    ..subject = 'DiakoHub: nova sugestão de louvor'
    ..text = textoAvisoSugestaoLouvor(resumo, igreja: igreja, urlRevisar: urlRevisar)
    ..html = htmlAvisoSugestaoLouvor(resumo, igreja: igreja, urlRevisar: urlRevisar, comLogo: logo != null);
  if (logo != null) {
    mensagem.attachments.add(FileAttachment(logo, contentType: 'image/png')
      ..location = Location.inline
      ..cid = '<$_cidLogo>');
  }
  return mensagem;
}

/// Retorno individual transacional: confirmação de recebimento ou resultado da deliberação.
Future<void> enviarEmailRetornoSugestaoLouvor(Configuracoes cfg, Map<String, dynamic> resumo,
    String destinatario, String urlAcompanhar, {String? arquivoLogo}) async {
  await send(montarEmailRetornoSugestaoLouvor(resumo, igreja: cfg.nomeIgreja, remetente: cfg.smtpRemetente,
      destinatario: destinatario, urlAcompanhar: urlAcompanhar, arquivoLogo: arquivoLogo), _servidor(cfg));
}

Message montarEmailRetornoSugestaoLouvor(Map<String, dynamic> resumo, {required String igreja,
    required String remetente, required String destinatario, required String urlAcompanhar, String? arquivoLogo}) {
  final uri = Uri.tryParse(urlAcompanhar);
  if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw const FormatException('Link de acompanhamento inválido.');
  }
  if (destinatario.length > 254 || !RegExp(r'^[^@\s,;<>\"]+@[^@\s,;<>\"]+\.[^@\s,;<>\"]+$').hasMatch(destinatario)) {
    throw const FormatException('Destinatário inválido.');
  }
  final situacao = resumo['situacao'] as String;
  if (!{'Em análise', 'Aprovada', 'Não aprovada'}.contains(situacao)) {
    throw const FormatException('Situação da sugestão inválida.');
  }
  final recebimento = situacao == 'Em análise';
  final titulo = resumo['titulo'] as String? ?? '';
  final cantor = resumo['cantor'] as String? ?? '';
  final resposta = recebimento ? '' : resumo['justificativa'] as String? ?? '';
  final avaliadaEm = DateTime.tryParse(resumo['avaliadaEm'] as String? ?? '');
  final rotulo = recebimento ? 'Sugestão recebida' : 'Resultado da sua sugestão';
  final descricao = recebimento
      ? 'Recebemos sua sugestão de louvor. Ela está em análise pela comissão. Você será avisado por e-mail quando houver uma decisão.'
      : 'A comissão avaliou sua sugestão de louvor. Confira a decisão e a resposta abaixo.';
  final linhas = <(String, String)>[('Música', titulo), ('Intérprete', cantor),
    ('Recebida em', _dataSugestaoLouvor(resumo)), ('Situação', situacao),
    if (!recebimento && avaliadaEm != null) ('Avaliada em', _dataHoraBr(avaliadaEm))];
  const esc = HtmlEscape(HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true));
  String e(String s) => esc.convert(s);
  final tabela = linhas.map((l) => '<tr>'
      '<td style="padding:10px 0;border-top:1px solid #e4e0d6;color:#5f5c55;vertical-align:top">${e(l.$1)}</td>'
      '<td style="padding:10px 0;border-top:1px solid #e4e0d6;color:#2e2d2a;font-weight:600;vertical-align:top">${e(l.$2)}</td></tr>').join();
  final respostaHtml = resposta.isEmpty ? '' : '<h2 style="font-size:17px;color:#2e2d2a">Resposta da comissão</h2>'
      '<p style="white-space:pre-wrap;color:#2e2d2a">${e(resposta)}</p>';
  final logo = arquivoLogo != null && File(arquivoLogo).existsSync() ? File(arquivoLogo) : null;
  final mensagem = Message()
    ..from = Address(remetente, 'DiakoHub')
    ..recipients.add(destinatario)
    ..subject = recebimento ? 'DiakoHub: sua sugestão de louvor foi recebida' : 'DiakoHub: resultado da sua sugestão de louvor'
    ..text = '$rotulo - $igreja\n\n$descricao\n\n${linhas.map((l) => '${l.$1}: ${l.$2}').join('\n')}'
        '${resposta.isEmpty ? '' : '\n\nResposta da comissão:\n$resposta'}\n\nAcompanhar sugestão: $urlAcompanhar'
    ..html = _htmlAvisoDiakoHub(igreja: igreja, urlRevisar: urlAcompanhar, comLogo: logo != null,
      rotulo: rotulo, destaque: titulo, previa: recebimento ? 'Recebemos sua sugestão de louvor.' : 'Sua sugestão foi avaliada: $situacao.',
      descricaoHtml: e(descricao), conteudoHtml: '<table role="presentation" width="100%" cellpadding="0" cellspacing="0">$tabela</table>$respostaHtml',
      botao: 'Acompanhar sugestão', notaHtml: 'Entre com sua conta na Minha Escala para acompanhar suas sugestões.');
  if (logo != null) {
    mensagem.attachments.add(FileAttachment(logo, contentType: 'image/png')
      ..location = Location.inline
      ..cid = '<$_cidLogo>');
  }
  return mensagem;
}

/// Aviso de que o backup automático falhou. Sem detalhes do erro nem caminhos: só o link do /admin.
Future<void> enviarEmailFalhaBackup(Configuracoes cfg, DateTime quando, String urlAdmin) async {
  String dois(int n) => n.toString().padLeft(2, '0');
  final data = '${dois(quando.day)}/${dois(quando.month)}/${quando.year} às ${dois(quando.hour)}:${dois(quando.minute)}';
  await send(
      Message()
        ..from = Address(cfg.smtpRemetente)
        ..recipients.add(cfg.smtpDestinatario)
        ..subject = 'DiakoHub: o backup automático falhou'
        ..text = 'O backup automático de $data não foi gravado. O servidor tenta de novo a cada hora.\n'
            'Abra a administração para gravar um backup e conferir: $urlAdmin',
      _servidor(cfg));
}

/// Resumo de uma ficha enviada pelo link público, para o aviso por e-mail.
/// Só o necessário para a equipe decidir abrir o painel: nada de CPF, RG ou endereço completo.
class ResumoCadastro {
  ResumoCadastro({
    required this.nome,
    required this.recebidoEm,
    this.whatsapp,
    this.telefone,
    this.email,
    this.cidade,
    this.familiares = 0,
    this.menor = false,
    this.exemplo = false,
  });

  final String nome;
  final DateTime recebidoEm;
  final String? whatsapp, telefone, email, cidade;
  final int familiares;
  final bool menor;

  /// E-mail de teste mandado pelo /admin: avisa no assunto e no corpo que é exemplo.
  final bool exemplo;

  factory ResumoCadastro.de(Map<String, dynamic> dados,
      {required DateTime recebidoEm, int familiares = 0, bool menor = false}) {
    final cidade = [dados['bairro'], dados['cidade'], dados['estado']]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(', ');
    return ResumoCadastro(
      nome: dados['nome'] as String? ?? '',
      recebidoEm: recebidoEm,
      whatsapp: dados['whatsapp'] as String?,
      telefone: dados['telefone'] as String?,
      email: dados['email'] as String?,
      cidade: cidade.isEmpty ? null : cidade,
      familiares: familiares,
      menor: menor,
    );
  }
}

String _telefoneBr(String d) => d.length == 11
    ? '(${d.substring(0, 2)}) ${d.substring(2, 7)}-${d.substring(7)}'
    : d.length == 10
        ? '(${d.substring(0, 2)}) ${d.substring(2, 6)}-${d.substring(6)}'
        : d;

String _dataHoraBr(DateTime t) {
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(t.day)}/${dois(t.month)}/${t.year} às ${dois(t.hour)}:${dois(t.minute)}';
}

const _cidLogo = 'logo@diakohub';

/// Corpo HTML do aviso de cadastro, na identidade do DiakoHub (mesmas cores do site).
/// Tabelas e estilos inline porque Gmail e Outlook ignoram boa parte do CSS em <style>.
/// [comLogo] usa a imagem anexada inline (cid:), que aparece mesmo com imagens externas bloqueadas.
String htmlAvisoCadastro(ResumoCadastro r,
    {required String igreja, required String urlRevisar, bool comLogo = true}) {
  // Escapa < > & " ' (texto e atributos), mas mantém a barra de datas e links legível.
  const esc = HtmlEscape(HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true));
  String e(String s) => esc.convert(s);
  const texto = '#2e2d2a', suave = '#5f5c55';
  const linha = '#e4e0d6';
  const fonte = "Inter,-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";

  final linhas = <(String, String)>[
    if (r.whatsapp != null) ('WhatsApp', _telefoneBr(r.whatsapp!)),
    if (r.telefone != null) ('Telefone', _telefoneBr(r.telefone!)),
    if (r.email != null) ('E-mail', r.email!),
    if (r.cidade != null) ('Endereço', r.cidade!),
    ('Familiares informados', r.familiares == 0 ? 'Nenhum' : '${r.familiares}'),
    ('Recebido em', _dataHoraBr(r.recebidoEm)),
  ];
  final tabela = linhas
      .map((l) => '<tr>'
          '<td style="padding:10px 0;border-top:1px solid $linha;color:$suave;font-size:14px;width:44%;vertical-align:top">${e(l.$1)}</td>'
          '<td style="padding:10px 0;border-top:1px solid $linha;color:$texto;font-size:15px;font-weight:600;vertical-align:top">${e(l.$2)}</td>'
          '</tr>')
      .join();
  final avisoMenor = r.menor
      ? '<p style="margin:16px 0 0;padding:12px 14px;border-radius:12px;background:#fdf3e1;color:#7a4b00;font-size:14px">'
          'Menor de 18 anos: a ficha traz o nome do responsável legal. Confira antes de aprovar.</p>'
      : '';
  final faixaExemplo = r.exemplo
      ? '<tr><td style="padding:10px 24px;background:#fdf3e1;color:#7a4b00;font-size:13px;text-align:center;font-family:$fonte">'
          'Este é um e-mail de <strong>exemplo</strong>, enviado pela administração. Nenhuma ficha foi recebida.</td></tr>'
      : '';
  return _htmlAvisoDiakoHub(igreja: igreja, urlRevisar: urlRevisar, comLogo: comLogo,
    rotulo: 'Novo cadastro de membro', destaque: r.nome,
    previa: '${r.nome} preencheu a ficha de cadastro. Revise e confirme no painel.',
    descricaoHtml: 'Esta pessoa preencheu a ficha pelo link de cadastro e autorizou o uso dos dados (LGPD). A ficha fica <strong style="color:$texto">pendente</strong> até alguém da equipe revisar e confirmar.',
    conteudoHtml: '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="font-family:$fonte">$tabela</table>$avisoMenor',
    botao: 'Revisar e confirmar cadastro',
    notaHtml: 'Confira a identidade antes de juntar com uma ficha que já existe.<br>CPF, RG e endereço completo ficam só no painel.',
    faixaHtml: faixaExemplo);
}

/// Estrutura compartilhada: mantém os avisos de membro e louvor na mesma identidade.
/// Os fragmentos HTML são exclusivamente do servidor; valores externos devem ser escapados antes.
String _htmlAvisoDiakoHub({required String igreja, required String urlRevisar, required bool comLogo,
    required String rotulo, required String destaque, required String previa, required String descricaoHtml,
    required String conteudoHtml, required String botao, required String notaHtml, String faixaHtml = ''}) {
  const esc = HtmlEscape(HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true));
  String e(String s) => esc.convert(s);
  const fundo = '#f7f5f0', superficie = '#ffffff', texto = '#2e2d2a', suave = '#5f5c55';
  const linha = '#e4e0d6', primaria = '#1f5f5b', primariaSuave = '#dceae7';
  const fonte = "Inter,-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
  const titulo = "Fraunces,Georgia,'Times New Roman',serif";
  final logo = comLogo
      ? '<img src="cid:$_cidLogo" alt="${e(igreja)}" width="220" style="display:block;margin:0 auto;width:220px;max-width:70%;height:auto;border:0">'
      : '<div style="font-family:$titulo;font-size:22px;font-weight:600;color:$primaria;text-align:center">${e(igreja)}</div>';

  return '''<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light"><meta name="supported-color-schemes" content="light">
<title>${e(rotulo)}</title></head>
<body style="margin:0;padding:0;background:$fundo;-webkit-text-size-adjust:100%">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">${e(previa)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:$fundo">
<tr><td align="center" style="padding:28px 12px">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:560px;background:$superficie;border:1px solid $linha;border-radius:20px;overflow:hidden">
    $faixaHtml
    <tr><td style="padding:28px 24px 20px;border-bottom:1px solid $linha">$logo</td></tr>
    <tr><td style="padding:28px 28px 8px;font-family:$fonte;color:$texto">
      <p style="margin:0 0 6px;font-size:12px;font-weight:600;letter-spacing:.12em;text-transform:uppercase;color:$primaria">${e(rotulo)}</p>
      <h1 style="margin:0 0 10px;font-family:$titulo;font-size:28px;line-height:1.2;font-weight:600;color:$texto">${e(destaque)}</h1>
      <p style="margin:0 0 20px;font-size:15px;line-height:1.5;color:$suave">$descricaoHtml</p>
      $conteudoHtml
    </td></tr>
    <tr><td align="center" style="padding:24px 28px 8px">
      <table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr><td align="center" bgcolor="$primaria" style="border-radius:27px">
        <a href="${e(urlRevisar)}" target="_blank" style="display:inline-block;padding:15px 34px;font-family:$fonte;font-size:16px;font-weight:600;color:#ffffff;text-decoration:none;border-radius:27px">${e(botao)}</a>
      </td></tr></table>
    </td></tr>
    <tr><td style="padding:8px 28px 28px;font-family:$fonte;font-size:13px;line-height:1.5;color:$suave;text-align:center">
      $notaHtml
    </td></tr>
    <tr><td style="padding:16px 24px;background:$primariaSuave;font-family:$fonte;font-size:12px;color:$primaria;text-align:center">
      Aviso automático do DiakoHub · ${e(igreja)}
    </td></tr>
  </table>
</td></tr></table>
</body></html>''';
}

String _dataSugestaoLouvor(Map<String, dynamic> resumo) {
  final data = DateTime.tryParse(resumo['enviadaEm'] as String? ?? '');
  return data == null ? 'Não informada' : _dataHoraBr(data);
}

/// Mesmo cartão do aviso de membro, sem carregar conteúdo externo nem incluir anotações internas.
String htmlAvisoSugestaoLouvor(Map<String, dynamic> resumo,
    {required String igreja, required String urlRevisar, bool comLogo = true}) {
  final uri = Uri.tryParse(urlRevisar);
  if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw const FormatException('Link de revisão inválido.');
  }
  const esc = HtmlEscape(HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true));
  String e(String s) => esc.convert(s);
  final video = idVideoYoutube(resumo['referencia'] as String? ?? '');
  final linhas = <(String, String)>[
    ('Intérprete', resumo['cantor'] as String? ?? ''),
    ('Sugerida por', resumo['nome'] as String? ?? ''),
    ('Recebida em', _dataSugestaoLouvor(resumo)), ('Situação', 'Em análise'),
  ];
  final tabela = linhas.map((l) => '<tr>'
      '<td style="padding:10px 0;border-top:1px solid #e4e0d6;color:#5f5c55;font-size:14px;width:44%;vertical-align:top">${e(l.$1)}</td>'
      '<td style="padding:10px 0;border-top:1px solid #e4e0d6;color:#2e2d2a;font-size:15px;font-weight:600;vertical-align:top">${e(l.$2)}</td></tr>').join();
  final linkVideo = video == null ? '' : '<p style="margin:16px 0 0;font-size:14px">'
      '<a href="https://www.youtube.com/watch?v=${e(video)}" target="_blank" style="color:#1f5f5b;font-weight:600">Ver vídeo no YouTube</a></p>';
  const fonte = "Inter,-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
  return _htmlAvisoDiakoHub(igreja: igreja, urlRevisar: urlRevisar, comLogo: comLogo,
    rotulo: 'Nova sugestão de louvor', destaque: resumo['titulo'] as String? ?? '',
    previa: '${resumo['nome']} sugeriu ${resumo['titulo']}. Revise a sugestão no painel.',
    descricaoHtml: 'Uma nova música foi sugerida por um integrante do louvor. Ela está <strong style="color:#2e2d2a">Em análise</strong> e só poderá entrar nas escalas após a aprovação da comissão.',
    conteudoHtml: '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="font-family:$fonte">$tabela</table>$linkVideo',
    botao: 'Revisar sugestão', notaHtml: 'Acesse o painel com sua conta para revisar a música.<br>Os destinatários deste aviso recebem em cópia oculta.');
}

String textoAvisoSugestaoLouvor(Map<String, dynamic> resumo, {required String igreja, required String urlRevisar}) =>
    'Nova sugestão de louvor - $igreja\n\nUma nova sugestão de louvor aguarda análise.\n\n'
    'Música: ${resumo['titulo']}\nIntérprete: ${resumo['cantor']}\n'
    'Sugerida por: ${resumo['nome']}\nRecebida em: ${_dataSugestaoLouvor(resumo)}\n'
    'Situação: Em análise\nVídeo: ${resumo['referencia']}\n\nRevisar no painel: $urlRevisar';

String textoAvisoCadastro(ResumoCadastro r, {required String igreja, required String urlRevisar}) {
  final contatos = [
    if (r.whatsapp != null) 'WhatsApp: ${_telefoneBr(r.whatsapp!)}',
    if (r.telefone != null) 'Telefone: ${_telefoneBr(r.telefone!)}',
    if (r.email != null) 'E-mail: ${r.email}',
  ].join('\n');
  return '${r.exemplo ? '[EXEMPLO - nenhuma ficha foi recebida]\n\n' : ''}'
      'Novo cadastro de membro - $igreja\n\n'
      '${r.nome} preencheu a ficha pelo link de cadastro.\n$contatos\n'
      '${r.cidade != null ? 'Endereço: ${r.cidade}\n' : ''}'
      'Familiares informados: ${r.familiares}\n'
      'Recebido em: ${_dataHoraBr(r.recebidoEm)}\n'
      '${r.menor ? 'Menor de 18 anos: confira o responsável legal.\n' : ''}\n'
      'Revise e confirme no painel: $urlRevisar\n';
}

/// Avisa a equipe de que chegou uma ficha pelo cadastro público.
/// Vai para [Configuracoes.destinatarioCadastros] (ou o destinatário geral dos avisos).
Future<void> enviarEmailCadastro(Configuracoes cfg, ResumoCadastro r,
    {required String urlRevisar, String? arquivoLogo}) async {
  final logo = arquivoLogo != null && File(arquivoLogo).existsSync() ? File(arquivoLogo) : null;
  final igreja = cfg.nomeIgreja;
  final mensagem = Message()
    ..from = Address(cfg.smtpRemetente, 'DiakoHub')
    ..subject = '${r.exemplo ? '[Exemplo] ' : ''}Novo cadastro: ${r.nome}'
    ..text = textoAvisoCadastro(r, igreja: igreja, urlRevisar: urlRevisar)
    ..html = htmlAvisoCadastro(r, igreja: igreja, urlRevisar: urlRevisar, comLogo: logo != null);
  for (final d in cfg.destinatarioCadastros.split(RegExp(r'[,;\s]+'))) {
    if (d.isNotEmpty) mensagem.recipients.add(d);
  }
  if (logo != null) {
    mensagem.attachments.add(FileAttachment(logo, contentType: 'image/png')
      ..location = Location.inline
      ..cid = '<$_cidLogo>');
  }
  await send(mensagem, _servidor(cfg));
}

/// Ata pronta para envio: o PDF já gerado e os destinatários conferidos pelo servidor.
class EmailAta {
  EmailAta({
    required this.destinatarios,
    required this.titulo,
    required this.dataReuniao,
    required this.situacao,
    required this.pdf,
    required this.nomePdf,
    this.mensagem = '',
    this.remetente = '',
  });

  final List<String> destinatarios;
  final String titulo;
  final String dataReuniao;
  final String situacao;
  final List<int> pdf;
  final String nomePdf;

  /// Recado opcional de quem enviou.
  final String mensagem;

  /// Nome de quem enviou pelo painel.
  final String remetente;
}

String textoEmailAta(EmailAta a, {required String igreja}) =>
    '${a.titulo}\n$igreja\n\n'
    'Reunião de ${a.dataReuniao} · ${a.situacao}\n\n'
    '${a.mensagem.isEmpty ? '' : '${a.mensagem}\n\n'}'
    'A ata completa segue em PDF anexo.\n'
    '${a.remetente.isEmpty ? '' : 'Enviado por ${a.remetente} pelo DiakoHub.\n'}';

/// Corpo HTML do envio da ata, no mesmo padrão do aviso de cadastro ([htmlAvisoCadastro]):
/// logo inline (cid:), prévia oculta, tabela de dados e faixa de rodapé, tudo com estilos inline.
String htmlEmailAta(EmailAta a, {required String igreja, bool comLogo = true}) {
  const esc = HtmlEscape(HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true));
  String e(String s) => esc.convert(s);
  const fundo = '#f7f5f0', superficie = '#ffffff', texto = '#2e2d2a', suave = '#5f5c55';
  const linha = '#e4e0d6', primaria = '#1f5f5b', primariaSuave = '#dceae7';
  const fonte = "Inter,-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
  const titulo = "Fraunces,Georgia,'Times New Roman',serif";

  final linhas = <(String, String)>[
    ('Data da reunião', a.dataReuniao),
    ('Situação', a.situacao),
    if (a.remetente.isNotEmpty) ('Enviada por', a.remetente),
  ];
  final tabela = linhas
      .map((l) => '<tr>'
          '<td style="padding:10px 0;border-top:1px solid $linha;color:$suave;font-size:14px;width:44%;vertical-align:top">${e(l.$1)}</td>'
          '<td style="padding:10px 0;border-top:1px solid $linha;color:$texto;font-size:15px;font-weight:600;vertical-align:top">${e(l.$2)}</td>'
          '</tr>')
      .join();
  final recado = a.mensagem.isEmpty
      ? ''
      : '<p style="margin:16px 0 0;padding:12px 14px;border-radius:12px;background:$primariaSuave;color:$texto;font-size:15px;line-height:1.5;white-space:pre-line">${e(a.mensagem)}</p>';
  final logo = comLogo
      ? '<img src="cid:$_cidLogo" alt="${e(igreja)}" width="220" style="display:block;margin:0 auto;width:220px;max-width:70%;height:auto;border:0">'
      : '<div style="font-family:$titulo;font-size:22px;font-weight:600;color:$primaria;text-align:center">${e(igreja)}</div>';

  return '''<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light"><meta name="supported-color-schemes" content="light">
<title>${e(a.titulo)}</title></head>
<body style="margin:0;padding:0;background:$fundo;-webkit-text-size-adjust:100%">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">Ata da reunião de ${e(a.dataReuniao)} em PDF anexo.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:$fundo">
<tr><td align="center" style="padding:28px 12px">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:560px;background:$superficie;border:1px solid $linha;border-radius:20px;overflow:hidden">
    <tr><td style="padding:28px 24px 20px;border-bottom:1px solid $linha">$logo</td></tr>
    <tr><td style="padding:28px 28px 8px;font-family:$fonte;color:$texto">
      <p style="margin:0 0 6px;font-size:12px;font-weight:600;letter-spacing:.12em;text-transform:uppercase;color:$primaria">Ata de reunião</p>
      <h1 style="margin:0 0 10px;font-family:$titulo;font-size:28px;line-height:1.2;font-weight:600;color:$texto">${e(a.titulo)}</h1>
      <p style="margin:0 0 20px;font-size:15px;line-height:1.5;color:$suave">A ata completa segue em <strong style="color:$texto">PDF anexo</strong>.</p>
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="font-family:$fonte">$tabela</table>
      $recado
    </td></tr>
    <tr><td style="padding:20px 28px 28px;font-family:$fonte;font-size:13px;line-height:1.5;color:$suave;text-align:center">
      Você recebeu esta ata como participante ou interessado na reunião.<br>Os destinatários vão em cópia oculta.
    </td></tr>
    <tr><td style="padding:16px 24px;background:$primariaSuave;font-family:$fonte;font-size:12px;color:$primaria;text-align:center">
      Enviado pelo DiakoHub · ${e(igreja)}
    </td></tr>
  </table>
</td></tr></table>
</body></html>''';
}

/// Envia a ata com o PDF anexo. Destinatários em cópia oculta: ninguém vê o e-mail dos outros.
Future<void> enviarEmailAta(Configuracoes cfg, EmailAta a, {String? arquivoLogo}) async {
  final logo = arquivoLogo != null && File(arquivoLogo).existsSync() ? File(arquivoLogo) : null;
  final igreja = cfg.nomeIgreja;
  final mensagem = Message()
    ..from = Address(cfg.smtpRemetente, 'DiakoHub')
    ..subject = a.titulo
    ..text = textoEmailAta(a, igreja: igreja)
    ..html = htmlEmailAta(a, igreja: igreja, comLogo: logo != null)
    ..bccRecipients.addAll(a.destinatarios)
    ..attachments.add(StreamAttachment(Stream.value(a.pdf), 'application/pdf', fileName: a.nomePdf));
  if (logo != null) {
    mensagem.attachments.add(FileAttachment(logo, contentType: 'image/png')
      ..location = Location.inline
      ..cid = '<$_cidLogo>');
  }
  await send(mensagem, _servidor(cfg));
}
