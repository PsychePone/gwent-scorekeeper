import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/engine.dart';
import 'package:gwent_counter/i18n.dart';
import 'package:gwent_counter/net.dart';
import 'package:gwent_counter/prefs.dart';
import 'package:gwent_counter/ui/card_icons.dart';
import 'package:gwent_counter/ui/game.dart';
import 'package:gwent_counter/ui/sheets.dart';
import 'package:gwent_counter/ui/setup.dart';
import 'package:gwent_counter/ui/menu.dart';
import 'package:gwent_counter/ui/fx.dart';
import 'package:gwent_counter/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer)));
  }
  await l.load();
}

GameState demo() {
  final s = GameState.create(
    [Seat('Piotr', 'sk', leader: 'sk_bran'), Seat('Kuba', 'nf', leader: 'nf_invader')],
    MatchRules(mode: 'duel'),
  );
  void add(int seat, String row, int str, {String ab = 'none', bool hero = false, String name = ''}) =>
      s.apply({'type': 'add', 'side': seat, 'row': row, 'str': str, 'ab': ab, 'hero': hero, 'name': name}, seat, strict: false);
  add(0, 'melee', 4, ab: 'bond');
  add(0, 'melee', 4, ab: 'bond');
  add(0, 'melee', 4, ab: 'berserker', name: 'Berserker');
  add(0, 'ranged', 6, name: 'Ermion', hero: true);
  add(0, 'siege', 8);
  add(1, 'melee', 10, hero: true, name: 'Letho');
  add(1, 'ranged', 5, ab: 'morale');
  add(1, 'ranged', 5);
  add(1, 'siege', 6, ab: 'spy');
  add(1, 'siege', 3, ab: 'medic');
  add(0, 'siege', 5, ab: 'scorch');
  add(0, 'ranged', 3, ab: 'muster');
  add(1, 'melee', 2, ab: 'agile');
  s.apply({'type': 'weather', 'k': 'melee'}, 0, strict: false);
  s.apply({'type': 'weather', 'k': 'ranged'}, 1, strict: false);
  s.apply({'type': 'weather', 'k': 'siege'}, 0, strict: false);
  s.apply({'type': 'horn', 'side': 0, 'row': 'siege'}, 0, strict: false);
  s.msg = [];
  return s;
}

void main() {
  const fonts = '/opt/flutter/bin/cache/artifacts/material_fonts';
  setUpAll(() async {
    setPolish(true);
    SharedPreferences.setMockInitialValues({'recents': '[{"name":"","str":4,"ab":"bond","hero":false,"row":"melee"},{"name":"Catapult","str":8,"ab":"bond","hero":false,"row":"siege"}]'});
    await Prefs.init();
    await CardIcons.init();
    await CardFont.init();
    await RowEngraving.prewarm();
    stdout.writeln('FONT ${CardFont.family} ${CardFont.path}');
    stdout.writeln('ICONS ${CardIcons.all.length} ${CardIcons.all.keys.toList()}');
    await loadFont('Roboto', ['$fonts/Roboto-Regular.ttf', '$fonts/Roboto-Medium.ttf', '$fonts/Roboto-Bold.ttf']);
    await loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    // Text styles without a family fall back to the test font (Ahem); map it to Roboto.
    await loadFont('Ahem', ['$fonts/Roboto-Regular.ttf', '$fonts/Roboto-Medium.ttf', '$fonts/Roboto-Bold.ttf']);
    await loadFont('serif', ['/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf']);
  });

  Future<void> shot(WidgetTester tester, Widget child, String name, {double h = 915}) async {
    tester.view.physicalSize = Size(412 * 2.0, h * 2.0);
    tester.view.devicePixelRatio = 2.0;
    final base = G.theme();
    // Explicit styles without a family use the test font; give them Roboto.
    const r = TextStyle(fontFamily: 'Roboto');
    final theme = base.copyWith(
      chipTheme: base.chipTheme.copyWith(labelStyle: base.chipTheme.labelStyle!.merge(r)),
      filledButtonTheme: FilledButtonThemeData(style: base.filledButtonTheme.style!.copyWith(textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Roboto', fontSize: 16, fontWeight: FontWeight.w700)))),
    );
    await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: theme, home: child));
    await tester.runAsync(() async {
      final ctx = find.byType(MaterialApp).evaluate().first;
      for (final f in ['table', 'lane']) {
        await precacheImage(AssetImage('assets/textures/$f.webp'), ctx);
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  testWidgets('muster flow', (tester) async {
    final s = GameSession.local(demo());
    tester.view.physicalSize = const Size(412 * 2.0, 1100 * 2.0);
    tester.view.devicePixelRatio = 2.0;
    final base = G.theme();
    const r = TextStyle(fontFamily: 'Roboto');
    final theme = base.copyWith(
      chipTheme: base.chipTheme.copyWith(labelStyle: base.chipTheme.labelStyle!.merge(r)),
      filledButtonTheme: FilledButtonThemeData(style: base.filledButtonTheme.style!.copyWith(textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Roboto', fontSize: 16, fontWeight: FontWeight.w700)))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(textStyle: const TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700))),
    );
    Map<String, dynamic>? sent;
    await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: theme, home: Scaffold(body: SingleChildScrollView(child: AddCardPanel(session: s, side: 0, row: 'melee', submit: (a) => sent = a)))));
    await tester.tap(find.text(t('ab.muster')));
    await tester.pump();
    await tester.ensureVisible(find.text(t('add')));
    await tester.tap(find.text(t('add')));
    await tester.pumpAndSettle();
    final plus4 = find.descendant(of: find.byType(OutlinedButton), matching: find.text('4'));
    for (var k = 0; k < 3; k++) {
      await tester.tap(plus4.first);
      await tester.pump();
    }
    await tester.tap(find.descendant(of: find.byType(OutlinedButton), matching: find.text('5')).last);
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/6_muster_dialog.png'));
    await tester.tap(find.textContaining(t('musterAddAll', ['']).split('(').first.trim()));
    await tester.pumpAndSettle();
    stdout.writeln('SENT $sent');
  });

  testWidgets('faction', (tester) async {
    await shot(tester, Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [ProfilePicker(onChanged: () {})])), '0_faction', h: 700);
  });

  testWidgets('menu', (tester) async {
    await shot(tester, const MenuScreen(), '5_menu');
  });

  testWidgets('chooser', (tester) async {
    final d = GameState.create([Seat('Piotr', 'st'), Seat('Kuba', 'nf')], MatchRules(mode: 'duel'));
    stdout.writeln('CHOOSING ${d.choosing}');
    await shot(tester, GameScreen(session: GameSession.local(d)), '8_chooser');
  });

  testWidgets('panel big text', (tester) async {
    final s = GameSession.local(demo());
    await shot(
      tester,
      MediaQuery(
        data: const MediaQueryData(size: Size(412, 915), textScaler: TextScaler.linear(1.3), devicePixelRatio: 2),
        child: Scaffold(body: SingleChildScrollView(child: AddCardPanel(session: s, side: 0, row: 'melee', tab: 2, submit: (_) {}))),
      ),
      '9_panel_bigtext',
    );
  });

  testWidgets('board clear', (tester) async {
    final d = demo()..apply({'type': 'weather', 'k': 'clear'}, 1, strict: false);
    d.msg = [];
    await shot(tester, GameScreen(session: GameSession.local(d)), '7_board_clear');
  });

  testWidgets('board', (tester) async {
    await shot(tester, GameScreen(session: GameSession.local(demo())), '1_board');
  });

  for (final tab in [0, 1, 2]) {
    testWidgets('panel $tab', (tester) async {
      final s = GameSession.local(demo());
      await shot(
        tester,
        Scaffold(
          backgroundColor: const Color(0xFF0A0704),
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              decoration: const BoxDecoration(color: G.bg, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
              padding: const EdgeInsets.only(top: 18),
              child: AddCardPanel(session: s, side: 0, row: 'melee', tab: tab, submit: (_) {}),
            ),
          ),
        ),
        '${tab + 2}_panel_${['unit', 'special', 'weather'][tab]}',
        h: tab == 0 ? 1180 : 915,
      );
    });
  }
}
