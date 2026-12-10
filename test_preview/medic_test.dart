import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/engine.dart';
import 'package:gwent_counter/i18n.dart';
import 'package:gwent_counter/net.dart';
import 'package:gwent_counter/prefs.dart';
import 'package:gwent_counter/ui/sheets.dart';
import 'package:gwent_counter/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('medic revives', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    setPolish(false);
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    final g = GameState.create([Seat('Piotr', 'nr'), Seat('Kuba', 'nf')], MatchRules(mode: 'duel'));
    g.apply({'type': 'add', 'side': 0, 'row': 'siege', 'str': 6, 'ab': 'medic', 'hero': false, 'name': 'Old medic'}, 0, strict: false);
    g.apply({'type': 'add', 'side': 0, 'row': 'ranged', 'str': 5, 'ab': 'none', 'hero': false, 'name': 'Archer'}, 0, strict: false);
    for (final c in [...g.sides[0].rows['siege']!, ...g.sides[0].rows['ranged']!]) {
      g.apply({'type': 'kill', 'id': c.id}, 0, strict: false);
    }
    final s = GameSession.local(g);
    await tester.pumpWidget(MaterialApp(
      theme: G.theme(),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showModalBottomSheet(
                context: ctx,
                isScrollControlled: true,
                builder: (_) => AddCardPanel(session: s, side: 0, row: 'melee', submit: (a) => s.act(a, actor: 0)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('ab.medic')));
    await tester.pump();
    await tester.ensureVisible(find.text(t('add')));
    await tester.tap(find.text(t('add')));
    await tester.pumpAndSettle();
    expect(find.text(t('medicTitle')), findsOneWidget);
    // Revive the old Medic: it chains into a second pick.
    await tester.tap(find.text('Old medic'));
    await tester.pumpAndSettle();
    expect(find.text(t('medicTitle')), findsOneWidget);
    await tester.tap(find.text('Archer'));
    await tester.pumpAndSettle();
    expect(find.text(t('medicTitle')), findsNothing);
    final rows = g.sides[0].rows;
    expect(rows['siege']!.map((c) => c.name), contains('Old medic'));
    expect(rows['ranged']!.map((c) => c.name), contains('Archer'));
    expect(g.sides[0].grave, isEmpty);
  });
}
