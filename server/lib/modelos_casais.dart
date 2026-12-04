/// Textos padrão das mensagens de aniversário de casamento (Casais e Família).
///
/// A Administração › Modelos de mensagem edita os dois; vazio na configuração
/// significa o texto original abaixo. Os campos entre chaves são trocados pelos
/// dados do casal quando alguém prepara a mensagem.
library;

/// Campo → o que ele vira (a descrição aparece na Administração).
const camposModeloCasais = {
  'nomes': 'Os nomes do casal (ex.: João Silva e Maria Silva)',
  'tempo': 'O tempo de casados (ex.: 25 anos de casamento)',
  'anos': 'Só o número de anos (ex.: 25)',
  'data': 'A data do aniversário (ex.: 12/12/2026)',
  'igreja': 'O nome da igreja',
};

const modeloCasaisWhatsappPadrao = '💍 *Feliz aniversário de casamento!*\n\n'
    'Queridos *{nomes}*,\n\n'
    'Celebrar *{tempo}* é uma bênção! Que alegria compartilhar essa data especial com vocês! ❤️\n\n'
    '🙏 Que Deus continue sendo o centro dessa união, renovando o amor, a amizade e o cuidado '
    'de um pelo outro. Que o lar de vocês seja sempre cheio de paz, acolhimento e fé.\n\n'
    '✨ Que venham novos capítulos de cumplicidade, sonhos compartilhados e motivos para agradecer!\n\n'
    'Recebam nosso carinho e nossas orações. Parabéns por essa linda história!\n\n'
    '*Ministério de Casais e Família*';

const modeloCasaisEmailPadrao = 'Queridos {nomes},\n\n'
    'Neste dia {data}, celebramos com carinho a história de vocês: {tempo}! 💍\n\n'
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
    'Com carinho,\nMinistério de Casais e Família\n{igreja}';

final _campo = RegExp(r'\{([^{}\s]{1,30})\}');

/// Campos entre chaves que o modelo usa e que não existem (ex.: `{nome}`).
List<String> camposDesconhecidosCasais(String modelo) => [
      for (final m in _campo.allMatches(modelo))
        if (!camposModeloCasais.containsKey(m.group(1))) '{${m.group(1)}}'
    ].toSet().toList();

/// Troca os campos pelos dados do casal. Campos desconhecidos ficam como estão.
String preencherModeloCasais(String modelo, Map<String, dynamic> casal,
    {required String igreja}) {
  final anos = casal['anos'];
  final valores = {
    'nomes': '${casal['nome']} e ${casal['conjugeNome'] ?? 'seu cônjuge'}',
    'tempo': '$anos ${anos == 1 ? 'ano' : 'anos'} de casamento',
    'anos': '$anos',
    'data': (casal['dataAniversario'] as String? ?? '')
        .split('-')
        .reversed
        .join('/'),
    'igreja': igreja,
  };
  return modelo.replaceAllMapped(
      _campo, (m) => valores[m.group(1)] ?? m.group(0)!);
}
