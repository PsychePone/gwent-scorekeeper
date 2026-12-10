// Game engine: state model, scoring (Gwent rules from The Witcher 3 /
// the physical edition) and player actions. Pure Dart, no Flutter imports,
// so it can be unit tested and run identically on host and guest.
//
// Human-readable output is never built here. Messages are emitted as
// [Msg] lists: a translation key followed by its arguments. The UI layer
// translates them (see i18n.dart), so two devices with different system
// languages can share one game.
import 'dart:convert';
import 'dart:math';

typedef Msg = List<String>;

const rowKeys = ['melee', 'ranged', 'siege'];
const abilityKeys = ['none', 'bond', 'morale', 'horn', 'spy', 'medic', 'muster', 'agile', 'scorch'];
const factionKeys = ['nr', 'nf', 'st', 'mo', 'sk'];

/// Who starts round 2 and 3.
const nextRoundRules = ['winner', 'loser', 'alternate'];

class GCard {
  int id;
  String name;
  int str;
  String ability;
  bool hero;
  String row;

  /// Manual Tight Bond group (A/B/C). Null = group by base strength.
  String? group;

  /// Player index who played the card (spies sit on the other side).
  int owner;

  GCard({
    required this.id,
    this.name = '',
    required this.str,
    this.ability = 'none',
    this.hero = false,
    required this.row,
    this.group,
    required this.owner,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        's': str,
        'a': ability,
        'h': hero,
        'r': row,
        if (group != null) 'g': group,
        'o': owner,
      };

  factory GCard.fromJson(Map<String, dynamic> j) => GCard(
        id: j['id'] as int,
        name: (j['n'] ?? '') as String,
        str: j['s'] as int,
        ability: (j['a'] ?? 'none') as String,
        hero: (j['h'] ?? false) as bool,
        row: (j['r'] ?? 'melee') as String,
        group: j['g'] as String?,
        owner: (j['o'] ?? 0) as int,
      );
}

class GPlayer {
  String name;
  String faction;
  int gems = 2;
  bool passed = false;
  Map<String, List<GCard>> rows = {for (final r in rowKeys) r: <GCard>[]};
  Map<String, bool> horn = {for (final r in rowKeys) r: false};
  List<GCard> grave = [];

  GPlayer(this.name, this.faction);

  Map<String, dynamic> toJson() => {
        'name': name,
        'f': faction,
        'gems': gems,
        'passed': passed,
        'rows': {for (final r in rowKeys) r: rows[r]!.map((c) => c.toJson()).toList()},
        'horn': horn,
        'grave': grave.map((c) => c.toJson()).toList(),
      };

  factory GPlayer.fromJson(Map<String, dynamic> j) {
    final p = GPlayer(j['name'] as String, j['f'] as String)
      ..gems = j['gems'] as int
      ..passed = (j['passed'] ?? false) as bool;
    final rj = j['rows'] as Map<String, dynamic>;
    final hj = j['horn'] as Map<String, dynamic>;
    for (final r in rowKeys) {
      p.rows[r] = (rj[r] as List).map((e) => GCard.fromJson(e as Map<String, dynamic>)).toList();
      p.horn[r] = (hj[r] ?? false) as bool;
    }
    p.grave = (j['grave'] as List).map((e) => GCard.fromJson(e as Map<String, dynamic>)).toList();
    return p;
  }

  Iterable<GCard> get units => rowKeys.expand((r) => rows[r]!);
}

/// Match settings chosen on the setup screen.
class MatchRules {
  bool turns;
  String nextRule;
  MatchRules({this.turns = false, this.nextRule = 'winner'});
  Map<String, dynamic> toJson() => {'turns': turns, 'next': nextRule};
  factory MatchRules.fromJson(Map<String, dynamic> j) =>
      MatchRules(turns: (j['turns'] ?? false) as bool, nextRule: (j['next'] ?? 'winner') as String);
}

class CardValue {
  final GCard card;
  final int value;
  CardValue(this.card, this.value);
}

class GameState {
  List<GPlayer> p;
  Map<String, bool> weather = {for (final r in rowKeys) r: false};
  int round = 1;
  MatchRules rules;
  int turn = 0;
  int starter = 0;
  int nextId = 1;

  /// Final result, or null while the game is running.
  Msg? over;

  /// Player who must pick the starting player (Scoia'tael perk), or null.
  int? choosing;

  /// Latest event, shown as a toast. [msgSeq] changes on every new event.
  List<Msg> msg = [];
  int msgSeq = 0;

  GameState(this.p, this.rules);

  factory GameState.create(GPlayer a, GPlayer b, MatchRules rules, {int starter = 0}) {
    final s = GameState([a, b], rules)
      ..starter = starter
      ..turn = starter;
    final st = [a.faction == 'st', b.faction == 'st'];
    if (st[0] != st[1]) s.choosing = st[0] ? 0 : 1;
    return s;
  }

  Map<String, dynamic> toJson() => {
        'p': p.map((e) => e.toJson()).toList(),
        'w': weather,
        'round': round,
        'over': over,
        'rules': rules.toJson(),
        'turn': turn,
        'starter': starter,
        'choosing': choosing,
        'nextId': nextId,
        'msg': msg,
        'msgSeq': msgSeq,
      };

  factory GameState.fromJson(Map<String, dynamic> j) {
    final s = GameState(
      (j['p'] as List).map((e) => GPlayer.fromJson(e as Map<String, dynamic>)).toList(),
      MatchRules.fromJson(j['rules'] as Map<String, dynamic>),
    );
    final w = j['w'] as Map<String, dynamic>;
    for (final r in rowKeys) {
      s.weather[r] = (w[r] ?? false) as bool;
    }
    s
      ..round = j['round'] as int
      ..over = (j['over'] as List?)?.cast<String>()
      ..turn = j['turn'] as int
      ..starter = j['starter'] as int
      ..choosing = j['choosing'] as int?
      ..nextId = j['nextId'] as int
      ..msg = ((j['msg'] ?? []) as List).map((e) => (e as List).cast<String>()).toList()
      ..msgSeq = (j['msgSeq'] ?? 0) as int;
    return s;
  }

  String encode() => jsonEncode(toJson());
  static GameState decode(String s) => GameState.fromJson(jsonDecode(s) as Map<String, dynamic>);

  // ---------- Scoring ----------

  static String _bondKey(GCard c) => c.group != null ? 'g${c.group}' : 's${c.str}';

  /// Witcher 3 order: weather sets strength to 1 → Tight Bond multiplies by
  /// the number of matching cards → Morale Boost adds +1 per other morale
  /// card → Commander's Horn doubles. Heroes ignore everything.
  ///
  /// Tight Bond cards pair automatically when they share a row and base
  /// strength (identical bond cards always do), unless a manual group is set.
  List<CardValue> rowValues(int pi, String r) {
    final pl = p[pi];
    final cs = pl.rows[r]!;
    final morale = cs.where((c) => c.ability == 'morale').toList();
    return cs.map((c) {
      if (c.hero) return CardValue(c, c.str);
      var v = weather[r]! ? min(c.str, 1) : c.str;
      if (c.ability == 'bond') {
        v *= cs.where((x) => x.ability == 'bond' && !x.hero && _bondKey(x) == _bondKey(c)).length;
      }
      v += morale.where((m) => !identical(m, c)).length;
      // A horn unit (e.g. Dandelion) doubles its row but not itself.
      if (pl.horn[r]! || cs.any((x) => x.ability == 'horn' && !identical(x, c))) v *= 2;
      return CardValue(c, v);
    }).toList();
  }

  int rowSum(int pi, String r) => rowValues(pi, r).fold(0, (a, x) => a + x.value);
  int total(int pi) => rowKeys.fold(0, (a, r) => a + rowSum(pi, r));

  // ---------- Helpers ----------

  void _say(List<Msg> m) {
    msg = m;
    msgSeq++;
  }

  (int, String, GCard)? _find(int id) {
    for (var pi = 0; pi < 2; pi++) {
      for (final r in rowKeys) {
        for (final c in p[pi].rows[r]!) {
          if (c.id == id) return (pi, r, c);
        }
      }
    }
    return null;
  }

  void _burn(Iterable<(int, String, GCard)> list) {
    for (final (pi, r, c) in list.toList()) {
      p[pi].rows[r]!.remove(c);
      p[c.owner].grave.add(c);
    }
  }

  /// Scorch: destroys the strongest non-hero unit(s) on the whole board.
  Msg _scorch() {
    final all = <(int, String, GCard, int)>[
      for (var pi = 0; pi < 2; pi++)
        for (final r in rowKeys)
          for (final cv in rowValues(pi, r))
            if (!cv.card.hero) (pi, r, cv.card, cv.value),
    ];
    final m = all.fold(0, (a, x) => max(a, x.$4));
    if (m <= 0) return ['scorchNone'];
    final hit = all.where((x) => x.$4 == m).toList();
    _burn(hit.map((x) => (x.$1, x.$2, x.$3)));
    return ['scorchHit', '$m', hit.map((x) => x.$3.name).where((n) => n.isNotEmpty).join(', ')];
  }

  /// Row scorch (e.g. Villentretenmerth): only if the row totals 10 or more.
  Msg _rowScorch(int pi, String r) {
    final sum = rowSum(pi, r);
    if (sum < 10) return ['rowScorchLow', 'row.$r', p[pi].name, '$sum'];
    final units = rowValues(pi, r).where((x) => !x.card.hero).toList();
    final m = units.fold(0, (a, x) => max(a, x.value));
    if (m <= 0) return ['scorchNone'];
    _burn(units.where((x) => x.value == m).map((x) => (pi, r, x.card)));
    return ['rowScorchHit', p[pi].name, '$m'];
  }

  /// Actions that use up the player's turn in turn mode.
  static const _turnActions = {'add', 'weather', 'horn', 'scorch'};

  /// Applies action [a] performed by player [actor]. Returns an error
  /// message, or null on success. [strict] = network game: a player may
  /// only change cards they own.
  Msg? apply(Map<String, dynamic> a, int actor, {required bool strict, Random? rnd}) {
    rnd ??= Random();
    final type = a['type'] as String;
    final opp = 1 - actor;

    if (choosing != null && type != 'starter' && type != 'newGame') {
      return ['errChoosing', p[choosing!].name];
    }
    if (over != null && type != 'newGame') return over;
    if (rules.turns && _turnActions.contains(type)) {
      if (turn != actor) return ['errNotYourTurn', p[turn].name];
      if (p[actor].passed) return ['errPassed'];
    }

    bool owns(GCard c) => !strict || c.owner == actor;

    switch (type) {
      case 'starter':
        if (strict && choosing != actor) return ['errNotChooser'];
        starter = turn = a['who'] as int;
        choosing = null;
        _say([
          ['starts', p[starter].name]
        ]);
        return null;

      case 'add':
        final pi = a['pi'] as int;
        final ability = (a['ab'] ?? 'none') as String;
        if (strict && pi != actor && ability != 'spy') return ['errSpyOnly'];
        final row = a['row'] as String;
        final c = GCard(
          id: nextId++,
          name: ((a['name'] ?? '') as String).trim(),
          str: max(0, (a['str'] ?? 0) as int),
          ability: ability,
          hero: (a['hero'] ?? false) as bool,
          row: row,
          owner: strict ? actor : (ability == 'spy' ? 1 - pi : pi),
        );
        p[pi].rows[row]!.add(c);
        _say([
          ['added', c.name, '${c.str}', 'row.$row'],
          if (ability == 'scorch') _rowScorch(1 - pi, row),
        ]);

      case 'edit':
        final f = _find(a['id'] as int);
        if (f == null) return ['errNoCard'];
        final (pi, r, c) = f;
        if (!owns(c)) return ['errNotYours'];
        final toPi = (a['pi'] ?? pi) as int;
        final toRow = (a['row'] ?? r) as String;
        final ability = (a['ab'] ?? c.ability) as String;
        if (strict && toPi != actor && ability != 'spy') return ['errSpyOnly'];
        c
          ..name = ((a['name'] ?? c.name) as String).trim()
          ..str = max(0, (a['str'] ?? c.str) as int)
          ..ability = ability
          ..hero = (a['hero'] ?? c.hero) as bool;
        if (c.ability != 'bond') c.group = null;
        if (toPi != pi || toRow != r) {
          p[pi].rows[r]!.remove(c);
          c.row = toRow;
          p[toPi].rows[toRow]!.add(c);
        }
        _say([
          ['saved', c.name]
        ]);
        return null;

      case 'dup':
        final f = _find(a['id'] as int);
        if (f == null) return ['errNoCard'];
        final (pi, r, c) = f;
        if (!owns(c)) return ['errNotYours'];
        p[pi].rows[r]!.add(GCard.fromJson(c.toJson())..id = nextId++);
        _say([
          ['duplicated', c.name]
        ]);
        return null;

      case 'group':
        final f = _find(a['id'] as int);
        if (f == null) return ['errNoCard'];
        if (!owns(f.$3)) return ['errNotYours'];
        final g = a['g'] as String?;
        f.$3.group = (g == null || g.isEmpty) ? null : g;
        return null;

      case 'kill':
        final f = _find(a['id'] as int);
        if (f == null) return ['errNoCard'];
        if (!owns(f.$3)) return ['errNotYours'];
        _burn([f]);
        _say([
          ['toGrave', f.$3.name]
        ]);
        return null;

      case 'revive':
        final gp = (a['pi'] ?? actor) as int;
        if (strict && gp != actor) return ['errNotYourGrave'];
        final i = a['i'] as int;
        if (i < 0 || i >= p[gp].grave.length) return ['errNoCard'];
        final c = p[gp].grave.removeAt(i);
        p[c.ability == 'spy' ? 1 - gp : gp].rows[c.row]!.add(c);
        _say([
          ['revived', c.name]
        ]);
        return null;

      case 'weather':
        final k = a['k'] as String;
        if (k == 'clear') {
          for (final r in rowKeys) {
            weather[r] = false;
          }
          _say([
            ['wxClear']
          ]);
        } else if (k == 'storm') {
          final on = weather['ranged']! && weather['siege']!;
          weather['ranged'] = weather['siege'] = !on;
          _say([
            [on ? 'wxStormOff' : 'wxStorm']
          ]);
        } else {
          weather[k] = !weather[k]!;
          _say([
            [weather[k]! ? 'wxOn' : 'wxOff', 'wx.$k']
          ]);
        }

      case 'horn':
        final pi = strict ? actor : ((a['pi'] ?? actor) as int);
        final r = a['row'] as String;
        p[pi].horn[r] = !p[pi].horn[r]!;
        _say([
          [p[pi].horn[r]! ? 'hornOn' : 'hornOff', 'row.$r']
        ]);

      case 'scorch':
        _say([_scorch()]);

      case 'rowScorch':
        _say([_rowScorch(a['pi'] as int, a['row'] as String)]);
        return null;

      case 'pass':
        if (!rules.turns) return ['errNoTurns'];
        if (turn != actor) return ['errNotYourTurn', p[turn].name];
        p[actor].passed = true;
        if (p[opp].passed) {
          _endRound(rnd);
        } else {
          turn = opp;
          _say([
            ['passes', p[actor].name]
          ]);
        }
        return null;

      case 'endRound':
        if (strict && rules.turns) return ['errEndInTurns'];
        _endRound(rnd);
        return null;

      case 'newGame':
        final fresh = GameState.create(
          GPlayer(p[0].name, p[0].faction),
          GPlayer(p[1].name, p[1].faction),
          rules,
          starter: starter,
        );
        p = fresh.p;
        weather = fresh.weather;
        round = 1;
        over = null;
        choosing = fresh.choosing;
        turn = starter;
        _say([
          ['newGame']
        ]);
        return null;

      default:
        return ['errUnknown', type];
    }

    // Turn-consuming action: hand the turn over unless the opponent passed.
    if (rules.turns && !p[opp].passed) turn = opp;
    return null;
  }

  void _endRound(Random rnd) {
    final t = [total(0), total(1)];
    var w = t[0] > t[1] ? 0 : (t[1] > t[0] ? 1 : -1);
    var byNilfgaard = false;
    if (w < 0) {
      final nf = [p[0].faction == 'nf', p[1].faction == 'nf'];
      if (nf[0] != nf[1]) {
        w = nf[0] ? 0 : 1;
        byNilfgaard = true;
      }
    }

    final m = <Msg>[];
    if (w < 0) {
      for (final x in p) {
        x.gems--;
      }
      m.add(['roundDraw', '${t[0]}', '${t[1]}']);
    } else {
      p[1 - w].gems--;
      m.add([byNilfgaard ? 'roundWonNf' : 'roundWon', p[w].name, '${t[w]}', '${t[1 - w]}']);
      if (p[w].faction == 'nr') m.add(['nrDraw', p[w].name]);
    }

    for (var pi = 0; pi < 2; pi++) {
      final pl = p[pi];
      GCard? keep;
      if (pl.faction == 'mo') {
        final own = pl.units.where((c) => c.owner == pi).toList();
        if (own.isNotEmpty) {
          keep = own[rnd.nextInt(own.length)];
          m.add(['monstersKeep', keep.name]);
        }
      }
      for (final r in rowKeys) {
        for (final c in pl.rows[r]!) {
          if (!identical(c, keep)) p[c.owner].grave.add(c);
        }
        pl.rows[r]!.removeWhere((c) => !identical(c, keep));
        pl.horn[r] = false;
      }
      pl.passed = false;
    }
    for (final r in rowKeys) {
      weather[r] = false;
    }
    round++;

    final lost = p.where((x) => x.gems <= 0).length;
    if (lost > 0) {
      over = lost == 2 ? ['gameDraw'] : ['gameWon', p.firstWhere((x) => x.gems > 0).name];
      m.add(over!);
      _say(m);
      return;
    }

    if (round == 3) {
      for (var pi = 0; pi < 2; pi++) {
        if (p[pi].faction != 'sk') continue;
        final pool = p[pi].grave.where((c) => !c.hero).toList();
        for (var i = 0; i < 2 && pool.isNotEmpty; i++) {
          final c = pool.removeAt(rnd.nextInt(pool.length));
          p[pi].grave.remove(c);
          p[c.ability == 'spy' ? 1 - pi : pi].rows[c.row]!.add(c);
          m.add(['skelligeRevive', c.name]);
        }
      }
    }

    // Official rule: the round winner starts the next round.
    starter = switch (rules.nextRule) {
      'loser' => w < 0 ? 1 - starter : 1 - w,
      'alternate' => 1 - starter,
      _ => w < 0 ? 1 - starter : w,
    };
    turn = starter;
    if (rules.turns) m.add(['starts', p[starter].name]);
    _say(m);
  }
}
