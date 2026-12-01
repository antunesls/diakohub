import 'configuracoes.dart';
import 'email_devocionais.dart';

/// E-mail para quem se inscreveu pelo link público de um encontro.
class EmailInscricao {
  const EmailInscricao(
      {required this.destinatario,
      required this.assunto,
      required this.texto,
      required this.html,
      String? htmlSemLogo})
      : _htmlSemLogo = htmlSemLogo;
  final String destinatario, assunto, texto, html;
  final String? _htmlSemLogo;

  /// Alternativa textual da marca quando o arquivo do logo não está disponível.
  String get htmlSemLogo => _htmlSemLogo ?? html;
}

/// "2026-12-12T19:30" → "12/12/2026 às 19:30" (lê o texto, sem fuso).
String _quando(Object? iso) {
  if (iso is! String || iso.length < 10) return '';
  final data = iso.substring(0, 10).split('-').reversed.join('/');
  return iso.length >= 16 ? '$data às ${iso.substring(11, 16)}' : data;
}

/// [situacao]: "confirmada" (vaga garantida), "espera" (entrou na lista de espera) ou
/// "promovida" (saiu da espera). [linkCancelar] vai só quando houver token.
EmailInscricao montarEmailInscricao({
  required String destinatario,
  required String nome,
  required Map<String, dynamic> encontro,
  required int pessoas,
  required String situacao,
  required String igreja,
  String? linkCancelar,
}) {
  final titulo = encontro['titulo'] as String? ?? 'Encontro';
  final assunto = (switch (situacao) {
    'espera' => 'Lista de espera: $titulo',
    'promovida' => 'Vaga confirmada: $titulo',
    _ => 'Inscrição confirmada: $titulo',
  })
      .replaceAll(RegExp(r'[\r\n]'), ' ');
  final abertura = switch (situacao) {
    'espera' =>
      'As vagas estão preenchidas, então sua inscrição entrou na lista de espera. '
          'Se abrir vaga, a equipe confirma e você recebe outro e-mail.',
    'promovida' =>
      'Abriu vaga e a sua inscrição saiu da lista de espera: está confirmada!',
    _ => 'Sua inscrição está confirmada.',
  };
  final local = (encontro['local'] as String? ?? '').trim();
  final linhas = [
    'Olá, $nome!',
    abertura,
    '$titulo\n${_quando(encontro['inicio'])}${local.isEmpty ? '' : '\n$local'}\n'
        '$pessoas ${pessoas == 1 ? 'pessoa' : 'pessoas'} nesta inscrição',
    if (linkCancelar != null)
      'Se não puder ir, cancele por este link para liberar a vaga:\n$linkCancelar',
    if (linkCancelar == null && situacao == 'promovida')
      'Se não puder ir, use o link de cancelamento do e-mail da inscrição ou avise a equipe.',
    igreja,
  ];
  final texto = linhas.join('\n\n');
  String corpo(String Function(String) e) {
    final html = StringBuffer('''
    <tr><td style="padding:28px;font-family:Inter,-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#2e2d2a;font-size:16px;line-height:1.6">
      <h1 style="margin:0 0 18px;font-family:Fraunces,Georgia,'Times New Roman',serif;font-size:28px;line-height:1.2;font-weight:600;color:#2e2d2a">${e(assunto)}</h1>
      <p style="margin:0 0 14px">Olá, ${e(nome)}!</p>
      <p style="margin:0 0 18px">${e(abertura)}</p>
      <p style="margin:0 0 18px;padding:14px 18px;border:1px solid #e4e0d6;border-radius:14px;background:#dceae7;color:#16443f">
        <strong>${e(titulo)}</strong><br>${e(_quando(encontro['inicio']))}${local.isEmpty ? '' : '<br>${e(local)}'}<br>
        $pessoas ${pessoas == 1 ? 'pessoa' : 'pessoas'} nesta inscrição</p>''');
    if (linkCancelar != null) {
      html.write(
          '<p style="margin:0">Se não puder ir, cancele para liberar a vaga: '
          '<a href="${e(linkCancelar)}" style="color:#1f5f5b;text-decoration:underline">cancelar minha inscrição</a>.</p>');
    } else if (situacao == 'promovida') {
      html.write(
          '<p style="margin:0">Se não puder ir, use o link de cancelamento do e-mail da inscrição ou avise a equipe.</p>');
    }
    html.write('</td></tr>');
    return html.toString();
  }

  const previa = 'Confira as informações da sua inscrição.';
  return EmailInscricao(
      destinatario: destinatario,
      assunto: assunto,
      texto: texto,
      html: montarMolduraEmailIgreja(
          igreja: igreja,
          titulo: assunto,
          previa: previa,
          comLogo: true,
          corpo: corpo),
      htmlSemLogo: montarMolduraEmailIgreja(
          igreja: igreja,
          titulo: assunto,
          previa: previa,
          comLogo: false,
          corpo: corpo));
}

/// Usa só o transporte SMTP configurado na Administração.
Future<void> enviarEmailInscricao(Configuracoes cfg, EmailInscricao email,
        {String? arquivoLogo}) =>
    enviarEmailDevocional(
        cfg,
        EmailDevocional(
            destinatario: email.destinatario,
            assunto: email.assunto,
            texto: email.texto,
            html: email.html,
            htmlSemLogo: email.htmlSemLogo),
        arquivoLogo: arquivoLogo);
