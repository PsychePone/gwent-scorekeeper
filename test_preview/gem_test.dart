import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/ui/fx.dart';

void main() {
  testWidgets('gem big', (tester) async {
    tester.view.physicalSize = const Size(640, 220);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ColoredBox(
        color: Color(0xFF2A1F15),
        child: Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            RubyGem(lit: true, size: 180),
            SizedBox(width: 20),
            RubyGem(lit: true, size: 48),
            SizedBox(width: 20),
            RubyGem(lit: true, size: 24),
            SizedBox(width: 20),
            RubyGem(lit: false, size: 180),
          ]),
        ),
      ),
    ));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump(const Duration(seconds: 2));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/gem_big.png'));
  });
}
