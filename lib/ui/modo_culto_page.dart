import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:diako_core/diako_core.dart';
import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/modo_culto.dart';
import '../holyrics/status_controller.dart';
import 'conversa_pastor.dart';
import 'dia_formato.dart';
import 'home_page.dart';
import 'palco_panel.dart';

/// Segunda interface do tablet, só para o horário do culto: o roteiro do dia, o momento atual
/// e um Avançar grande. Nada de edição aqui. Sai segurando o botão Sair (e o PIN, se houver).
class ModoCultoPage extends StatefulWidget {
  const ModoCultoPage({super.key, this.recadosSelecionados = const {}});

  /// Recados escolhidos na tela de organizar; vazio usa todos os que não expiraram.
  final Set<String> recadosSelecionados;

  @override
  State<ModoCultoPage> createState() => _ModoCultoPageState();
}

IconData iconeDoMomento(TipoMomento t) => switch (t) {
      TipoMomento.contagem => Icons.timer_outlined,
      TipoMomento.boasVindas => Icons.waving_hand_outlined,
      TipoMomento.louvor => Icons.music_note_outlined,
      TipoMomento.recados => Icons.campaign_outlined,
      TipoMomento.ofertas => Icons.volunteer_activism_outlined,
      TipoMomento.ceia => Icons.wine_bar_outlined,
      TipoMomento.motivos => Icons.favorite_outline,
      TipoMomento.palavra => Icons.menu_book_outlined,
      TipoMomento.oracaoFinal => Icons.front_hand_outlined,
      TipoMomento.encerramento => Icons.qr_code_2,
      TipoMomento.livre => Icons.star_outline,
    };

String _dd(int n) => n.toString().padLeft(2, '0');
String _hm(DateTime d) => '${_dd(d.hour)}:${_dd(d.minute)}';
String _mmss(Duration d) => '${_dd(d.inMinutes)}:${_dd(d.inSeconds % 60)}';

/// O que entra no próximo Avançar. Ao mudar de momento vai o título dele, e o passo só quando
/// diz algo a mais (o slide de "Dízimos e ofertas" também se chama "Dízimos e ofertas").
String rotuloDoProximo(String momento, String passo, {required bool mudaDeMomento}) =>
    !mudaDeMomento ? passo : passo.isEmpty || passo == momento ? momento : '$momento · $passo';

class _ModoCultoPageState extends State<ModoCultoPage> {
  ModoCultoController? _controller;
  late final Timer _relogio;

  ModoCultoController get _c => _controller!;
  AppScope get _scope => _c.scope;

  @override
  void initState() {
    super.initState();
    // Relógio, tempo de cada momento e cronômetro da Palavra.
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller ??= ModoCultoController(AppScope.of(context), recadosSelecionados: widget.recadosSelecionados);
  }

  @override
  void dispose() {
    _relogio.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<bool> _acao(Future<void> Function() acao, {String? sucesso}) => executar(context, acao, sucesso: sucesso);

  void _avisar(String texto) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto), duration: const Duration(seconds: 3)));

  Future<void> _avancar() async {
    var fim = false;
    await _acao(() async => fim = !await _c.avancar());
    if (fim && mounted) _avisar('Fim do roteiro. Segure Sair para encerrar o Modo Culto.');
  }

  Future<void> _sair() async {
    final escolha = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sair do Modo Culto?'),
        content: const Text('Voltar depois guarda o ponto do roteiro. Encerrar esquece o progresso deste culto.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, 'pausar'), child: const Text('Voltar depois')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'encerrar'), child: const Text('Encerrar o culto')),
        ],
      ),
    );
    if (escolha == null || !mounted) return;
    if (!await confirmarPin(context, _scope.settings.pin)) return;
    if (escolha == 'encerrar') await _c.encerrar();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _alternarTela({required bool preta}) => _acao(() async {
        final status = _scope.status;
        final client = _scope.client;
        if (preta) {
          await client.telaPreta(!status.telaPreta);
          status.telaPreta = !status.telaPreta;
        } else {
          await client.telaVazia(!status.telaVazia, tema: _scope.settings.tema);
          status.telaVazia = !status.telaVazia;
        }
        await status.atualizar();
      });

  Future<void> _palco(String frase) =>
      _acao(() => _scope.status.mensagemPalco(frase, tema: _scope.settings.tema, papelDeParede: _scope.settings.papelDeParedePalco), sucesso: 'Enviado ao palco: "$frase"');

  /// Liga/desliga o envio ao Holyrics no app inteiro. Ao religar, sincroniza as telas com o
  /// passo atual; se o envio falhar, a chave volta a desligada (nada saiu pela metade).
  Future<void> _alternarProjecao(bool ligada) async {
    _scope.projecao.value = ligada;
    if (!ligada) return;
    if (!await _acao(_c.sincronizarProjecao, sucesso: 'Projeção ligada e sincronizada')) {
      _scope.projecao.value = false;
    }
  }

  /// Trocar de culto/Palavra com o culto iniciado precisa de confirmação: o progresso some.
  Future<bool> _confirmarTroca() async {
    if (!_c.iniciado) return true;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Trocar de culto?'),
            content: const Text('O progresso, os cronômetros e o trecho atuais serão reiniciados.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Trocar e reiniciar')),
            ],
          ),
        ) ??
        false;
  }

  /// Escolhe qualquer culto da escala de hoje em diante (ou volta à seleção automática).
  Future<void> _escolherCulto() async {
    await _scope.escalas.buscarFuturos();
    if (!mounted) return;
    final escolha = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Escolher culto'),
        content: SizedBox(
          width: 480,
          height: 420,
          child: ListView(children: [
            ListTile(
                title: const Text('Seleção automática (hoje)'),
                subtitle: const Text('O tablet escolhe o culto do dia'),
                onTap: () => Navigator.pop(ctx, '')),
            for (final c in _scope.escalas.futuros)
              ListTile(
                title: Text('${c.nome} · ${c.rotulo} · ${c.horaTexto}'),
                subtitle: Text('${c.data} · ${c.hora}'),
                onTap: () => Navigator.pop(ctx, c.id),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
      ),
    );
    if (escolha == null || !mounted || !await _confirmarTroca() || !mounted) return;
    final culto = _scope.escalas.futuros.where((c) => c.id == escolha).firstOrNull;
    await _acao(() => _c.selecionarCulto(culto));
  }

  /// Escolhe a Palavra do dia entre todas as prontas, inclusive as já usadas em outra data.
  /// As da data do culto aparecem primeiro; o campo de busca filtra por título, série ou texto.
  Future<void> _escolherPalavra() async {
    final repo = _scope.palavra;
    final dia = _c.culto?.data ?? diaIso(DateTime.now());
    await repo.buscarProntas();
    if (!mounted) return;
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Escolher Palavra'),
        content: SizedBox(
          width: 480,
          height: 420,
          child: ListenableBuilder(
            listenable: repo,
            builder: (ctx, _) {
              final opcoes = [...repo.opcoes]..sort((a, b) {
                  final doDia = (a.data == dia ? 0 : 1).compareTo(b.data == dia ? 0 : 1);
                  return doDia != 0 ? doDia : b.data.compareTo(a.data);
                });
              return Column(children: [
                TextField(
                  decoration: const InputDecoration(
                      hintText: 'Buscar pelo título, série ou texto', prefixIcon: Icon(Icons.search)),
                  onChanged: (t) => repo.buscarProntas(busca: t),
                ),
                Expanded(
                  child: ListView(children: [
                    ListTile(
                        title: const Text('Automática'),
                        subtitle: const Text('Volta à escolha automática do dia'),
                        onTap: () => Navigator.pop(ctx, '')),
                    if (opcoes.isEmpty) const ListTile(title: Text('Nenhuma Palavra pronta encontrada')),
                    for (final p in opcoes)
                      ListTile(
                          title: Text(p.titulo),
                          subtitle: Text(p.data == dia ? 'Desta data' : dataBr(p.data)),
                          onTap: () => Navigator.pop(ctx, p.id)),
                  ]),
                ),
              ]);
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
      ),
    );
    if (id == null || !mounted || !await _confirmarTroca() || !mounted) return;
    await _acao(() => _c.selecionarPalavra(id));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _avisar('Segure o botão Sair para sair do Modo Culto.');
      },
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([_c, scope.status, scope.motivos, scope.visitas, scope.projecao]),
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _topo(context),
                Expanded(
                  child: ComConversaDoPastor(
                    child: _c.iniciado && _c.posicao != null ? _durante(context) : _antes(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Topo ----------

  Widget _topo(BuildContext context) {
    final tema = Theme.of(context);
    final esquema = tema.colorScheme;
    final culto = _c.culto;
    final agora = DateTime.now();
    final pregador = (culto?.pastoral['Pregação'] ?? const <String>[]).join(', ');
    final subtitulo = [
      if (culto != null) '${culto.rotulo} · ${culto.horaTexto}',
      if (pregador.isNotEmpty) 'Ministração: $pregador',
      if (_c.palavra != null) 'Palavra: ${_c.palavra!.titulo}',
    ].join(' · ');

    String relogio = '';
    final inicio = _c.inicioDoCulto;
    if (inicio != null) {
      relogio = '${agora.difference(inicio).inMinutes} min de culto';
    } else if (RegExp(r'^\d{2}:\d{2}$').hasMatch(culto?.hora ?? '')) {
      final p = culto!.hora.split(':');
      // Culto escolhido de outro dia: a contagem usa a data dele, não a de hoje.
      final dia = DateTime.tryParse(culto.data) ?? agora;
      final hora = DateTime(dia.year, dia.month, dia.day, int.parse(p[0]), int.parse(p[1]));
      final falta = hora.difference(agora);
      relogio = falta.isNegative ? 'hora do culto' : 'começa em ${falta.inMinutes + 1} min';
    }

    return Material(
      color: esquema.surfaceContainerLow,
      child: SizedBox(
        height: 76,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Image.asset('assets/logo/simbolo_claro.png', width: 52, semanticLabel: 'Igreja Diakonia Tulipas'),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      culto == null ? 'Culto de hoje' : '${culto.nome}${culto.ceia ? ' · Santa Ceia' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tema.textTheme.titleLarge,
                    ),
                    if (subtitulo.isNotEmpty)
                      Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: esquema.outline)),
                  ],
                ),
              ),
              if (_c.iniciado) ...[
                Chip(
                  avatar: const Icon(Icons.circle, size: 12, color: Colors.redAccent),
                  label: const Text('MODO CULTO', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: .5)),
                  backgroundColor: esquema.errorContainer,
                ),
                const SizedBox(width: 12),
              ],
              BotaoConversaDoPastor(soIcone: _c.iniciado),
              const SizedBox(width: 12),
              const StatusHolyricsChip(),
              IconButton(
                tooltip: 'Escolher culto',
                onPressed: _escolherCulto,
                icon: const Icon(Icons.event_outlined),
              ),
              IconButton(
                tooltip: 'Escolher Palavra',
                onPressed: _escolherPalavra,
                icon: const Icon(Icons.menu_book_outlined),
              ),
              const SizedBox(width: 8),
              Icon(_scope.projecao.value ? Icons.live_tv_outlined : Icons.tv_off_outlined,
                  color: _scope.projecao.value ? null : esquema.error),
              Tooltip(
                message: _scope.projecao.value ? 'Projeção' : 'Projeção desligada',
                child: Switch(
                  key: const Key('chave-projecao'),
                  value: _scope.projecao.value,
                  onChanged: _alternarProjecao,
                ),
              ),
              const SizedBox(width: 18),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_hm(agora),
                      style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w500)),
                  if (relogio.isNotEmpty) Text(relogio, style: TextStyle(fontSize: 12, color: esquema.outline)),
                ],
              ),
              const SizedBox(width: 16),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: () => _avisar('Segure o botão Sair para sair do Modo Culto.'),
                  onLongPress: _sair,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sair'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- Antes do culto ----------

  Widget _antes(BuildContext context) {
    final scope = _scope;
    final tema = Theme.of(context);
    final culto = _c.culto;
    final rotulo = tema.textTheme.labelLarge?.copyWith(color: tema.colorScheme.outline);
    final recados = _c.recados;
    final aguardando = scope.motivos.aguardando.length;
    final aprovados = scope.motivos.projetaveis.length;
    final visitantes = scope.visitas.pendentes;
    final conectado = scope.status.conexao == Conexao.conectado;
    final temContagem = _c.roteiro.any((m) => m.tipo == TipoMomento.contagem);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 12, 24),
            children: [
              Text('PRONTO PARA COMEÇAR?', style: rotulo),
              const SizedBox(height: 10),
              _Conferencia(
                icone: Icons.link,
                ok: conectado,
                titulo: conectado ? 'Holyrics conectado' : 'Holyrics desconectado',
                detalhe: conectado ? 'Telão e TV do palco respondendo' : (scope.status.erro ?? 'Confira o PC da igreja.'),
              ),
              if (culto == null)
                const _Conferencia(
                  icone: Icons.event_busy_outlined,
                  ok: false,
                  titulo: 'Sem culto na escala de hoje',
                  detalhe: 'O roteiro sai sem contagem e sem louvor.',
                ),
              _Conferencia(
                icone: Icons.campaign_outlined,
                ok: recados.isNotEmpty,
                titulo: recados.isEmpty ? 'Nenhum recado para hoje' : '${recados.length} recado(s) para hoje',
                detalhe: recados.isEmpty
                    ? 'Selecione recados na tela de organizar.'
                    : recados.map((r) => r.titulo).join(', '),
              ),
              if (culto != null)
                _Conferencia(
                  icone: Icons.music_note_outlined,
                  ok: culto.musicas.isNotEmpty,
                  titulo: culto.musicas.isEmpty ? 'Músicas ainda não escolhidas' : 'Louvor com ${culto.musicas.length} música(s)',
                  detalhe: culto.musicas.isEmpty
                      ? 'O ministro escolhe as músicas pelo painel.'
                      : culto.musicas.map((m) => m.tom.isEmpty ? m.titulo : '${m.titulo} (${m.tom})').join(', '),
                ),
              _Conferencia(
                icone: Icons.volunteer_activism_outlined,
                ok: aguardando == 0,
                titulo: aguardando == 0 ? '$aprovados motivo(s) aprovado(s)' : '$aguardando pedido(s) aguardando aprovação',
                detalhe: aguardando == 0 ? 'Vão ao telão no momento de oração.' : '$aprovados motivo(s) já aprovado(s) vão ao telão.',
                acao: aguardando == 0
                    ? null
                    : FilledButton.tonal(onPressed: () => _revisarPedidos(context), child: const Text('Revisar')),
              ),
              _Conferencia(
                icone: Icons.waving_hand_outlined,
                ok: true,
                titulo: visitantes.isEmpty ? 'Nenhum visitante para citar ainda' : '${visitantes.length} visitante(s) para citar',
                detalhe: [
                  if (visitantes.isNotEmpty) visitantes.map((v) => v.nome).join(', '),
                  'A lista atualiza sozinha',
                ].join(' · '),
              ),
              if (culto?.ceia ?? false)
                const _Conferencia(
                  icone: Icons.wine_bar_outlined,
                  ok: true,
                  titulo: 'Santa Ceia hoje',
                  detalhe: 'O momento da Ceia entra no roteiro.',
                ),
            ],
          ),
        ),
        SizedBox(
          width: 420,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 18, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Cartao(children: [
                  Text('CONTAGEM NO TELÃO', style: rotulo),
                  Text(
                    temContagem ? culto!.hora : '--:--',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w500),
                  ),
                  Text(
                    temContagem ? '“O culto começa em” até a hora da escala' : 'Sem hora do culto na escala de hoje',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: tema.colorScheme.outline),
                  ),
                  SizedBox(
                    height: 76,
                    child: FilledButton.icon(
                      onPressed: temContagem ? () => _acao(_c.iniciarContagem, sucesso: 'Contagem no telão') : null,
                      icon: const Icon(Icons.timer_outlined, size: 32),
                      label: const Text('Iniciar contagem', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                _Cartao(children: [
                  Text('ROTEIRO DE HOJE · ${_c.roteiro.length} MOMENTOS', style: rotulo),
                  Text(_c.roteiro.map((m) => m.titulo).join(' · '), style: TextStyle(color: tema.colorScheme.outline)),
                  SizedBox(
                    height: 60,
                    child: FilledButton.tonalIcon(
                      onPressed: _c.roteiro.isEmpty ? null : () => _acao(_c.comecarCulto),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Começar o culto agora', style: TextStyle(fontSize: 16)),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _revisarPedidos(BuildContext context) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Pedidos aguardando'),
          content: SizedBox(
            width: 560,
            child: ListenableBuilder(
              listenable: _scope.motivos,
              builder: (ctx, _) => _ChegouAgora(scope: _scope, soPedidos: true, acao: _acao),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar'))],
        ),
      );

  // ---------- Durante o culto ----------

  Widget _durante(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 290, child: _trilha(context)),
          Expanded(child: _centro(context)),
          SizedBox(
            width: 330,
            child: _c.momentoAtual?.tipo == TipoMomento.palavra && _c.palavra != null
                ? _comandoLeitura(context)
                : _comando(context),
          ),
        ],
      );

  Widget _trilha(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final roteiro = _c.roteiro;
    final atual = roteiro.indexWhere((m) => m.chave == _c.posicao!.chave);
    return Material(
      color: esquema.surfaceContainerLow,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: roteiro.length,
        itemBuilder: (context, i) {
          final m = roteiro[i];
          final agora = i == atual;
          final inicio = _c.inicioDe(m);
          // Passou por ele: ✓ só se foi projetado; pulado fica apagado, sem ✓.
          final passou = i < atual, feito = passou && inicio != null;
          return Opacity(
            opacity: passou ? .5 : 1,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Material(
                color: agora ? esquema.primaryContainer.withAlpha(115) : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: agora ? BorderSide(color: esquema.primary, width: 2) : BorderSide.none,
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _acao(() => _c.irPara(PosicaoRoteiro.de(m))),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 46,
                          child: Text(inicio == null ? '' : _hm(inicio),
                              style: TextStyle(fontSize: 13, color: esquema.outline)),
                        ),
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: agora ? esquema.primary : esquema.surfaceContainerHighest,
                          foregroundColor: agora ? esquema.onPrimary : (feito ? Colors.greenAccent : esquema.outline),
                          child: Icon(feito ? Icons.check : iconeDoMomento(m.tipo), size: 16),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.titulo, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                              if (m.detalhe.isNotEmpty)
                                Text(m.detalhe,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: esquema.outline)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _centro(BuildContext context) {
    final tema = Theme.of(context);
    final esquema = tema.colorScheme;
    final momento = _c.momentoAtual!;
    final inicio = _c.inicioDe(momento);
    final previsto = _c.previsto(momento);
    final decorrido = inicio == null ? Duration.zero : DateTime.now().difference(inicio);
    final passou = previsto > 0 && decorrido.inMinutes >= previsto;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: esquema.primaryContainer, borderRadius: BorderRadius.circular(16)),
                child: Icon(iconeDoMomento(momento.tipo), size: 30, color: esquema.onPrimaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(momento.titulo, style: tema.textTheme.headlineSmall),
                    if (momento.detalhe.isNotEmpty)
                      Text(momento.detalhe, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: esquema.outline)),
                  ],
                ),
              ),
              if (previsto > 0)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text.rich(TextSpan(children: [
                      TextSpan(
                          text: _mmss(decorrido),
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
                      TextSpan(text: '  / $previsto min', style: TextStyle(color: esquema.outline)),
                    ])),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 160,
                      child: LinearProgressIndicator(
                        value: math.min(1, decorrido.inSeconds / (previsto * 60)),
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                        color: passou ? Colors.amber : Colors.greenAccent.shade400,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: switch (momento.tipo) {
              TipoMomento.louvor => _louvor(context, momento),
              TipoMomento.palavra => _c.palavra == null ? _palavra(context) : _leitura(context),
              _ => _slides(context, momento),
            },
          ),
        ],
      ),
    );
  }

  Widget _slides(BuildContext context, Momento momento) {
    final esquema = Theme.of(context).colorScheme;
    final p = _c.posicao!;
    final prox = _c.proxima;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const _Rotulo('No telão', cor: Colors.redAccent),
                SlideDoPasso(passo: momento.passos[p.passo], momento: momento),
              ]),
            ),
            const SizedBox(width: 14),
            SizedBox(
              width: 250,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Rotulo(prox != null && prox.chave != p.chave ? 'A seguir · ${_c.momentoDe(prox).titulo}' : 'A seguir'),
                if (prox == null)
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Center(child: Text('Fim do roteiro', style: TextStyle(color: esquema.outline))),
                  )
                else
                  SlideDoPasso(passo: _c.passoDe(prox), momento: _c.momentoDe(prox)),
              ]),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (momento.passos.length > 1)
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.3,
              ),
              itemCount: momento.passos.length,
              itemBuilder: (context, i) => Opacity(
                opacity: i < p.passo ? .5 : 1,
                child: Material(
                  color: esquema.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: i == p.passo ? const BorderSide(color: Colors.redAccent, width: 2) : BorderSide.none,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _acao(() => _c.irPara(PosicaoRoteiro.de(momento, i))),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SlideDoPasso(passo: momento.passos[i], momento: momento),
                          const SizedBox(height: 4),
                          Text('${i + 1} · ${momento.passos[i].rotulo}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: esquema.outline)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        else if (momento.linhas.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: [for (final l in momento.linhas) Chip(label: Text(l))]),
      ],
    );
  }

  Widget _louvor(BuildContext context, Momento momento) {
    final esquema = Theme.of(context).colorScheme;
    final culto = _c.culto;
    final musicas = culto?.musicas ?? const <Musica>[];
    final escalados = [
      for (final e in (culto?.louvor ?? const <String, List<String>>{}).entries)
        if (e.value.isNotEmpty) (funcao: e.key, nomes: e.value.join(', ')),
    ];
    final rotulo = Theme.of(context).textTheme.labelLarge?.copyWith(color: esquema.outline);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Cartao(children: [
                  Text('MÚSICAS', style: rotulo),
                  if (musicas.isEmpty) Text('Ainda não escolhidas.', style: TextStyle(color: esquema.outline)),
                  for (var i = 0; i < musicas.length; i++)
                    Row(children: [
                      SizedBox(width: 28, child: Text('${i + 1}', style: TextStyle(color: esquema.outline))),
                      Expanded(child: Text(musicas[i].titulo, style: const TextStyle(fontSize: 18))),
                      if (musicas[i].tom.isNotEmpty)
                        Chip(label: Text(musicas[i].tom), visualDensity: VisualDensity.compact),
                    ]),
                ]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _Cartao(children: [
                  Text('LOUVOR', style: rotulo),
                  for (final e in escalados)
                    Text.rich(TextSpan(children: [
                      TextSpan(text: '${e.funcao}: ', style: TextStyle(color: esquema.outline)),
                      TextSpan(text: e.nomes),
                    ])),
                ]),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('No telão: tela vazia. A letra fica com o operador do Holyrics.', style: TextStyle(color: esquema.outline)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final frase in const ['Encerrar o louvor', 'Mais uma música', 'Pastor, pode se dirigir ao palco'])
            ActionChip(avatar: const Icon(Icons.send_outlined, size: 18), label: Text(frase), onPressed: () => _palco(frase)),
        ]),
      ],
    );
  }

  Widget _palavra(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final settings = _scope.settings;
    final inicio = _c.inicioDe(_c.momentoAtual!) ?? DateTime.now();
    final previsto = Duration(minutes: settings.minutosPregacao);
    final resta = previsto - DateTime.now().difference(inicio);
    final rotulo = Theme.of(context).textTheme.labelLarge?.copyWith(color: esquema.outline);
    return _Cartao(children: [
      const SizedBox(height: 8),
      FittedBox(
        child: Text(
          '${resta.isNegative ? '+' : ''}${_mmss(resta.abs())}',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 120,
            fontWeight: FontWeight.w500,
            color: resta.isNegative ? Colors.redAccent : null,
          ),
        ),
      ),
      Text(
        resta.isNegative
            ? 'passou do tempo previsto'
            : 'restam da pregação · termina por volta das ${_hm(inicio.add(previsto))}',
        textAlign: TextAlign.center,
        style: TextStyle(color: esquema.outline, fontSize: 16),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton.outlined(
            tooltip: 'Menos 5 minutos',
            onPressed: previsto.inMinutes > 5 ? () => settings.atualizarMinutosPregacao(previsto.inMinutes - 5) : null,
            icon: const Icon(Icons.remove),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('Previsto: ${previsto.inMinutes} min'),
          ),
          IconButton.outlined(
            tooltip: 'Mais 5 minutos',
            onPressed: () => settings.atualizarMinutosPregacao(previsto.inMinutes + 5),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text('AVISAR O PALCO', textAlign: TextAlign.center, style: rotulo),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final frase in const ['Faltam 10 minutos', 'Faltam 5 minutos', 'Favor encerrar a ministração'])
            ActionChip(avatar: const Icon(Icons.send_outlined, size: 18), label: Text(frase), onPressed: () => _palco(frase)),
          ActionChip(
            avatar: const Icon(Icons.timer_outlined, size: 18),
            label: const Text('Contagem de 5 min no palco'),
            onPressed: () => _acao(() => _scope.client.contagemPalco(5), sucesso: 'Contagem no palco iniciada'),
          ),
        ],
      ),
    ]);
  }

  // ---------- Palavra com texto: leitura na TV do palco e versículos no telão ----------

  final _chavesTrechos = <int, GlobalKey>{};
  int? _trechoVisivel;

  Widget _leitura(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final palavra = _c.palavra!;
    final atual = _c.trecho;
    // O trecho que está na TV do palco fica sempre à vista.
    if (atual != _trechoVisivel) {
      _trechoVisivel = atual;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final alvo = _chavesTrechos[atual]?.currentContext;
        if (alvo != null && alvo.mounted) {
          Scrollable.ensureVisible(alvo, alignment: .15, duration: const Duration(milliseconds: 250));
        }
      });
    }
    final topicos = palavra.topicos;
    final topicoAtual = atual == null ? null : palavra.trechos[atual].topico;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('“${palavra.titulo}” · ${palavra.trechos.length} trechos', style: TextStyle(color: esquema.outline)),
        if (topicos.isNotEmpty) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final t in topicos)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(t.$1),
                      selected: t.$1 == topicoAtual,
                      onSelected: (_) => _acao(() => _c.irParaTrecho(t.$2)),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (_c.ritmo case final r?) ...[
          const SizedBox(height: 10),
          _RitmoDaPregacao(ritmo: r),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemCount: palavra.trechos.length,
            itemBuilder: (context, i) => _trechoDaLeitura(context, palavra.trechos[i], i, atual),
          ),
        ),
      ],
    );
  }

  Widget _trechoDaLeitura(BuildContext context, TrechoAnalisado t, int i, int? atual) {
    final esquema = Theme.of(context).colorScheme;
    final noPalco = i == atual;
    final lido = atual != null && i < atual;
    final proximo = (atual ?? -1) + 1 == i;
    final partes = <InlineSpan>[];
    var pos = 0;
    for (final r in t.referencias) {
      if (r.inicio < pos || r.fim > t.texto.length) continue;
      partes.add(TextSpan(text: t.texto.substring(pos, r.inicio)));
      partes.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _BotaoVersiculo(
          texto: r.original,
          noTelao: _c.versiculo == r.ref!.abreviada,
          onTap: () => _acao(() => _c.projetarVersiculo(r.ref!), sucesso: 'No telão: ${r.ref!.nome}'),
        ),
      ));
      pos = r.fim;
    }
    partes.add(TextSpan(text: t.texto.substring(pos)));
    return Padding(
      key: _chavesTrechos.putIfAbsent(i, GlobalKey.new),
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: lido ? .45 : 1,
        child: Material(
          color: noPalco ? const Color(0xFF18261D) : esquema.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: noPalco
                ? BorderSide(color: Colors.greenAccent.shade400, width: 2)
                : proximo
                    ? BorderSide(color: esquema.outlineVariant)
                    : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _acao(() => _c.irParaTrecho(i)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 34,
                    child: Text('${t.numero}', style: TextStyle(color: noPalco ? Colors.greenAccent : esquema.outline)),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (noPalco)
                          const Text('NA TV DO PALCO',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.greenAccent, letterSpacing: .8)),
                        Text.rich(TextSpan(children: partes), style: const TextStyle(fontSize: 18, height: 1.5)),
                        if (t.destaques.isNotEmpty || t.imagens.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final d in t.destaques)
                                _BotaoDestaque(
                                  frase: d,
                                  noTelao: _c.destaque == d,
                                  onTap: () => _acao(() => _c.projetarDestaque(d), sucesso: 'Frase no telão'),
                                ),
                              for (final marca in t.imagens)
                                if (_c.palavra!.imagem(marca) case final imagem?)
                                  _BotaoImagem(
                                    imagem: imagem,
                                    miniatura: _miniaturaImagem(imagem, largura: 64, altura: 40),
                                    noTelao: _c.imagem == imagem.id,
                                    onTap: () => _acao(() => _c.projetarImagem(imagem), sucesso: 'Imagem no telão: ${imagem.legenda}'),
                                  ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Miniatura de uma imagem da Palavra (baixada do servidor com o login; sem conexão, um ícone).
  Widget _miniaturaImagem(ImagemPalavra imagem, {required double largura, required double altura}) {
    final api = _c.scope.api;
    final reserva = SizedBox(width: largura, height: altura, child: const Icon(Icons.image_outlined, color: Colors.white54));
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.network(
        '${api.base}/api/palavras/${Uri.encodeComponent(_c.palavra!.id)}/imagens/${Uri.encodeComponent(imagem.miniatura)}',
        headers: api.autorizacao,
        width: largura,
        height: altura,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => reserva,
      ),
    );
  }

  Widget _comandoLeitura(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final palavra = _c.palavra!;
    final atual = _c.trecho;
    final seguinte = atual == null ? 0 : atual + 1;
    final fim = seguinte >= palavra.trechos.length;
    final versiculo = _c.versiculo == null ? null : lerReferencia(_c.versiculo!);
    final destaque = _c.destaque;
    final imagemNoTelao = _c.imagem == null ? null : palavra.imagens.where((i) => i.id == _c.imagem).firstOrNull;
    final prox = _c.proxima;
    final subtitulo = fim
        ? 'Fim do texto'
        : [
            'Trecho ${palavra.trechos[seguinte].numero}',
            if (palavra.trechos[seguinte].referencias.isNotEmpty)
              'com ${palavra.trechos[seguinte].referencias.map((r) => r.ref!.abreviada).join(', ')}',
          ].join(' · ');
    return Material(
      color: esquema.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(builder: (context, espaco) {
          // Com a faixa da equipe aberta sobra menos altura: quem cede é a prévia, nunca os botões.
          final previa = (espaco.maxHeight - 400).clamp(0.0, 150.0);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (previa >= 40) const _Rotulo('TV do palco · você lê', cor: Colors.greenAccent),
              if (previa >= 40) Container(
                height: previa,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
                child: atual == null
                    ? const Center(child: Text('Toque em Começar a leitura', style: TextStyle(color: Colors.white38)))
                    : Text(palavra.trechos[atual].texto,
                        maxLines: 7, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4)),
              ),
              const SizedBox(height: 12),
              const _Rotulo('Telão · a igreja vê', cor: Colors.redAccent),
              if (imagemNoTelao != null)
                Container(
                  height: 60,
                  decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    children: [
                      _miniaturaImagem(imagemNoTelao, largura: 76, altura: 48),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          imagemNoTelao.legendaNoTelao ? '${imagemNoTelao.legenda} · com legenda' : imagemNoTelao.legenda,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFFFD27A), fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                )
              else
              Container(
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  destaque != null ? slideDestaque(destaque) : versiculo?.nome ?? 'Tela preta',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: versiculo == null && destaque == null
                      ? const TextStyle(color: Colors.white24)
                      : const TextStyle(color: Color(0xFFFFD27A), fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 112,
                child: FilledButton(
                  onPressed: fim ? null : () => _acao(_c.proximoTrecho),
                  style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.skip_next, size: 44),
                      Text(atual == null ? 'Começar a leitura' : 'Próximo trecho',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                      Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _BotaoQuadrado(icone: Icons.skip_previous, label: 'Trecho anterior', onPressed: () => _acao(_c.trechoAnterior))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _BotaoQuadrado(
                      icone: Icons.square,
                      label: 'Tirar do telão',
                      onPressed: () => _acao(_c.tirarVersiculo),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: prox == null ? null : _avancar,
                  icon: const Icon(Icons.skip_next),
                  label: Text(prox == null ? 'Fim do roteiro' : 'Próximo momento: ${_c.momentoDe(prox).titulo}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
        );
        }),
      ),
    );
  }

  Widget _comando(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final status = _scope.status;
    final atual = _c.posicao!;
    final prox = _c.proxima;
    final horaDoCulto = _c.momentoDe(atual).tipo == TipoMomento.contagem && _c.horaDoCulto;
    final rotuloProx = prox == null ? 'Fim do roteiro' : rotuloDoProximo(_c.momentoDe(prox).titulo, _c.passoDe(prox).rotulo,
        mudaDeMomento: prox.chave != atual.chave);
    final rotulo = Theme.of(context).textTheme.labelLarge?.copyWith(color: esquema.outline);

    return Material(
      color: esquema.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 150,
              child: FilledButton(
                onPressed: prox == null ? null : _avancar,
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  backgroundColor: horaDoCulto ? Colors.amber : null,
                  foregroundColor: horaDoCulto ? Colors.black : null,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.skip_next, size: 56),
                    Text(horaDoCulto ? 'Hora do culto · Avançar' : 'Avançar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    Text(rotuloProx, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _BotaoQuadrado(icone: Icons.skip_previous, label: 'Voltar', onPressed: () => _acao(_c.voltar))),
                const SizedBox(width: 10),
                Expanded(
                  child: _BotaoQuadrado(
                    icone: Icons.crop_square,
                    label: 'Vazia',
                    ativo: status.telaVazia,
                    onPressed: () => _alternarTela(preta: false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _BotaoQuadrado(
                    icone: Icons.square,
                    label: 'Preta',
                    ativo: status.telaPreta,
                    onPressed: () => _alternarTela(preta: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: () => _acao(() async {
                  await _scope.client.encerrar();
                  await status.atualizar();
                }, sucesso: 'Projeção encerrada'),
                icon: const Icon(Icons.stop, color: Colors.redAccent),
                label: const Text('Parar projeção'),
              ),
            ),
            const SizedBox(height: 16),
            Text('CHEGOU AGORA', style: rotulo),
            const SizedBox(height: 8),
            Expanded(child: _ChegouAgora(scope: _scope, acao: _acao)),
          ],
        ),
      ),
    );
  }
}

/// Prévia de um passo como ele aparece no telão (sem as marcações do Holyrics).
class SlideDoPasso extends StatelessWidget {
  const SlideDoPasso({super.key, required this.passo, required this.momento});

  final Passo passo;
  final Momento momento;

  @override
  Widget build(BuildContext context) {
    const branco = TextStyle(color: Colors.white, fontSize: 20, height: 1.3);
    const titulo = TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold, height: 1.15);
    Widget icone(IconData i, String texto) => Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 56, color: Colors.white70),
          const SizedBox(height: 8),
          Text(texto, textAlign: TextAlign.center, style: branco.copyWith(color: Colors.white70)),
        ]);

    final Widget conteudo = switch (passo.acao) {
      AcaoPasso.texto => () {
          final linhas = textoSemMarcacao(passo.valor).split('\n');
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Text(linhas.first, textAlign: TextAlign.center, style: titulo),
            if (linhas.length > 1) ...[
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Text(linhas.skip(1).join('\n'), textAlign: TextAlign.center, style: branco),
              ),
            ],
          ]);
        }(),
      AcaoPasso.imagem => icone(Icons.image_outlined, passo.valor),
      AcaoPasso.contagem => Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('O culto começa em', style: branco),
          Text(passo.valor, style: titulo.copyWith(fontSize: 56)),
        ]),
      AcaoPasso.boasVindas => Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Sejam bem-vindos!', style: titulo),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(momento.linhas.join(' · '), textAlign: TextAlign.center, style: branco),
          ),
        ]),
      AcaoPasso.telaVazia => icone(Icons.crop_square, 'Tela vazia'),
      AcaoPasso.telaPreta => Text('Tela preta', style: branco.copyWith(color: Colors.white24)),
      AcaoPasso.qrOracao || AcaoPasso.qrMensagens || AcaoPasso.qrPix || AcaoPasso.qrVisitante =>
        icone(Icons.qr_code_2, passo.rotulo),
    };

    // QR: a imagem real do telão (com a arte do /admin), quando o servidor a entrega.
    final qr = switch (passo.acao) {
      AcaoPasso.qrOracao => 'oracao',
      AcaoPasso.qrMensagens => 'mensagens',
      AcaoPasso.qrPix => 'pix',
      AcaoPasso.qrVisitante => 'visitante',
      _ => null,
    };
    final api = qr == null ? null : AppScope.maybeOf(context)?.api;
    if (api != null) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: FutureBuilder<Uint8List?>(
          future: api.qrProjetado(qr!),
          builder: (context, s) => s.data == null
              ? _moldura(passo, conteudo)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true, semanticLabel: passo.rotulo,
                      errorBuilder: (_, __, ___) => _moldura(passo, conteudo)),
                ),
        ),
      );
    }
    return _moldura(passo, conteudo);
  }

  Widget _moldura(Passo passo, Widget conteudo) {

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          gradient: passo.acao == AcaoPasso.telaPreta
              ? null
              : const RadialGradient(colors: [Color(0xFF1D2340), Colors.black], radius: .9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white12),
        ),
        padding: const EdgeInsets.all(14),
        alignment: Alignment.center,
        child: FittedBox(fit: BoxFit.scaleDown, child: conteudo),
      ),
    );
  }
}

/// "Tópico 2 de 4 · 03:10 de 10 min" e se a pregação está adiantada ou atrasada (só no tablet).
class _RitmoDaPregacao extends StatelessWidget {
  const _RitmoDaPregacao({required this.ritmo});

  final ({int indice, int total, Duration noTopico, int? minutos, int? desvio}) ritmo;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final d = ritmo.desvio;
    final (texto, cor) = switch (d) {
      null => (null, esquema.outline),
      0 => ('no tempo', Colors.greenAccent),
      > 0 => ('$d min atrasado', Colors.orangeAccent),
      _ => ('${-d} min adiantado', Colors.lightBlueAccent),
    };
    return Row(
      children: [
        Icon(Icons.schedule, size: 18, color: esquema.outline),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            'Tópico ${ritmo.indice + 1} de ${ritmo.total} · ${_mmss(ritmo.noTopico)}'
            '${ritmo.minutos == null ? '' : ' de ${ritmo.minutos} min'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15),
          ),
        ),
        if (texto != null) ...[
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: cor.withAlpha(40), borderRadius: BorderRadius.circular(99)),
            child: Text(texto, style: TextStyle(color: cor, fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ],
      ],
    );
  }
}

/// Imagem marcada no trecho: um toque projeta no telão.
class _BotaoImagem extends StatelessWidget {
  const _BotaoImagem({required this.imagem, required this.miniatura, required this.noTelao, required this.onTap});

  final ImagemPalavra imagem;
  final Widget miniatura;
  final bool noTelao;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final frente = noTelao ? Colors.white : const Color(0xFFCFE2F7);
    return Semantics(
      button: true,
      label: 'Projetar a imagem ${imagem.legenda}',
      child: Material(
        color: noTelao ? Colors.red.shade600 : const Color(0xFF1D2A3A),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  miniatura,
                  const SizedBox(width: 8),
                  Icon(Icons.image, size: 18, color: frente),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(imagem.legenda,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: frente, fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  if (noTelao) Text('  NO TELÃO', style: TextStyle(color: frente, fontWeight: FontWeight.bold, fontSize: 10)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Frase marcada no trecho: um toque projeta no telão, entre aspas.
class _BotaoDestaque extends StatelessWidget {
  const _BotaoDestaque({required this.frase, required this.noTelao, required this.onTap});

  final String frase;
  final bool noTelao;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final frente = noTelao ? Colors.white : const Color(0xFFE6DBFF);
    return Material(
      color: noTelao ? Colors.red.shade600 : const Color(0xFF3B2F5C),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.format_quote, size: 18, color: frente),
              const SizedBox(width: 6),
              Flexible(
                child: Text(frase, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: frente, fontSize: 14)),
              ),
              if (noTelao) Text('  NO TELÃO', style: TextStyle(color: frente, fontWeight: FontWeight.bold, fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Versículo citado no meio do texto: um toque projeta no telão.
class _BotaoVersiculo extends StatelessWidget {
  const _BotaoVersiculo({required this.texto, required this.noTelao, required this.onTap});

  final String texto;
  final bool noTelao;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final frente = noTelao ? Colors.white : const Color(0xFF1B1400);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: noTelao ? Colors.red.shade600 : const Color(0xFFFFD27A),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.menu_book, size: 16, color: frente),
                const SizedBox(width: 4),
                Text(texto, style: TextStyle(color: frente, fontWeight: FontWeight.bold, fontSize: 15)),
                if (noTelao)
                  Text('  NO TELÃO', style: TextStyle(color: frente, fontWeight: FontWeight.bold, fontSize: 10)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pedidos e visitantes que chegaram e ainda pedem ação, sem sair do Modo Culto.
class _ChegouAgora extends StatelessWidget {
  const _ChegouAgora({required this.scope, required this.acao, this.soPedidos = false});

  final AppScope scope;
  final Future<bool> Function(Future<void> Function() acao, {String? sucesso}) acao;
  final bool soPedidos;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final pedidos = scope.motivos.aguardando;
    final visitantes = soPedidos ? const <Visita>[] : scope.visitas.pendentes;
    final podeAprovar = scope.motivos.online && scope.conta.pode('motivosEditar');
    if (pedidos.isEmpty && visitantes.isEmpty) {
      return Text(soPedidos ? 'Nenhum pedido aguardando.' : 'Nada novo por enquanto.', style: TextStyle(color: esquema.outline));
    }

    Widget item({required IconData icone, required Color cor, required String titulo, required String sub, required Widget botao}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: esquema.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: cor.withAlpha(46), borderRadius: BorderRadius.circular(10)),
                    child: Icon(icone, color: cor, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                        Text(sub, style: TextStyle(fontSize: 12, color: esquema.outline)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  botao,
                ],
              ),
            ),
          ),
        );

    return ListView(
      shrinkWrap: soPedidos,
      children: [
        for (final m in pedidos)
          item(
            icone: m.publico ? Icons.volunteer_activism_outlined : Icons.lock_outline,
            cor: Colors.amber,
            titulo: m.linha,
            sub: m.publico ? 'Pedido de oração' : 'Pedido particular (não vai ao telão)',
            botao: OutlinedButton(
              onPressed: podeAprovar ? () => acao(() => scope.motivos.aprovar(m), sucesso: 'Pedido aprovado') : null,
              child: const Text('Aprovar'),
            ),
          ),
        for (final v in visitantes)
          item(
            icone: Icons.waving_hand_outlined,
            cor: Colors.lightBlueAccent,
            titulo: v.nome,
            sub: 'Visitante · pode ser citado',
            botao: OutlinedButton(
              onPressed: () => acao(() => scope.visitas.projetarBoasVindas(ids: [v.id]), sucesso: 'Boas-vindas a ${v.nome} no telão'),
              child: const Text('Citar'),
            ),
          ),
      ],
    );
  }
}

class _Conferencia extends StatelessWidget {
  const _Conferencia({required this.icone, required this.ok, required this.titulo, required this.detalhe, this.acao});

  final IconData icone;
  final bool ok;
  final String titulo;
  final String detalhe;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final cor = ok ? Colors.greenAccent : Colors.amber;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: esquema.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: cor.withAlpha(38), borderRadius: BorderRadius.circular(12)),
                child: Icon(icone, color: cor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    Text(detalhe, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: esquema.outline)),
                  ],
                ),
              ),
              if (acao != null) ...[const SizedBox(width: 12), acao!],
            ],
          ),
        ),
      ),
    );
  }
}

class _Cartao extends StatelessWidget {
  const _Cartao({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        // Rola quando o conteúdo (músicas, escalados) não cabe na altura.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
            ],
          ),
        ),
      );
}

class _Rotulo extends StatelessWidget {
  const _Rotulo(this.texto, {this.cor});

  final String texto;
  final Color? cor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          if (cor != null) ...[Icon(Icons.circle, size: 10, color: cor), const SizedBox(width: 8)],
          Flexible(
            child: Text(texto.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.outline)),
          ),
        ]),
      );
}

class _BotaoQuadrado extends StatelessWidget {
  const _BotaoQuadrado({required this.icone, required this.label, required this.onPressed, this.ativo = false});

  final IconData icone;
  final String label;
  final VoidCallback onPressed;
  final bool ativo;

  @override
  Widget build(BuildContext context) {
    final estilo = ButtonStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6, horizontal: 4)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
    );
    final conteudo = Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icone, size: 30),
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
    ]);
    return SizedBox(
      height: 74,
      child: ativo
          ? FilledButton(onPressed: onPressed, style: estilo, child: conteudo)
          : OutlinedButton(onPressed: onPressed, style: estilo, child: conteudo),
    );
  }
}
