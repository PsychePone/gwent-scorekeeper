import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/engine.dart';
import 'package:gwent_counter/net.dart';
import 'package:gwent_counter/prefs.dart';
import 'package:gwent_counter/ui/card_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('host', () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    await CardIcons.init();
    await CardFont.init();
    final h = RoomHost(const Profile('host-1234', 'Piotr', 'sk', 'sk_bran', ''), MatchRules(mode: 'duel'), 'me');
    await h.start();
    File('/tmp/port').writeAsStringSync('${h.port}');
    while (h.members.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final s = h.startGame();
    s.act({'type': 'add', 'side': 0, 'row': 'melee', 'str': 4, 'ab': 'bond', 'hero': false, 'name': ''});
    s.act({'type': 'add', 'side': 0, 'row': 'siege', 'str': 8, 'ab': 'none', 'hero': false, 'name': ''});
    s.act({'type': 'weather', 'k': 'melee'});
    s.act({'type': 'weather', 'k': 'ranged'});
    s.act({'type': 'weather', 'k': 'siege'});
    s.act({'type': 'add', 'side': 0, 'row': 'ranged', 'str': 5, 'ab': 'none', 'hero': false, 'name': ''});
    await Future<void>.delayed(const Duration(seconds: 60));
  }, timeout: const Timeout(Duration(seconds: 90)));
}
