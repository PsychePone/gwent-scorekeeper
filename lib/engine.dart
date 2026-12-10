// Game engine: state model, scoring (Gwent rules from The Witcher 3 /
// the physical edition) and player actions for every game mode.
// Pure Dart, no Flutter imports, so it can be unit tested and run
// identically on host and guest.
//
// Model: a SEAT is a player (name, faction, passed). A SIDE is one half of
// the table (rows, horn, graveyard, gems, points). In duel, solo and
// tournament there are 2 seats on 2 sides; in team play 4 seats share
// 2 sides (A1, B1, A2, B2 → seat i sits on side i % 2); in free-for-all
// every seat has its own side.
//
// Human-readable output is never built here. Messages are emitted as
// [Msg] lists: a translation key followed by its arguments. The UI layer
// translates them (see i18n.dart), so devices with different system
// languages can share one game.
import 'dart:convert';
import 'dart:math';

typedef Msg = List<String>;

const rowKeys = ['melee', 'ranged', 'siege'];
const abilityKeys = ['none', 'bond', 'morale', 'horn', 'spy', 'medic', 'muster', 'agile', 'scorch', 'berserker', 'mardroeme', 'summon'];
const factionKeys = ['nr', 'nf', 'st', 'mo', 'sk'];

/// Game modes. `tournament` is a duel wrapped in a best-of-3 match.
const modeKeys = ['duel', 'tournament', 'team', 'ffa', 'solo'];

/// Leader cards (The Witcher 3 set; Skellige leaders from Blood and Wine).
/// kind: weather | clear | horn | scorch | scorch10 | agile | graves |
///       remind | passive. `arg` is a row or weather key.
class LeaderDef {
  final String id;
  final String faction;
  final String name;
  final String kind;
  final String? arg;
  const LeaderDef(this.id, this.faction, this.name, this.kind, [this.arg]);
  bool get passive => kind == 'passive';
}

const leaders = <LeaderDef>[
  LeaderDef('nr_temeria', 'nr', 'Foltest: King of Temeria', 'weather', 'ranged'),
  LeaderDef('nr_lordcmd', 'nr', 'Foltest: Lord Commander of the North', 'clear'),
  LeaderDef('nr_medell', 'nr', 'Foltest: Son of Medell', 'scorch', 'ranged'),
  LeaderDef('nr_siege', 'nr', 'Foltest: The Siegemaster', 'horn', 'siege'),
  LeaderDef('nr_steel', 'nr', 'Foltest: The Steel-Forged', 'scorch10', 'siege'),
  LeaderDef('nf_emperor', 'nf', 'Emhyr var Emreis: Emperor of Nilfgaard', 'remind'),
  LeaderDef('nf_majesty', 'nf', 'Emhyr var Emreis: His Imperial Majesty', 'weather', 'siege'),
  LeaderDef('nf_invader', 'nf', 'Emhyr var Emreis: Invader of the North', 'passive'),
  LeaderDef('nf_relentless', 'nf', 'Emhyr var Emreis: The Relentless', 'remind'),
  LeaderDef('nf_whiteflame', 'nf', 'Emhyr var Emreis: The White Flame', 'passive'),
  LeaderDef('st_daisy', 'st', 'Francesca Findabair: Daisy of the Valley', 'passive'),
  LeaderDef('st_hope', 'st', 'Francesca Findabair: Hope of the Aen Seidhe', 'agile'),
  LeaderDef('st_pureblood', 'st', 'Francesca Findabair: Pureblood Elf', 'weather', 'melee'),
  LeaderDef('st_queen', 'st', 'Francesca Findabair: Queen of Dol Blathanna', 'scorch10', 'melee'),
  LeaderDef('st_beautiful', 'st', 'Francesca Findabair: The Beautiful', 'horn', 'ranged'),
  LeaderDef('mo_treacherous', 'mo', 'Eredin Bréacc Glas: The Treacherous', 'passive'),
  LeaderDef('mo_bringer', 'mo', 'Eredin: Bringer of Death', 'remind'),
  LeaderDef('mo_redriders', 'mo', 'Eredin: Commander of the Red Riders', 'weather', 'any'),
  LeaderDef('mo_destroyer', 'mo', 'Eredin: Destroyer of Worlds', 'remind'),
  LeaderDef('mo_wildhunt', 'mo', 'Eredin: King of the Wild Hunt', 'horn', 'melee'),
  LeaderDef('sk_crach', 'sk', 'Crach an Craite', 'graves'),
  LeaderDef('sk_bran', 'sk', 'King Bran', 'passive'),
  LeaderDef('custom', '', '', 'remind'),
];

LeaderDef? leaderById(String? id) {
  for (final l in leaders) {
    if (l.id == id) return l;
  }
  return null;
}

List<LeaderDef> leadersFor(String faction) => [...leaders.where((l) => l.faction == faction), leaderById('custom')!];

/// Who starts round 2 onwards in duel-style modes. The manual: the winner.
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

  /// Seat that played the card (spies sit on another side).
  int owner;

  /// Berserker: strength and ability after the Mardroeme transformation
  /// (defaults: 4 → 14 Morale Boost, 2 → 8 Tight Bond), and whether the
  /// card has transformed.
  int? toStr;
  String? toAbility;
  bool transformed = false;

  /// Summon: the side-deck card that replaces this one when it leaves the
  /// battlefield (e.g. Cow → Bovine Defense Force 8, Kambi → Hemdall 11).
  Map<String, dynamic>? summon;

  GCard({
    required this.id,
    this.name = '',
    required this.str,
    this.ability = 'none',
    this.hero = false,
    required this.row,
    this.group,
    required this.owner,
    this.toStr,
    this.toAbility,
    this.summon,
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
        if (toStr != null) 'ts': toStr,
        if (toAbility != null) 'ta': toAbility,
        if (transformed) 'tf': true,
        if (summon != null) 'sum': summon,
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
        toStr: j['ts'] as int?,
        toAbility: j['ta'] as String?,
        summon: (j['sum'] as Map?)?.cast<String, dynamic>(),
      )..transformed = (j['tf'] ?? false) as bool;

  /// Mardroeme: a berserker turns into a bear (Vildkaarl).
  bool transform() {
    if (ability != 'berserker' || hero || transformed) return false;
    final young = str <= 2;
    str = toStr ?? (young ? 8 : 14);
    ability = toAbility ?? (young ? 'bond' : 'morale');
    transformed = true;
    return true;
  }
}

class Seat {
  String name;
  String faction;
  int side;
  bool passed = false;

  /// Solo mode: the virtual opponent, driven from this device.
  bool bot;

  /// Leader card id (see [leaders]) and, for `custom`, its typed name.
  String? leader;
  String leaderName;
  bool leaderUsed = false;

  Seat(this.name, this.faction, {this.side = 0, this.bot = false, this.leader, this.leaderName = ''});

  LeaderDef? get leaderDef => leaderById(leader);

  /// Leader name for display.
  String get leaderLabel => leader == 'custom' ? leaderName : (leaderDef?.name ?? '');

  Map<String, dynamic> toJson() => {
        'name': name,
        'f': faction,
        'side': side,
        'passed': passed,
        if (bot) 'bot': true,
        if (leader != null) 'ld': leader,
        if (leaderName.isNotEmpty) 'ldn': leaderName,
        if (leaderUsed) 'ldu': true,
      };

  factory Seat.fromJson(Map<String, dynamic> j) => Seat(
        j['name'] as String,
        j['f'] as String,
        side: j['side'] as int,
        bot: (j['bot'] ?? false) as bool,
        leader: j['ld'] as String?,
        leaderName: (j['ldn'] ?? '') as String,
      )
        ..passed = (j['passed'] ?? false) as bool
        ..leaderUsed = (j['ldu'] ?? false) as bool;
}

class Side {
  Map<String, List<GCard>> rows = {for (final r in rowKeys) r: <GCard>[]};
  Map<String, bool> horn = {for (final r in rowKeys) r: false};
  Map<String, bool> mardroeme = {for (final r in rowKeys) r: false};
  List<GCard> grave = [];
  int gems = 2;

  /// Free-for-all score (opponents beaten, summed over rounds).
  int points = 0;

  Side();

  Map<String, dynamic> toJson() => {
        'rows': {for (final r in rowKeys) r: rows[r]!.map((c) => c.toJson()).toList()},
        'horn': horn,
        'mard': mardroeme,
        'grave': grave.map((c) => c.toJson()).toList(),
        'gems': gems,
        'pts': points,
      };

  factory Side.fromJson(Map<String, dynamic> j) {
    final s = Side()
      ..gems = (j['gems'] ?? 2) as int
      ..points = (j['pts'] ?? 0) as int;
    final rj = j['rows'] as Map<String, dynamic>;
    final hj = j['horn'] as Map<String, dynamic>;
    final mj = (j['mard'] ?? {}) as Map<String, dynamic>;
    for (final r in rowKeys) {
      s.rows[r] = (rj[r] as List).map((e) => GCard.fromJson(e as Map<String, dynamic>)).toList();
      s.horn[r] = (hj[r] ?? false) as bool;
      s.mardroeme[r] = (mj[r] ?? false) as bool;
    }
    s.grave = (j['grave'] as List).map((e) => GCard.fromJson(e as Map<String, dynamic>)).toList();
    return s;
  }

  Iterable<GCard> get units => rowKeys.expand((r) => rows[r]!);
}

/// Match settings chosen on the setup screen.
class MatchRules {
  String mode;
  bool turns;
  String nextRule;

  /// Solo "Leaders" variant: reveal an opponent leader when you lead.
  bool soloLeaders;

  MatchRules({this.mode = 'duel', this.turns = false, this.nextRule = 'winner', this.soloLeaders = false});

  Map<String, dynamic> toJson() => {'mode': mode, 'turns': turns, 'next': nextRule, if (soloLeaders) 'leaders': true};

  factory MatchRules.fromJson(Map<String, dynamic> j) => MatchRules(
        mode: (j['mode'] ?? 'duel') as String,
        turns: (j['turns'] ?? false) as bool,
        nextRule: (j['next'] ?? 'winner') as String,
        soloLeaders: (j['leaders'] ?? false) as bool,
      );

  /// Team, free-for-all and solo always run with enforced turns.
  bool get enforcedTurns => turns || mode == 'team' || mode == 'ffa' || mode == 'solo';
}

/// Tournament progress: best of 3 games; a faction that won is locked for
/// its player, and the winner of a game must switch faction.
class Tournament {
  List<int> wins = [0, 0];
  List<List<String>> wonWith = [[], []];
  int game = 1;

  /// Seat index of the last game's winner, -1 if none yet or a draw.
  int lastWinner = -1;

  /// Factions picked for the next game (null = not picked yet).
  List<String?> picks = [null, null];
  bool picking = false;

  Tournament();

  Map<String, dynamic> toJson() => {
        'wins': wins,
        'won': wonWith,
        'game': game,
        'last': lastWinner,
        'picks': picks,
        'picking': picking,
      };

  factory Tournament.fromJson(Map<String, dynamic> j) => Tournament()
    ..wins = (j['wins'] as List).cast<int>()
    ..wonWith = (j['won'] as List).map((e) => (e as List).cast<String>()).toList()
    ..game = j['game'] as int
    ..lastWinner = j['last'] as int
    ..picks = (j['picks'] as List).cast<String?>()
    ..picking = (j['picking'] ?? false) as bool;

  /// Factions [seat] may pick for the next game.
  List<String> allowed(int seat, String current) => factionKeys.where((f) {
        if (wonWith[seat].contains(f)) return false;
        if (seat == lastWinner && f == current) return false;
        return true;
      }).toList();
}

class CardValue {
  final GCard card;
  final int value;
  CardValue(this.card, this.value);
}

class GameState {
  List<Seat> seats;
  List<Side> sides;
  Map<String, bool> weather = {for (final r in rowKeys) r: false};
  int round = 1;
  MatchRules rules;
  int turn = 0;
  int starter = 0;
  int nextId = 1;

  /// Final result, or null while the game is running.
  Msg? over;

  /// Seat that must pick the starting seat (Scoia'tael perk), or null.
  int? choosing;

  /// Tournament progress (tournament mode only).
  Tournament? tour;

  /// Solo: extra cards the virtual opponent plays in its first turn
  /// (a Northern Realms opponent won the last round).
  int botExtra = 0;

  /// Points gained per side in the last free-for-all round.
  List<int> lastGain = [];

  /// Latest event, shown as a toast. [msgSeq] changes on every new event.
  List<Msg> msg = [];
  int msgSeq = 0;

  GameState(this.seats, this.sides, this.rules);

  /// Builds a new game. Seats are in turn order; for team play pass them
  /// as A1, B1, A2, B2.
  factory GameState.create(List<Seat> seats, MatchRules rules, {int starter = 0, Random? rnd}) {
    rnd ??= Random();
    final n = rules.mode == 'ffa' ? seats.length : 2;
    for (var i = 0; i < seats.length; i++) {
      seats[i].side = i % n;
    }
    final s = GameState(seats, [for (var i = 0; i < n; i++) Side()], rules);
    if (rules.mode == 'tournament') s.tour = Tournament();
    s.starter = s.turn = rules.mode == 'solo' ? 1 : starter;
    s._setupChooser(rnd);
    return s;
  }

  bool get isFfa => rules.mode == 'ffa';
  bool get isSolo => rules.mode == 'solo';
  bool get isTeam => rules.mode == 'team';

  /// Points needed to win free-for-all: players + 1.
  int get ffaTarget => seats.length + 1;

  List<int> seatsOn(int side) => [for (var i = 0; i < seats.length; i++) if (seats[i].side == side) i];
  int sideOf(int seat) => seats[seat].side;
  bool sideHas(int side, String faction) => seatsOn(side).any((i) => seats[i].faction == faction);

  /// Display name of a side: the seat name, or "A & B" for a team.
  String sideName(int side) => seatsOn(side).map((i) => seats[i].name).join(' & ');

  /// A seat's leader is cancelled by an opposing White Flame.
  bool leaderBlocked(int seat) => [
        for (var i = 0; i < seats.length; i++)
          if (sideOf(i) != sideOf(seat) && seats[i].leader == 'nf_whiteflame') i
      ].isNotEmpty;

  /// Whether a passive leader ability is in play (optionally on one side).
  bool leaderActive(String id, {int? side}) {
    for (var i = 0; i < seats.length; i++) {
      if (seats[i].leader != id || leaderBlocked(i)) continue;
      if (side == null || sideOf(i) == side) return true;
    }
    return false;
  }

  void _setupChooser(Random rnd) {
    choosing = null;
    final st = [for (var i = 0; i < seats.length; i++) if (seats[i].faction == 'st' && !seats[i].bot) i];
    if (st.isEmpty) return;
    if (isSolo) {
      // Solo: playing Scoia'tael makes you first in round 1.
      starter = turn = 0;
      return;
    }
    // Team play: Scoia'tael in both teams means a coin toss picks who chooses.
    // Free-for-all: with several Scoia'tael players one is drawn at random.
    choosing = st[rnd.nextInt(st.length)];
  }

  // ---------- JSON ----------

  Map<String, dynamic> toJson() => {
        'seats': seats.map((e) => e.toJson()).toList(),
        'sides': sides.map((e) => e.toJson()).toList(),
        'w': weather,
        'round': round,
        'over': over,
        'rules': rules.toJson(),
        'turn': turn,
        'starter': starter,
        'choosing': choosing,
        'nextId': nextId,
        if (tour != null) 'tour': tour!.toJson(),
        if (botExtra > 0) 'botExtra': botExtra,
        if (lastGain.isNotEmpty) 'gain': lastGain,
        'msg': msg,
        'msgSeq': msgSeq,
      };

  factory GameState.fromJson(Map<String, dynamic> j) {
    final s = GameState(
      (j['seats'] as List).map((e) => Seat.fromJson(e as Map<String, dynamic>)).toList(),
      (j['sides'] as List).map((e) => Side.fromJson(e as Map<String, dynamic>)).toList(),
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
      ..tour = j['tour'] == null ? null : Tournament.fromJson(j['tour'] as Map<String, dynamic>)
      ..botExtra = (j['botExtra'] ?? 0) as int
      ..lastGain = ((j['gain'] ?? []) as List).cast<int>()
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
  List<CardValue> rowValues(int side, String r) {
    final sd = sides[side];
    final cs = sd.rows[r]!;
    final morale = cs.where((c) => c.ability == 'morale').toList();
    final bran = leaderActive('sk_bran', side: side);
    final treacherous = leaderActive('mo_treacherous');
    return cs.map((c) {
      if (c.hero) return CardValue(c, c.str);
      // King Bran: units only lose half their strength in bad weather.
      var v = weather[r]! ? (bran ? (c.str / 2).ceil() : min(c.str, 1)) : c.str;
      // Eredin The Treacherous doubles every spy (both players).
      if (c.ability == 'spy' && treacherous) v *= 2;
      if (c.ability == 'bond') {
        v *= cs.where((x) => x.ability == 'bond' && !x.hero && _bondKey(x) == _bondKey(c)).length;
      }
      v += morale.where((m) => !identical(m, c)).length;
      // A horn unit (e.g. Dandelion) doubles its row but not itself.
      if (sd.horn[r]! || cs.any((x) => x.ability == 'horn' && !identical(x, c))) v *= 2;
      return CardValue(c, v);
    }).toList();
  }

  int rowSum(int side, String r) => rowValues(side, r).fold(0, (a, x) => a + x.value);
  int total(int side) => rowKeys.fold(0, (a, r) => a + rowSum(side, r));

  // ---------- Helpers ----------

  void _say(List<Msg> m) {
    msg = m;
    msgSeq++;
  }

  (int, String, GCard)? _find(int id) {
    for (var sd = 0; sd < sides.length; sd++) {
      for (final r in rowKeys) {
        for (final c in sides[sd].rows[r]!) {
          if (c.id == id) return (sd, r, c);
        }
      }
    }
    return null;
  }

  /// Destroyed cards go to the graveyard of the side that owns them; a
  /// Summon card is replaced by its side-deck card.
  void _burn(Iterable<(int, String, GCard)> list) {
    for (final (sd, r, c) in list.toList()) {
      sides[sd].rows[r]!.remove(c);
      sides[sideOf(c.owner)].grave.add(c);
      final s = _summoned(c);
      if (s != null) sides[sd].rows[s.row]!.add(s);
    }
  }

  /// The side-deck card a Summon card turns into, or null.
  GCard? _summoned(GCard c) {
    if (c.ability != 'summon') return null;
    final j = c.summon ?? const {};
    final row = (j['r'] ?? 'melee') as String;
    return GCard(
      id: nextId++,
      name: (j['n'] ?? '') as String,
      str: (j['s'] ?? 8) as int,
      ability: (j['a'] ?? 'none') as String,
      hero: (j['h'] ?? false) as bool,
      row: rowKeys.contains(row) ? row : 'melee',
      owner: c.owner,
    );
  }

  /// Scorch: destroys the strongest non-hero unit(s) on the whole board.
  Msg _scorch() {
    final all = <(int, String, GCard, int)>[
      for (var sd = 0; sd < sides.length; sd++)
        for (final r in rowKeys)
          for (final cv in rowValues(sd, r))
            if (!cv.card.hero) (sd, r, cv.card, cv.value),
    ];
    final m = all.fold(0, (a, x) => max(a, x.$4));
    if (m <= 0) return ['scorchNone'];
    final hit = all.where((x) => x.$4 == m).toList();
    _burn(hit.map((x) => (x.$1, x.$2, x.$3)));
    return ['scorchHit', '$m', hit.map((x) => x.$3.name).where((n) => n.isNotEmpty).join(', ')];
  }

  /// Row scorch (e.g. Villentretenmerth): only if the row totals 10 or more.
  Msg _rowScorch(int side, String r, {bool threshold = true}) {
    final sum = rowSum(side, r);
    if (threshold && sum < 10) return ['rowScorchLow', 'row.$r', sideName(side), '$sum'];
    final units = rowValues(side, r).where((x) => !x.card.hero).toList();
    final m = units.fold(0, (a, x) => max(a, x.value));
    if (m <= 0) return ['scorchNone'];
    _burn(units.where((x) => x.value == m).map((x) => (side, r, x.card)));
    return ['rowScorchHit', sideName(side), '$m'];
  }

  /// Next seat after [from] in turn order that has not passed, or null.
  int? _nextActive(int from) {
    for (var k = 1; k <= seats.length; k++) {
      final i = (from + k) % seats.length;
      if (!seats[i].passed) return i;
    }
    return null;
  }

  int _otherSide(int side) => sides.length == 2 ? 1 - side : side;

  /// Actions that use up the player's turn in turn mode.
  static const _turnActions = {'add', 'weather', 'horn', 'scorch', 'leader', 'mardroeme', 'decoy'};

  /// Applies action [a] performed by seat [actor]. Returns an error
  /// message, or null on success. [strict] = network game: a player may
  /// only change cards they own.
  Msg? apply(Map<String, dynamic> a, int actor, {required bool strict, Random? rnd}) {
    rnd ??= Random();
    final type = a['type'] as String;
    final mySide = sideOf(actor);
    final turns = rules.enforcedTurns;

    if (tour != null && tour!.picking && type != 'pickFaction' && type != 'newGame') {
      return ['errPicking'];
    }
    if (choosing != null && type != 'starter' && type != 'newGame') {
      return ['errChoosing', seats[choosing!].name];
    }
    if (over != null && type != 'newGame') return over;
    if (turns && _turnActions.contains(type)) {
      if (turn != actor) return ['errNotYourTurn', seats[turn].name];
      if (seats[actor].passed) return ['errPassed'];
    }

    bool owns(GCard c) => !strict || c.owner == actor;

    switch (type) {
      case 'starter':
        if (strict && choosing != actor) return ['errNotChooser'];
        starter = turn = a['who'] as int;
        choosing = null;
        _say([
          ['starts', seats[starter].name]
        ]);
        return null;

      case 'pickFaction':
        final t = tour;
        if (t == null || !t.picking) return ['errUnknown', type];
        final f = a['f'] as String;
        if (!t.allowed(actor, seats[actor].faction).contains(f)) return ['errFactionLocked'];
        t.picks[actor] = f;
        seats[actor].leader = a['ld'] as String?;
        seats[actor].leaderName = (a['ldn'] ?? '') as String;
        if (t.picks.every((x) => x != null)) _startTournamentGame(rnd);
        return null;

      case 'add':
        final sd = (a['side'] ?? mySide) as int;
        final ability = (a['ab'] ?? 'none') as String;
        if (strict && sd != mySide && ability != 'spy') return ['errSpyOnly'];
        final row = a['row'] as String;
        final c = GCard(
          id: nextId++,
          name: ((a['name'] ?? '') as String).trim(),
          str: max(0, (a['str'] ?? 0) as int),
          ability: ability,
          hero: (a['hero'] ?? false) as bool,
          row: row,
          owner: actor,
          toStr: a['ts'] as int?,
          toAbility: a['ta'] as String?,
          summon: (a['sum'] as Map?)?.cast<String, dynamic>(),
        );
        sides[sd].rows[row]!.add(c);
        // Extra cards played with it in the same move: copies (count) and
        // cards pulled from the deck by Muster (extra: [{s, r, a, h, n}]).
        final pulled = <GCard>[
          for (var k = 1; k < ((a['count'] ?? 1) as int).clamp(1, 9); k++) GCard.fromJson(c.toJson())..id = nextId++,
          for (final e in ((a['extra'] ?? const []) as List).cast<Map<String, dynamic>>())
            GCard(
              id: nextId++,
              name: ((e['n'] ?? '') as String).trim(),
              str: max(0, (e['s'] ?? 0) as int),
              ability: (e['a'] ?? 'muster') as String,
              hero: (e['h'] ?? false) as bool,
              row: rowKeys.contains(e['r']) ? e['r'] as String : row,
              owner: actor,
            ),
        ];
        for (final p in pulled) {
          sides[sd].rows[p.row]!.add(p);
        }
        final bears = ability == 'mardroeme'
            ? _mardroeme(sd, row)
            : (ability == 'berserker' && sides[sd].mardroeme[row]! && c.transform() ? 1 : 0);
        _say([
          ['added', c.name, '${c.str}', 'row.$row'],
          if (pulled.isNotEmpty) ['addedMore', '${pulled.length}', pulled.map((x) => x.str).join(', ')],
          if (bears > 0) ['berserkers', '$bears'],
          // Unit scorch hits the same row of every opponent, each separately.
          if (ability == 'scorch')
            for (var o = 0; o < sides.length; o++)
              if (o != mySide) _rowScorch(o, row),
        ]);

      case 'edit':
        final f = _find(a['id'] as int);
        if (f == null) return ['errNoCard'];
        final (sd, r, c) = f;
        if (!owns(c)) return ['errNotYours'];
        final toSide = (a['side'] ?? sd) as int;
        final toRow = (a['row'] ?? r) as String;
        final ability = (a['ab'] ?? c.ability) as String;
        if (strict && toSide != sideOf(c.owner) && ability != 'spy') return ['errSpyOnly'];
        c
          ..name = ((a['name'] ?? c.name) as String).trim()
          ..str = max(0, (a['str'] ?? c.str) as int)
          ..ability = ability
          ..hero = (a['hero'] ?? c.hero) as bool;
        if (a.containsKey('sum')) c.summon = (a['sum'] as Map?)?.cast<String, dynamic>();
        if (a.containsKey('ts')) c.toStr = a['ts'] as int?;
        if (a.containsKey('ta')) c.toAbility = a['ta'] as String?;
        if (c.ability != 'bond') c.group = null;
        if (toSide != sd || toRow != r) {
          sides[sd].rows[r]!.remove(c);
          c.row = toRow;
          sides[toSide].rows[toRow]!.add(c);
        }
        _say([
          ['saved', c.name]
        ]);
        return null;

      case 'dup':
        final f = _find(a['id'] as int);
        if (f == null) return ['errNoCard'];
        final (sd, r, c) = f;
        if (!owns(c)) return ['errNotYours'];
        sides[sd].rows[r]!.add(GCard.fromJson(c.toJson())..id = nextId++);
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
        // Team play shares one graveyard per team.
        final gs = (a['side'] ?? mySide) as int;
        if (strict && gs != mySide) return ['errNotYourGrave'];
        var i = a['i'] as int;
        if (i < 0 || i >= sides[gs].grave.length) return ['errNoCard'];
        var invader = false;
        if (leaderActive('nf_invader')) {
          // Emhyr Invader of the North: restored units are chosen at random.
          final pool = [for (var k = 0; k < sides[gs].grave.length; k++) if (!sides[gs].grave[k].hero) k];
          if (pool.isEmpty) return ['errNoCard'];
          i = pool[rnd.nextInt(pool.length)];
          invader = true;
        }
        final c = sides[gs].grave.removeAt(i);
        // A spy goes back to an opponent's side, never its owner's.
        final target = c.ability == 'spy' ? (a['to'] as int? ?? _otherSide(gs)) : gs;
        sides[target].rows[c.row]!.add(c);
        _say([
          [invader ? 'invaderRandom' : 'revived', c.name]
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
        final sd = strict ? mySide : ((a['side'] ?? mySide) as int);
        final r = a['row'] as String;
        sides[sd].horn[r] = !sides[sd].horn[r]!;
        _say([
          [sides[sd].horn[r]! ? 'hornOn' : 'hornOff', 'row.$r']
        ]);

      case 'decoy':
        // Decoy: the unit goes back to its owner's hand, a 0-strength
        // decoy takes its place.
        final f = _find(a['id'] as int);
        if (f == null) return ['errNoCard'];
        final (sd, r, c) = f;
        if (sd != mySide && strict) return ['errNotYours'];
        if (c.hero) return ['errDecoyHero'];
        final i = sides[sd].rows[r]!.indexOf(c);
        sides[sd].rows[r]![i] = GCard(id: nextId++, str: 0, ability: 'decoy', row: r, owner: actor);
        _say([
          ['decoyed', c.name]
        ]);

      case 'mardroeme':
        final sd = strict ? mySide : ((a['side'] ?? mySide) as int);
        final r = a['row'] as String;
        final n = _mardroeme(sd, r);
        _say([
          ['mardroemePlayed', 'row.$r'],
          if (n > 0) ['berserkers', '$n'],
        ]);

      case 'scorch':
        _say([_scorch()]);

      case 'rowScorch':
        _say([_rowScorch(a['side'] as int, a['row'] as String)]);
        return null;

      case 'leader':
        final seat = seats[actor];
        final ld = seat.leaderDef;
        if (ld == null) return ['errNoLeader'];
        if (ld.passive) return ['errLeaderPassive'];
        if (seat.leaderUsed) return ['errLeaderUsed'];
        if (leaderBlocked(actor)) return ['errLeaderBlocked'];
        final res = _useLeader(actor, ld, a);
        if (res == null) return ['errLeaderArg'];
        seat.leaderUsed = true;
        _say([
          ['leaderUsed', seat.name, seat.leaderLabel],
          ...res,
        ]);

      case 'pass':
        if (!turns) return ['errNoTurns'];
        if (turn != actor) return ['errNotYourTurn', seats[turn].name];
        if (seats[actor].bot) return ['errBotPass'];
        seats[actor].passed = true;
        if (isSolo) {
          // The virtual opponent plays one last turn, then the round ends.
          turn = 1;
          _say([
            ['passes', seats[actor].name],
            ['soloLastTurn'],
          ]);
          return null;
        }
        final next = _nextActive(actor);
        if (next == null) {
          _endRound(rnd);
        } else {
          turn = next;
          _say([
            ['passes', seats[actor].name]
          ]);
        }
        return null;

      case 'endRound':
        if (strict && turns) return ['errEndInTurns'];
        _endRound(rnd);
        return null;

      case 'newGame':
        _reset(rnd, keepTour: false);
        _say([
          ['newGame']
        ]);
        return null;

      default:
        return ['errUnknown', type];
    }

    // Turn-consuming action: hand the turn on.
    if (turns) _advanceTurn(actor, type, rnd);
    return null;
  }

  /// Applies a leader ability. Returns extra messages, or null when a
  /// required choice (e.g. which weather) is missing.
  List<Msg>? _useLeader(int actor, LeaderDef ld, Map<String, dynamic> a) {
    final mySide = sideOf(actor);
    switch (ld.kind) {
      case 'weather':
        final k = ld.arg == 'any' ? a['k'] as String? : ld.arg;
        if (k == null || !rowKeys.contains(k)) return null;
        weather[k] = true;
        return [
          ['wxOn', 'wx.$k']
        ];
      case 'clear':
        for (final r in rowKeys) {
          weather[r] = false;
        }
        return [
          ['wxClear']
        ];
      case 'horn':
        sides[mySide].horn[ld.arg!] = true;
        return [
          ['hornOn', 'row.${ld.arg}']
        ];
      case 'scorch':
      case 'scorch10':
        // Hits the opponent's row (each opponent in free-for-all).
        final target = a['side'] as int?;
        return [
          for (var o = 0; o < sides.length; o++)
            if (o != mySide && (target == null || target == o)) _rowScorch(o, ld.arg!, threshold: ld.kind == 'scorch10'),
        ];
      case 'agile':
        return [_optimiseAgile(mySide)];
      case 'graves':
        for (final s in sides) {
          s.grave.clear();
        }
        return [
          ['gravesShuffled']
        ];
      default:
        return [
          ['ldr.${ld.id}']
        ];
    }
  }

  /// Mardroeme in a row: every berserker there transforms. Returns how many.
  int _mardroeme(int side, String row) {
    sides[side].mardroeme[row] = true;
    var n = 0;
    for (final c in sides[side].rows[row]!) {
      if (c.transform()) n++;
    }
    return n;
  }

  /// Francesca Hope of the Aen Seidhe: move agile units to the row where
  /// they add the most.
  Msg _optimiseAgile(int side) {
    var moved = 0;
    final sd = sides[side];
    for (final from in ['melee', 'ranged']) {
      final to = from == 'melee' ? 'ranged' : 'melee';
      for (final c in [...sd.rows[from]!.where((c) => c.ability == 'agile' && !c.hero)]) {
        final before = total(side);
        sd.rows[from]!.remove(c);
        sd.rows[to]!.add(c);
        c.row = to;
        if (total(side) > before) {
          moved++;
        } else {
          sd.rows[to]!.remove(c);
          sd.rows[from]!.add(c);
          c.row = from;
        }
      }
    }
    return ['agileMoved', '$moved'];
  }

  void _advanceTurn(int actor, String type, Random rnd) {
    if (isSolo) {
      if (actor == 1) {
        // A weather card makes the virtual opponent play again at once.
        if (type == 'weather') return;
        if (botExtra > 0) {
          botExtra--;
          return;
        }
        if (seats[0].passed) {
          _endRound(rnd);
        } else {
          turn = 0;
        }
      } else {
        turn = 1;
      }
      return;
    }
    turn = _nextActive(actor) ?? actor;
  }

  void _reset(Random rnd, {required bool keepTour}) {
    for (final s in seats) {
      s.passed = false;
      s.leaderUsed = false;
    }
    sides = [for (var i = 0; i < sides.length; i++) Side()];
    for (final r in rowKeys) {
      weather[r] = false;
    }
    round = 1;
    over = null;
    botExtra = 0;
    lastGain = [];
    if (!keepTour && rules.mode == 'tournament') tour = Tournament();
    starter = turn = isSolo ? 1 : starter;
    _setupChooser(rnd);
  }

  void _startTournamentGame(Random rnd) {
    final t = tour!;
    for (var i = 0; i < 2; i++) {
      seats[i].faction = t.picks[i]!;
    }
    t
      ..picks = [null, null]
      ..picking = false
      ..game += 1;
    // The loser of the previous game starts the next one.
    if (t.lastWinner >= 0) starter = 1 - t.lastWinner;
    _reset(rnd, keepTour: true);
    _say([
      ['tourGame', '${t.game}']
    ]);
  }

  // ---------- Round end ----------

  void _endRound(Random rnd) {
    final m = <Msg>[];
    final totals = [for (var i = 0; i < sides.length; i++) total(i)];
    int? winner; // duel-style modes: winning side, -1 = draw

    if (isFfa) {
      _scoreFfa(totals, m);
    } else {
      var w = totals[0] > totals[1] ? 0 : (totals[1] > totals[0] ? 1 : -1);
      var byNilfgaard = false;
      if (w < 0) {
        // Nilfgaard wins ties, but not when both teams have it.
        final nf = [sideHas(0, 'nf'), sideHas(1, 'nf')];
        if (nf[0] != nf[1]) {
          w = nf[0] ? 0 : 1;
          byNilfgaard = true;
        }
      }
      winner = w;
      if (w < 0) {
        for (final s in sides) {
          s.gems--;
        }
        m.add(['roundDraw', '${totals[0]}', '${totals[1]}']);
      } else {
        sides[1 - w].gems--;
        m.add([byNilfgaard ? 'roundWonNf' : 'roundWon', sideName(w), '${totals[w]}', '${totals[1 - w]}']);
        for (final i in seatsOn(w)) {
          if (seats[i].faction == 'nr' && !seats[i].bot) m.add(['nrDraw', seats[i].name]);
        }
        if (isSolo && w == 1 && seats[1].faction == 'nr') {
          botExtra = 1;
          m.add(['soloNrBonus']);
        }
      }
      if (isSolo && rules.soloLeaders && w == 0) m.add(['soloLeaderCheck']);
    }

    _clearBoard(rnd, m);
    round++;

    if (_checkGameOver(m, winner)) {
      _say(m);
      return;
    }

    if (round == 3) _skelligeRevive(rnd, m);
    _pickNextStarter(winner);
    if (rules.enforcedTurns) m.add(['starts', seats[starter].name]);
    _say(m);
  }

  void _scoreFfa(List<int> totals, List<Msg> m) {
    final gained = List.filled(sides.length, 0);
    for (var i = 0; i < sides.length; i++) {
      for (var j = 0; j < sides.length; j++) {
        if (i == j) continue;
        // A tie is not a win, unless you play Nilfgaard (two Nilfgaard
        // players who tie both score).
        if (totals[i] > totals[j] || (totals[i] == totals[j] && sideHas(i, 'nf'))) gained[i]++;
      }
    }
    for (var i = 0; i < sides.length; i++) {
      sides[i].points += gained[i];
      m.add(['ffaGained', sideName(i), '${gained[i]}', '${totals[i]}']);
      if (sideHas(i, 'nr') && gained[i] >= 2) m.add(['nrDraw', sideName(i)]);
    }
    lastGain = gained;
  }

  void _clearBoard(Random rnd, List<Msg> m) {
    for (var sd = 0; sd < sides.length; sd++) {
      final side = sides[sd];
      GCard? keep;
      if (sideHas(sd, 'mo')) {
        // Monsters keep a random unit of their own faction (or an enemy spy).
        final pool = side.units.where((c) {
          if (sideOf(c.owner) != sd) return c.ability == 'spy';
          return seats[c.owner].faction == 'mo';
        }).toList();
        if (pool.isNotEmpty) {
          keep = pool[rnd.nextInt(pool.length)];
          m.add(['monstersKeep', keep.name]);
        }
      }
      final stay = <GCard>[?keep];
      for (final r in rowKeys) {
        for (final c in side.rows[r]!) {
          if (identical(c, keep)) continue;
          sides[sideOf(c.owner)].grave.add(c);
          // Summon also triggers at the end of a round: the side-deck card
          // stays for the next round.
          final s = _summoned(c);
          if (s != null) stay.add(s);
        }
        side.rows[r]!.clear();
        side.horn[r] = false;
        side.mardroeme[r] = false;
      }
      for (final c in stay) {
        side.rows[c.row]!.add(c);
      }
    }
    for (final s in seats) {
      s.passed = false;
    }
    for (final r in rowKeys) {
      weather[r] = false;
    }
  }

  bool _checkGameOver(List<Msg> m, int? winnerSide) {
    if (isFfa) {
      final best = sides.fold(0, (a, s) => max(a, s.points));
      final leaders = [for (var i = 0; i < sides.length; i++) if (sides[i].points == best) i];
      if (best >= ffaTarget && leaders.length == 1) {
        over = ['gameWon', sideName(leaders.first)];
        m.add(over!);
        return true;
      }
      return false;
    }
    final lost = sides.where((s) => s.gems <= 0).length;
    if (lost == 0) return false;
    final winSide = lost == 2 ? -1 : sides.indexWhere((s) => s.gems > 0);
    final t = tour;
    if (t == null) {
      over = winSide < 0 ? ['gameDraw'] : ['gameWon', sideName(winSide)];
      m.add(over!);
      return true;
    }
    if (winSide >= 0) {
      t.wins[winSide]++;
      t.wonWith[winSide].add(seats[winSide].faction);
      m.add(['tourGameWon', sideName(winSide), '${t.wins[0]}', '${t.wins[1]}']);
    } else {
      m.add(['gameDraw']);
    }
    t.lastWinner = winSide;
    final champ = t.wins.indexWhere((w) => w >= 2);
    if (champ >= 0) {
      over = ['tourWon', sideName(champ)];
      m.add(over!);
      return true;
    }
    t.picking = true;
    m.add(['tourPick']);
    return true;
  }

  void _skelligeRevive(Random rnd, List<Msg> m) {
    for (var sd = 0; sd < sides.length; sd++) {
      if (!sideHas(sd, 'sk')) continue;
      final g = sides[sd].grave;
      // Revived cards must be Skellige cards (or enemy spies).
      final pool = g.where((c) => !c.hero && (seats[c.owner].faction == 'sk' || sideOf(c.owner) != sd)).toList();
      for (var i = 0; i < 2 && pool.isNotEmpty; i++) {
        final c = pool.removeAt(rnd.nextInt(pool.length));
        g.remove(c);
        sides[c.ability == 'spy' ? _otherSide(sd) : sd].rows[c.row]!.add(c);
        m.add(['skelligeRevive', c.name]);
      }
    }
  }

  void _pickNextStarter(int? winnerSide) {
    if (isSolo) {
      // The opponent always starts, unless you play Scoia'tael and won.
      starter = turn = (seats[0].faction == 'st' && winnerSide == 0) ? 0 : 1;
      return;
    }
    if (isFfa) {
      // Most points gained last round starts; ties go in turn order.
      final best = lastGain.fold(0, max);
      for (var k = 0; k < seats.length; k++) {
        final i = (starter + k) % seats.length;
        if (lastGain[sideOf(i)] == best) {
          starter = turn = i;
          return;
        }
      }
      return;
    }
    // Duel/team: pick the side, then its next seat in turn order.
    final drawn = winnerSide == null || winnerSide < 0;
    final startSide = switch (rules.nextRule) {
      'loser' => drawn ? _otherSide(sideOf(starter)) : _otherSide(winnerSide),
      'alternate' => _otherSide(sideOf(starter)),
      _ => drawn ? _otherSide(sideOf(starter)) : winnerSide,
    };
    for (var k = 1; k <= seats.length; k++) {
      final i = (starter + k) % seats.length;
      if (sideOf(i) == startSide) {
        starter = turn = i;
        return;
      }
    }
  }
}
