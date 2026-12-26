import 'package:diako_core/diako_core.dart';
import 'package:flutter/material.dart';

import '../app_scope.dart';

/// Conversa com a equipe: o que chega do site aparece em destaque no tablet do pastor. Mensagem
/// normal vira uma faixa no topo, que empurra o conteúdo sem tapar o Avançar; urgente cobre a tela.
/// Nada toca som, para não vazar no microfone.

const _azul = Color(0xFFBBC3FF), _azulEscuro = Color(0xFF141B4D);
const _vermelho = Color(0xFFC5221F), _vermelhoEscuro = Color(0xFF5C0705);

String _hora(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// A conversa e a permissão, juntas: as telas mudam quando qualquer uma muda.
Listenable _mudancas(AppScope s) => Listenable.merge([s.conversa, s.conta, s.settings, s.tempoReal]);

Future<bool> _responder(BuildContext context, String texto) =>
    executar(context, () => AppScope.of(context).conversa.enviar(texto));

/// Põe a faixa de aviso acima do [child] e a gaveta da conversa por cima do lado esquerdo.
class ComConversaDoPastor extends StatelessWidget {
  const ComConversaDoPastor({super.key, required this.child, this.topoSeguro = false});

  final Widget child;

  /// A faixa encosta no topo da tela: desconta a barra de status do Android.
  final bool topoSeguro;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: _mudancas(scope),
      builder: (context, _) {
        final pode = scope.conta.pode('falarComPastor');
        final fila = pode ? scope.conversa.fila : const <MensagemPastor>[];
        // A urgente é da tela cheia (AvisoUrgenteDoPastor).
        final faixa = fila.isNotEmpty && !fila.first.urgente;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (faixa)
              _Faixa(
                key: ValueKey(fila.first.id),
                mensagem: fila.first,
                restantes: fila.length - 1,
                topo: topoSeguro ? MediaQuery.paddingOf(context).top : 0,
              ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaQuery.removePadding(context: context, removeTop: faixa && topoSeguro, child: child),
                  if (pode && scope.conversa.aberta)
                    const Positioned(left: 0, top: 0, bottom: 0, width: 400, child: _Gaveta()),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Mensagem urgente sobre qualquer tela do app (fica acima das telas e diálogos, em main.dart).
class AvisoUrgenteDoPastor extends StatelessWidget {
  const AvisoUrgenteDoPastor({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.maybeOf(context);
    if (scope == null) return child;
    return ListenableBuilder(
      listenable: _mudancas(scope),
      child: child,
      builder: (context, child) {
        final fila = scope.conta.pode('falarComPastor') ? scope.conversa.fila : const <MensagemPastor>[];
        final m = fila.firstOrNull;
        return Stack(
          fit: StackFit.expand,
          children: [
            child!,
            if (m != null && m.urgente)
              Positioned.fill(child: _TelaCheia(key: ValueKey(m.id), mensagem: m, restantes: fila.length - 1)),
          ],
        );
      },
    );
  }
}

/// Abre a conversa do dia. Mostra quantas mensagens faltam ver e se o tablet está sem conexão.
class BotaoConversaDoPastor extends StatelessWidget {
  const BotaoConversaDoPastor({super.key, this.soIcone = false});

  /// Só o ícone, onde falta largura: no palco e durante o culto, para o nome dele continuar legível.
  final bool soIcone;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: _mudancas(scope),
      builder: (context, _) {
        if (!scope.conta.pode('falarComPastor')) return const SizedBox.shrink();
        final novas = scope.conversa.fila.length;
        final offline = !scope.conversa.online || !scope.tempoReal.conectado;
        void alternar() => scope.conversa.aberta = !scope.conversa.aberta;
        final icone = Badge(
          isLabelVisible: novas > 0,
          label: Text('$novas'),
          child: Icon(offline ? Icons.cloud_off_outlined : Icons.forum_outlined),
        );
        if (soIcone) {
          return SizedBox.square(
            dimension: 48,
            child: IconButton.filledTonal(tooltip: 'Falar com a equipe', onPressed: alternar, icon: icone),
          );
        }
        return SizedBox(
          height: 48,
          child: FilledButton.tonalIcon(
            onPressed: alternar,
            icon: icone,
            label: const Text('Equipe'),
          ),
        );
      },
    );
  }
}

/// Pisca de leve ao aparecer, para chamar a atenção sem som. Respeita "remover animações" do Android.
class _Entrada extends StatelessWidget {
  const _Entrada({required this.cor, required this.child});

  final Color cor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return Material(color: cor, child: child);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOut,
      child: child,
      builder: (context, v, child) => Material(color: Color.lerp(cor, Colors.white, v * .6), child: child),
    );
  }
}

class _QuemEnviou extends StatelessWidget {
  const _QuemEnviou({required this.mensagem, required this.restantes, required this.cor, this.tamanho = 16});

  final MensagemPastor mensagem;
  final int restantes;
  final Color cor;
  final double tamanho;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(mensagem.urgente ? Icons.priority_high : Icons.chat_outlined, color: cor, size: tamanho + 6),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              [
                if (mensagem.urgente) 'Urgente',
                if (mensagem.autorNome.isNotEmpty) mensagem.autorNome,
                _hora(mensagem.criadoEm),
                if (restantes > 0) 'mais $restantes na fila',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: cor, fontSize: tamanho, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
}

/// Visto e as respostas prontas.
class _Respostas extends StatelessWidget {
  const _Respostas({required this.mensagem, required this.forte, required this.fundo, required this.texto,
      this.altura = 52, this.fonte = 16, this.alinhamento = WrapAlignment.start});

  /// A mensagem em destaque; null na gaveta sem nada para ver.
  final MensagemPastor? mensagem;
  final Color forte, fundo, texto;
  final double altura, fonte;
  final WrapAlignment alinhamento;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    ButtonStyle estilo(Color fundo, Color texto) => FilledButton.styleFrom(
          backgroundColor: fundo,
          foregroundColor: texto,
          minimumSize: Size(64, altura),
          padding: EdgeInsets.symmetric(horizontal: altura * .38),
          textStyle: TextStyle(fontSize: fonte, fontWeight: FontWeight.w600),
        );
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: alinhamento,
      children: [
        if (mensagem != null)
          FilledButton.icon(
            style: estilo(forte, ThemeData.estimateBrightnessForColor(forte) == Brightness.dark ? Colors.white : Colors.black),
            onPressed: () => scope.conversa.marcarVista(mensagem!),
            icon: const Icon(Icons.done_all),
            label: const Text('Visto'),
          ),
        for (final r in scope.settings.respostasPastor)
          FilledButton(
            style: estilo(fundo, texto),
            onPressed: scope.conversa.enviando ? null : () => _responder(context, r),
            child: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
    );
  }
}

class _Faixa extends StatelessWidget {
  const _Faixa({super.key, required this.mensagem, required this.restantes, this.topo = 0});

  final MensagemPastor mensagem;
  final int restantes;
  final double topo;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: _Entrada(
          cor: _azul,
          child: Padding(
            padding: EdgeInsets.fromLTRB(22, 12 + topo, 22, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _QuemEnviou(mensagem: mensagem, restantes: restantes, cor: _azulEscuro),
                const SizedBox(height: 2),
                Text(
                  mensagem.texto,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _azulEscuro,
                    fontSize: mensagem.texto.length > 60 ? 24 : 32,
                    height: 1.2,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                // Uma linha só: muitas respostas rolam para o lado em vez de comer a altura da Palavra.
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _Respostas(mensagem: mensagem, forte: _azulEscuro, fundo: Colors.white, texto: _azulEscuro),
                ),
              ],
            ),
          ),
        ),
      );
}

class _TelaCheia extends StatelessWidget {
  const _TelaCheia({super.key, required this.mensagem, required this.restantes});

  final MensagemPastor mensagem;
  final int restantes;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: _Entrada(
          cor: _vermelho,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _QuemEnviou(mensagem: mensagem, restantes: restantes, cor: Colors.white, tamanho: 22),
                  const SizedBox(height: 20),
                  Flexible(
                    child: LayoutBuilder(
                      builder: (context, c) => FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: c.maxWidth),
                          child: Text(
                            mensagem.texto,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 68, height: 1.12, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  _Respostas(
                    mensagem: mensagem,
                    forte: _vermelhoEscuro,
                    fundo: Colors.white,
                    texto: _vermelhoEscuro,
                    altura: 68,
                    fonte: 20,
                    alinhamento: WrapAlignment.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// A conversa do dia, sobre o lado esquerdo da tela: o Avançar continua livre.
class _Gaveta extends StatefulWidget {
  const _Gaveta();

  @override
  State<_Gaveta> createState() => _GavetaState();
}

class _GavetaState extends State<_Gaveta> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final texto = _texto.text;
    if (texto.trim().isEmpty) return;
    if (await _responder(context, texto) && mounted && _texto.text == texto) _texto.clear();
  }

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final scope = AppScope.of(context);
    final conversa = scope.conversa;
    final mensagens = conversa.mensagens.reversed.toList();
    return Material(
      elevation: 12,
      color: esquema.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Conversa com a equipe', style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                  tooltip: 'Fechar a conversa',
                  onPressed: () => conversa.aberta = false,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (!conversa.online || !scope.tempoReal.conectado)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('Sem conexão com o site. As mensagens chegam quando ela voltar.',
                    style: TextStyle(color: Colors.amber)),
              ),
            Expanded(
              child: mensagens.isEmpty
                  ? Center(child: Text('Nenhuma mensagem hoje.', style: TextStyle(color: esquema.outline)))
                  : ListView.builder(
                      reverse: true,
                      itemCount: mensagens.length,
                      itemBuilder: (context, i) => _Bolha(mensagens[i]),
                    ),
            ),
            const SizedBox(height: 8),
            // Com o teclado aberto sobra pouca altura: as respostas prontas dão lugar ao texto.
            if (MediaQuery.viewInsetsOf(context).bottom == 0 && MediaQuery.sizeOf(context).height > 500)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _Respostas(
                  mensagem: conversa.fila.firstOrNull,
                  forte: _azul,
                  fundo: esquema.surfaceContainerLow,
                  texto: esquema.onSurface,
                  altura: 48,
                  fonte: 14,
                ),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _texto,
              maxLength: MensagemPastor.maximo,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _enviar(),
              decoration: InputDecoration(
                hintText: 'Escrever para a equipe',
                border: const OutlineInputBorder(),
                counterText: '',
                suffixIcon: IconButton(
                  tooltip: 'Enviar',
                  onPressed: conversa.enviando ? null : _enviar,
                  icon: const Icon(Icons.send),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bolha extends StatelessWidget {
  const _Bolha(this.mensagem);

  final MensagemPastor mensagem;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final m = mensagem;
    final cor = m.doTablet ? esquema.primaryContainer : esquema.surfaceContainerLow;
    final frente = m.doTablet ? esquema.onPrimaryContainer : esquema.onSurface;
    return Align(
      alignment: m.doTablet ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 310),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: cor,
          borderRadius: BorderRadius.circular(14),
          border: m.urgente ? Border.all(color: Colors.redAccent, width: 2) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${m.urgente ? 'Urgente · ' : ''}${m.doTablet ? 'Você' : m.autorNome} · ${_hora(m.criadoEm)}',
                style: TextStyle(fontSize: 12, color: frente.withAlpha(190))),
            Text(m.texto, style: TextStyle(fontSize: 17, color: frente)),
          ],
        ),
      ),
    );
  }
}
