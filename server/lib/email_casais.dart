import 'dart:convert';

import 'configuracoes.dart';
import 'email_devocionais.dart';

class EmailCasais {
  const EmailCasais(
      {required this.destinatario,
      required this.assunto,
      required this.texto,
      required this.html});
  final String destinatario, assunto, texto, html;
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
  final paragrafos = mensagem
      .split(RegExp(r'\r?\n\s*\r?\n'))
      .map((p) => '<p style="margin:0 0 20px;line-height:1.8;">'
          '${escapar.convert(p).replaceAll('\n', '<br>')}</p>')
      .join();
  // O texto editado continua literal: nunca é interpretado como HTML.
  final destaque = casal['nome'] == null
      ? ''
      : '<p style="margin:22px 0 6px;font-size:23px;color:#244c3c;">${escapar.convert(nomes)}</p>'
          '<p style="margin:0;color:#53665c;font-size:16px;">${escapar.convert(tempo)}<br>${escapar.convert(data)}</p>';
  return EmailCasais(
      destinatario: destinatario,
      assunto: casal['nome'] == null
          ? '💍 Feliz aniversário de casamento!'
          : '💍 $nomes, celebramos ${anos == 1 ? 'seu 1 ano' : 'seus $anos anos'} de união!',
      texto: mensagem,
      html: '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">'
          '<meta name="viewport" content="width=device-width, initial-scale=1">'
          '<title>Feliz aniversário de casamento!</title></head>'
          '<body style="margin:0;padding:24px 12px;background:#f3f6f4;color:#293b32;font-family:Georgia,serif;">'
          '<table role="presentation" width="100%" cellspacing="0" cellpadding="0"><tr><td align="center">'
          '<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:600px;background:#ffffff;border:1px solid #dce6df;border-top:5px solid #ae8b42;">'
          '<tr><td style="padding:32px 24px;text-align:center;background:#edf4ef;border-bottom:1px solid #dce6df;">'
          '<p style="margin:0 0 12px;font-size:32px;">💍</p>'
          '<h1 style="margin:0;font-size:28px;line-height:1.3;font-weight:normal;color:#244c3c;">Celebrando o amor e a união</h1>'
          '$destaque</td></tr>'
          '<tr><td style="padding:28px 24px 8px;font-size:17px;overflow-wrap:anywhere;">$paragrafos</td></tr>'
          '<tr><td style="padding:20px 24px;border-top:1px solid #dce6df;text-align:center;font:14px/1.6 Arial,sans-serif;color:#53665c;">'
          '${escapar.convert(igreja)}<br>Mensagem direta de Casais e Família'
          '</td></tr></table></td></tr></table></body></html>');
}

/// Reutiliza apenas o transporte e a configuração SMTP, nunca assinaturas ou conteúdo devocional.
Future<void> enviarEmailCasais(Configuracoes cfg, EmailCasais email) =>
    enviarEmailDevocional(
        cfg,
        EmailDevocional(
            destinatario: email.destinatario,
            assunto: email.assunto,
            texto: email.texto,
            html: email.html));
