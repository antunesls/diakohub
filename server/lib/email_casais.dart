import 'dart:convert';

import 'configuracoes.dart';
import 'email_devocionais.dart';

class EmailCasais {
  const EmailCasais(
      {required this.destinatario,
      required this.assunto,
      required this.texto,
      required this.html,
      String? htmlSemLogo})
      : _htmlSemLogo = htmlSemLogo;
  final String destinatario, assunto, texto, html;
  final String? _htmlSemLogo;
  String get htmlSemLogo => _htmlSemLogo ?? html;
}

EmailCasais montarEmailCasais(Map<String, dynamic> casal,
    {required String destinatario, required String igreja, String? texto}) {
  final anos = casal['anos'];
  final nomes = '${casal['nome']} e ${casal['conjugeNome'] ?? 'seu cônjuge'}';
  final tempo = '$anos ${anos == 1 ? 'ano' : 'anos'} de casamento';
  final data =
      (casal['dataAniversario'] as String? ?? '').split('-').reversed.join('/');
  final mensagem = texto ??
      'Queridos $nomes,\n\n'
          'Neste dia $data, celebramos com carinho ${anos == 1 ? 'seu' : 'seus'} $tempo! 💍\n\n'
          'Cada ano dessa caminhada representa uma história construída com amor, '
          'companheirismo e dedicação. Entre alegrias, aprendizados e desafios, '
          'vocês seguem escrevendo juntos uma história única e preciosa. ❤️\n\n'
          '🙏 Nossa oração é que Deus continue sendo o centro dessa união, '
          'renovando a cada dia a amizade, a paciência e a disposição de cuidar '
          'um do outro. Que o lar de vocês seja sempre um lugar de paz, '
          'acolhimento e fé.\n\n'
          'Que os próximos capítulos sejam repletos de cumplicidade, sonhos '
          'compartilhados e motivos para agradecer. Que nunca faltem diálogo, '
          'ternura e a alegria de caminhar lado a lado! ✨\n\n'
          'Recebam nosso carinho e nossas orações. Feliz aniversário de casamento!\n\n'
          'Com carinho,\nMinistério de Casais e Família\n$igreja';
  const escapar = HtmlEscape(HtmlEscapeMode.element);
  const fonte =
      "Inter,-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
  const titulo = "Fraunces,Georgia,'Times New Roman',serif";
  final paragrafos = mensagem
      .split(RegExp(r'\r?\n\s*\r?\n'))
      .map((p) =>
          '<p style="margin:0 0 14px;font-family:$fonte;font-size:16px;line-height:1.65;color:#2e2d2a;">'
          '${escapar.convert(p).replaceAll('\n', '<br>')}</p>')
      .join();
  // O texto editado continua literal: nunca é interpretado como HTML.
  final destaque = casal['nome'] == null
      ? ''
      : '<div style="margin:20px 0 24px;padding:16px 18px;border-radius:14px;background:#dceae7;">'
          '<p style="margin:0 0 6px;font-family:$titulo;font-size:23px;color:#16443f;">${escapar.convert(nomes)}</p>'
          '<p style="margin:0;font-family:$fonte;font-size:16px;line-height:1.6;color:#1f5f5b;">${escapar.convert(tempo)}<br>${escapar.convert(data)}</p></div>';
  String corpo(String Function(String) e) => '''
    <tr><td style="padding:28px 28px 8px;font-family:$fonte;color:#2e2d2a;overflow-wrap:anywhere;">
      <p style="margin:0 0 6px;font-size:12px;font-weight:600;letter-spacing:.12em;text-transform:uppercase;color:#1f5f5b">Casais e Família</p>
      <h1 style="margin:0 0 8px;font-family:$titulo;font-size:30px;line-height:1.2;font-weight:600;color:#2e2d2a">💍 Celebrando o amor e a união</h1>
      $destaque$paragrafos
    </td></tr>
    <tr><td style="padding:8px 28px 28px;font-family:$fonte;font-size:13px;line-height:1.5;color:#5f5c55;text-align:center">
      Mensagem direta de Casais e Família · ${e(igreja)}
    </td></tr>''';
  String html(bool comLogo) => montarMolduraEmailIgreja(
      igreja: igreja,
      titulo: 'Feliz aniversário de casamento!',
      previa: casal['nome'] == null
          ? 'Recebam nosso carinho e nossas orações.'
          : '$nomes, celebramos $tempo!',
      comLogo: comLogo,
      corpo: corpo);
  return EmailCasais(
      destinatario: destinatario,
      assunto: casal['nome'] == null
          ? '💍 Feliz aniversário de casamento!'
          : '💍 $nomes, celebramos ${anos == 1 ? 'seu 1 ano' : 'seus $anos anos'} de união!',
      texto: mensagem,
      html: html(true),
      htmlSemLogo: html(false));
}

/// Reutiliza apenas o transporte e a configuração SMTP, nunca assinaturas ou conteúdo devocional.
Future<void> enviarEmailCasais(Configuracoes cfg, EmailCasais email,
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
