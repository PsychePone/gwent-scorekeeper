// Remembered setup choices and recently used card templates.
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

class Prefs {
  static late SharedPreferences _p;

  static Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    if (!_p.containsKey('deviceId')) {
      final r = Random.secure();
      await _p.setString('deviceId', List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join());
    }
  }

  static String get deviceId => _p.getString('deviceId')!;

  static String get nickname => _p.getString('nickname') ?? '';
  static set nickname(String v) => _p.setString('nickname', v);

  static String get faction => _p.getString('faction') ?? 'nr';
  static set faction(String v) => _p.setString('faction', v);

  static String get oppName => _p.getString('oppName') ?? '';
  static set oppName(String v) => _p.setString('oppName', v);

  static String get oppFaction => _p.getString('oppFaction') ?? 'nf';
  static set oppFaction(String v) => _p.setString('oppFaction', v);

  static bool get turns => _p.getBool('turns') ?? false;
  static set turns(bool v) => _p.setBool('turns', v);

  /// random | me | opp
  static String get firstStarter => _p.getString('firstStarter') ?? 'random';
  static set firstStarter(String v) => _p.setString('firstStarter', v);

  static String get nextRule => _p.getString('nextRule') ?? 'winner';
  static set nextRule(String v) => _p.setString('nextRule', v);

  static List<Map<String, dynamic>> get recents {
    try {
      return (jsonDecode(_p.getString('recents') ?? '[]') as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  static void pushRecent(Map<String, dynamic> c) {
    final key = '${c['name']}|${c['str']}|${c['ab']}|${c['hero']}';
    final list = recents.where((x) => '${x['name']}|${x['str']}|${x['ab']}|${x['hero']}' != key).toList();
    list.insert(0, {'name': c['name'], 'str': c['str'], 'ab': c['ab'], 'hero': c['hero'], 'row': c['row']});
    _p.setString('recents', jsonEncode(list.take(12).toList()));
  }
}
