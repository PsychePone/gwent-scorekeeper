// Remembered setup choices, recently used card templates and the running
// game (so it can be resumed after the app was closed).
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

  static String _s(String k, String d) => _p.getString(k) ?? d;

  static String get nickname => _s('nickname', '');
  static set nickname(String v) => _p.setString('nickname', v);

  static String get faction => _s('faction', 'nr');
  static set faction(String v) => _p.setString('faction', v);

  static String get oppName => _s('oppName', '');
  static set oppName(String v) => _p.setString('oppName', v);

  static String get oppFaction => _s('oppFaction', 'nf');
  static set oppFaction(String v) => _p.setString('oppFaction', v);

  /// Leader remembered per faction ("same deck, same leader").
  static String? leaderFor(String faction, {bool opp = false}) => _p.getString('${opp ? 'opp' : ''}leader_$faction');
  static void setLeader(String faction, String? id, {bool opp = false}) => id == null
      ? _p.remove('${opp ? 'opp' : ''}leader_$faction')
      : _p.setString('${opp ? 'opp' : ''}leader_$faction', id);
  static String leaderNameFor(String faction, {bool opp = false}) =>
      _s('${opp ? 'opp' : ''}leaderName_$faction', '');
  static void setLeaderName(String faction, String v, {bool opp = false}) =>
      _p.setString('${opp ? 'opp' : ''}leaderName_$faction', v);

  /// Animated table effects (weather, gems).
  static bool get fx => _p.getBool('fx') ?? true;
  static set fx(bool v) => _p.setBool('fx', v);
  static bool get turns => _p.getBool('turns') ?? false;
  static set turns(bool v) => _p.setBool('turns', v);

  /// Mode for "Create game" (duel, tournament, team, ffa).
  static String get netMode => _s('netMode', 'duel');
  static set netMode(String v) => _p.setString('netMode', v);

  /// Mode for one-device play (duel, tournament, solo).
  static String get localMode => _s('localMode', 'duel');
  static set localMode(String v) => _p.setString('localMode', v);

  static bool get soloLeaders => _p.getBool('soloLeaders') ?? false;
  static set soloLeaders(bool v) => _p.setBool('soloLeaders', v);

  /// random | me | opp
  static String get firstStarter => _s('firstStarter', 'random');
  static set firstStarter(String v) => _p.setString('firstStarter', v);

  static String get nextRule => _s('nextRule', 'winner');
  static set nextRule(String v) => _p.setString('nextRule', v);

  static List<Map<String, dynamic>> get recents {
    try {
      return (jsonDecode(_s('recents', '[]')) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  static void pushRecent(Map<String, dynamic> c) {
    String key(Map<String, dynamic> x) => '${x['name']}|${x['str']}|${x['ab']}|${x['hero']}|${x['extra']}';
    final list = recents.where((x) => key(x) != key(c)).toList()
      ..insert(0, {'name': c['name'], 'str': c['str'], 'ab': c['ab'], 'hero': c['hero'], 'row': c['row'], if (c['extra'] != null) 'extra': c['extra']});
    _p.setString('recents', jsonEncode(list.take(12).toList()));
  }

  /// The running game: {kind: local|host|guest, ...}.
  static Map<String, dynamic>? get resume {
    try {
      final s = _p.getString('resume');
      return s == null ? null : jsonDecode(s) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static void saveResume(Map<String, dynamic> j) => _p.setString('resume', jsonEncode(j));
  static void clearResume() => _p.remove('resume');
}
