import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/ui/fx.dart';
import 'package:gwent_counter/ui/theme.dart';

void main() {
  testWidgets('weather frames', (tester) async {
    tester.view.physicalSize = const Size(412 * 2.0, 300 * 2.0);
    tester.view.devicePixelRatio = 2.0;
    Widget lane(String r, int seed) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: SizedBox(
            height: 88,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: DecoratedBox(
                decoration: Wood.lane(),
                child: Stack(children: [const Positioned.fill(child: Recess()), Positioned.fill(child: WeatherFx(row: r))]),
              ),
            ),
          ),
        );
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: DecoratedBox(
          decoration: Wood.table,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(children: [lane('melee', 1), lane('ranged', 2), lane('siege', 3)]),
          ),
        ),
      ),
    ));
    await tester.runAsync(() async {
      final ctx = find.byType(Scaffold).evaluate().first;
      for (final f in ['table', 'lane']) {
        await precacheImage(AssetImage('assets/textures/$f.webp'), ctx);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 40));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('anim/f${i.toString().padLeft(2, '0')}.png'));
    }
    stdout.writeln('done');
  });
}
