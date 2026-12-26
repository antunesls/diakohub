import 'dart:io';

import 'package:diako_core/diako_core.dart';
import 'package:diako_news/app_scope.dart';
import 'package:diako_news/ui/home_page.dart';
import 'package:diako_news/ui/modo_culto_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apoio/app_falso.dart';

/// Conversa da equipe com o pastor no tamanho do tablet A9+ deitado, já com as barras do Android.
void main() {
  late Directory pasta;
  setUp(() async => pasta = await Directory.systemTemp.createTemp('diako_conversa'));
  tearDown(() async {
    try {
      await pasta.delete(recursive: true);
    } on FileSystemException {
      // No Windows o cache em arquivo às vezes ainda está aberto; é pasta temporária.
    }
  });

  late AppScope app;
  Future<ServidorFalso> abrir(WidgetTester tester, Widget home, {Palavra? palavra, void Function(ServidorFalso)? antes}) async {
    tester.view.physicalSize = const Size(1920, 1200);
    tester.view.devicePixelRatio = 1.5;
    tester.view.padding = const FakeViewPadding(top: 36, bottom: 72);
    tester.view.viewPadding = const FakeViewPadding(top: 36, bottom: 72);
    addTearDown(tester.view.reset);
    final s = ServidorFalso(DateTime.now())..palavra = palavra;
    antes?.call(s);
    app = (await tester.runAsync(() => montarApp(s, pasta, home)))!;
    await tester.pumpWidget(app);
    await tester.pump(const Duration(seconds: 1));
    return s;
  }

  Future<void> tocar(WidgetTester tester, Finder alvo) async {
    await tester.tap(alvo);
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('faixa no Modo Culto: chega, e Visto passa para a próxima', (tester) async {
    final s = await abrir(tester, const ModoCultoPage(), antes: (s) => s
      ..equipeEscreve('a', 'Faltam 10 minutos')
      ..equipeEscreve('b', 'Há um visitante para citar'));
    expect(tester.takeException(), isNull);
    expect(s.conversa.every((m) => m['entregueEm'] != null), isTrue, reason: 'a equipe precisa saber que chegou');
    expect(find.text('Faltam 10 minutos'), findsOneWidget);
    expect(find.textContaining('mais 1 na fila'), findsOneWidget);
    await tocar(tester, find.text('Visto'));
    expect(s.conversa.first['vistaEm'], isNotNull);
    expect(find.text('Faltam 10 minutos'), findsNothing);
    expect(find.text('Há um visitante para citar'), findsOneWidget);
  });

  testWidgets('responder envia o texto e tira a mensagem do destaque', (tester) async {
    final s = await abrir(tester, const ModoCultoPage(), antes: (s) => s.equipeEscreve('a', 'Faltam 5 minutos'));
    await tocar(tester, find.text('Mais 5 minutos'));
    expect(s.conversa.last['texto'], 'Mais 5 minutos');
    expect(s.conversa.last['doTablet'], isTrue);
    expect(s.conversa.first['vistaEm'], isNotNull);
    expect(find.text('Faltam 5 minutos'), findsNothing);
  });

  testWidgets('a faixa não estoura a tela da Palavra nem tapa o Próximo trecho', (tester) async {
    final s = await abrir(tester, const ModoCultoPage(),
        palavra: Palavra(id: 'p', titulo: 'A videira', autorId: 'x', data: diaIso(DateTime.now()), pronta: true,
            texto: 'Primeiro trecho com João 15.5.\n\nSegundo trecho.\n\nTerceiro trecho.'));
    await tocar(tester, find.text('Começar o culto agora'));
    final palavra = find.text(TipoMomento.palavra.titulo);
    await tester.ensureVisible(palavra.first);
    await tocar(tester, palavra.first);
    await tocar(tester, find.text('Começar a leitura'));
    s.equipeEscreve('a', 'Uma mensagem comprida da equipe para ocupar as duas linhas da faixa no alto da tela do tablet');
    await tester.runAsync(app.conversa.sincronizar);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    final faixa = tester.getRect(find.text('Visto'));
    final botao = tester.getRect(find.text('Próximo trecho'));
    expect(botao.top, greaterThan(faixa.bottom));
    await tocar(tester, find.text('Próximo trecho'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('urgente cobre a tela, passa à frente e some mesmo sem conexão', (tester) async {
    final s = await abrir(tester, const HomePage(), antes: (s) => s
      ..equipeEscreve('a', 'Mensagem comum')
      ..equipeEscreve('b', 'Emergência no estacionamento', urgente: true));
    expect(tester.takeException(), isNull);
    expect(find.text('Emergência no estacionamento'), findsOneWidget);
    expect(find.text('Mensagem comum'), findsNothing);
    s.conversaForaDoAr = true;
    await tocar(tester, find.text('Visto'));
    expect(find.text('Emergência no estacionamento'), findsNothing);
    expect(find.text('Mensagem comum'), findsOneWidget);
    // Voltou a conexão: a equipe fica sabendo.
    s.conversaForaDoAr = false;
    await tester.runAsync(app.conversa.sincronizar);
    expect(s.conversa[1]['vistaEm'], isNotNull);
  });

  testWidgets('resposta que falha mantém a mensagem na tela', (tester) async {
    final s = await abrir(tester, const ModoCultoPage(), antes: (s) => s.equipeEscreve('a', 'Faltam 5 minutos'));
    s.conversaForaDoAr = true;
    await tocar(tester, find.text('Ok'));
    expect(find.text('Faltam 5 minutos'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a gaveta abre pelo botão e envia texto livre', (tester) async {
    final s = await abrir(tester, const ModoCultoPage());
    await tocar(tester, find.text('Equipe'));
    expect(find.text('Conversa com a equipe'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Tragam água, por favor');
    await tocar(tester, find.byTooltip('Enviar'));
    expect(s.conversa.single['texto'], 'Tragam água, por favor');
    expect(tester.takeException(), isNull);
    await tocar(tester, find.byTooltip('Fechar a conversa'));
    expect(find.text('Conversa com a equipe'), findsNothing);
  });
}
