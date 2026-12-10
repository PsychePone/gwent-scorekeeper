import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/engine.dart';

GameState duel({bool turns = false, String f0 = 'nr', String f1 = 'nr', String mode = 'duel'}) =>
    GameState.create([Seat('A', f0), Seat('B', f1)], MatchRules(mode: mode, turns: turns), rnd: Random(1));

void add(GameState s, int seat, String row, int str,
    {String ab = 'none', bool hero = false, bool strict = false, int? side}) {
  final err = s.apply({
    'type': 'add',
    'side': side ?? s.sideOf(seat),
    'row': row,
    'str': str,
    'ab': ab,
    'hero': hero,
  }, seat, strict: strict, rnd: Random(1));
  expect(err, isNull, reason: 'add by seat $seat');
}

Msg? act(GameState s, int seat, Map<String, dynamic> a, {bool strict = true}) =>
    s.apply(a, seat, strict: strict, rnd: Random(1));

void main() {
  group('scoring', () {
    test('tight bond pairs by base strength in a row', () {
      final s = duel();
      add(s, 0, 'melee', 4, ab: 'bond');
      add(s, 0, 'melee', 4, ab: 'bond');
      add(s, 0, 'melee', 4, ab: 'bond');
      add(s, 0, 'melee', 5, ab: 'bond');
      expect(s.rowSum(0, 'melee'), 4 * 3 * 3 + 5);
    });

    test('manual bond group overrides strength pairing', () {
      final s = duel();
      add(s, 0, 'melee', 4, ab: 'bond');
      add(s, 0, 'melee', 4, ab: 'bond');
      act(s, 0, {'type': 'group', 'id': s.sides[0].rows['melee']!.first.id, 'g': 'A'});
      expect(s.rowSum(0, 'melee'), 8);
    });

    test('weather, bond, morale, horn order; heroes immune', () {
      final s = duel();
      add(s, 0, 'melee', 6, ab: 'bond');
      add(s, 0, 'melee', 6, ab: 'bond');
      add(s, 0, 'melee', 3, ab: 'morale');
      add(s, 0, 'melee', 10, hero: true);
      act(s, 0, {'type': 'weather', 'k': 'melee'});
      act(s, 0, {'type': 'horn', 'row': 'melee'});
      // bond cards: (1*2 + 1) * 2 = 6 each; morale: 1 * 2 = 2; hero 10
      expect(s.rowSum(0, 'melee'), 6 + 6 + 2 + 10);
    });

    test('horn unit does not double itself', () {
      final s = duel();
      add(s, 0, 'ranged', 2, ab: 'horn');
      add(s, 0, 'ranged', 5);
      expect(s.rowSum(0, 'ranged'), 2 + 10);
    });

    test('scorch burns strongest non-hero on both sides', () {
      final s = duel();
      add(s, 0, 'melee', 8);
      add(s, 1, 'siege', 8);
      add(s, 1, 'siege', 15, hero: true);
      add(s, 0, 'ranged', 3);
      act(s, 0, {'type': 'scorch'});
      expect(s.total(0), 3);
      expect(s.total(1), 15);
      expect(s.sides[1].grave.length, 1);
    });
  });

  group('duel', () {
    test('nilfgaard wins ties; game ends at zero gems', () {
      final s = duel(f1: 'nf');
      add(s, 0, 'melee', 5);
      add(s, 1, 'melee', 5);
      act(s, 0, {'type': 'endRound'});
      expect(s.sides[0].gems, 1);
      expect(s.sides[1].gems, 2);
      act(s, 0, {'type': 'endRound'});
      expect(s.over, ['gameWon', 'B']);
    });

    test('turn mode: actions alternate, both passing ends round, winner starts', () {
      final s = duel(turns: true);
      expect(act(s, 1, {'type': 'add', 'side': 1, 'row': 'melee', 'str': 3}), isNotNull);
      add(s, 0, 'melee', 3, strict: true);
      expect(s.turn, 1);
      act(s, 1, {'type': 'pass'});
      expect(s.turn, 0);
      add(s, 0, 'melee', 4, strict: true);
      expect(s.turn, 0, reason: 'opponent passed, turn stays');
      act(s, 0, {'type': 'pass'});
      expect(s.round, 2);
      expect(s.sides[1].gems, 1);
      expect(s.turn, 0, reason: 'winner starts the next round by default');
    });

    test('strict mode: cannot edit opponent cards, spy goes to opponent', () {
      final s = duel();
      add(s, 0, 'melee', 4, strict: true);
      final id = s.sides[0].rows['melee']!.first.id;
      expect(act(s, 1, {'type': 'kill', 'id': id}), ['errNotYours']);
      expect(act(s, 1, {'type': 'add', 'side': 0, 'row': 'melee', 'str': 4}), ['errSpyOnly']);
      expect(act(s, 1, {'type': 'add', 'side': 0, 'row': 'melee', 'str': 4, 'ab': 'spy'}), isNull);
      final spy = s.sides[0].rows['melee']!.last;
      expect(spy.owner, 1);
      act(s, 1, {'type': 'kill', 'id': spy.id});
      expect(s.sides[1].grave.single.id, spy.id, reason: 'spy returns to its owner\'s graveyard');
    });

    test('scoiatael chooses starter; monsters keep a unit; skellige revive', () {
      final s = duel(f0: 'st', f1: 'mo');
      expect(s.choosing, 0);
      expect(act(s, 0, {'type': 'add', 'side': 0, 'row': 'melee', 'str': 1}), isNotNull);
      act(s, 0, {'type': 'starter', 'who': 1});
      add(s, 1, 'melee', 4, strict: true);
      add(s, 1, 'melee', 2, strict: true);
      act(s, 0, {'type': 'endRound'});
      expect(s.sides[1].units.length, 1);

      final k = duel(f0: 'sk');
      add(k, 0, 'melee', 4);
      add(k, 0, 'melee', 2);
      add(k, 0, 'melee', 7);
      add(k, 1, 'melee', 20);
      act(k, 0, {'type': 'endRound'});
      add(k, 0, 'melee', 1);
      act(k, 0, {'type': 'endRound'});
      expect(k.round, 3);
      expect(k.sides[0].units.length, 2);
    });

    test('json roundtrip', () {
      final s = duel();
      add(s, 0, 'melee', 4, ab: 'bond');
      act(s, 0, {'type': 'weather', 'k': 'storm'});
      final r = GameState.decode(s.encode());
      expect(r.encode(), s.encode());
      expect(r.total(0), s.total(0));
    });
  });

  group('tournament', () {
    test('best of three with faction locks', () {
      final s = duel(f0: 'nr', f1: 'mo', mode: 'tournament');
      for (var i = 0; i < 2; i++) {
        add(s, 0, 'melee', 5);
        act(s, 0, {'type': 'endRound'});
      }
      expect(s.tour!.wins, [1, 0]);
      expect(s.tour!.picking, isTrue);
      expect(act(s, 0, {'type': 'pickFaction', 'f': 'nr'}), ['errFactionLocked'],
          reason: 'winner must change faction');
      expect(act(s, 0, {'type': 'pickFaction', 'f': 'nf'}), isNull);
      expect(act(s, 1, {'type': 'pickFaction', 'f': 'mo'}), isNull, reason: 'loser may keep');
      expect(s.tour!.game, 2);
      expect(s.seats[0].faction, 'nf');
      expect(s.sides[0].gems, 2);
      expect(s.starter, 1, reason: 'loser of the last game starts');
      for (var i = 0; i < 2; i++) {
        add(s, 0, 'melee', 5);
        act(s, 0, {'type': 'endRound'});
      }
      expect(s.over, ['tourWon', 'A']);
    });
  });

  group('team 2v2', () {
    GameState team({String f0 = 'nr', String f1 = 'nf', String f2 = 'mo', String f3 = 'sk'}) => GameState.create(
          [Seat('A1', f0), Seat('B1', f1), Seat('A2', f2), Seat('B2', f3)],
          MatchRules(mode: 'team'),
          rnd: Random(1),
        );

    test('seats share team boards and alternate A1 B1 A2 B2', () {
      final s = team();
      expect([for (final x in s.seats) x.side], [0, 1, 0, 1]);
      expect(s.sideName(0), 'A1 & A2');
      add(s, 0, 'melee', 3, strict: true);
      expect(s.turn, 1);
      add(s, 1, 'melee', 4, strict: true);
      expect(s.turn, 2);
      add(s, 2, 'melee', 5, strict: true);
      expect(s.total(0), 8, reason: 'both partners count for the team');
      act(s, 3, {'type': 'pass'});
      expect(s.turn, 0, reason: 'B2 passed, A1 is next');
      act(s, 0, {'type': 'pass'});
      expect(s.turn, 1);
      act(s, 1, {'type': 'pass'});
      expect(s.turn, 2, reason: 'B1 passed, B2 already passed, A2 is next');
      act(s, 2, {'type': 'pass'});
      expect(s.round, 2);
      expect(s.sides[1].gems, 1);
    });

    test('nilfgaard in both teams cancels the tie rule', () {
      final s = team(f0: 'nf', f1: 'nf', f2: 'nr', f3: 'sk');
      for (var i = 0; i < 4; i++) {
        act(s, i, {'type': 'pass'});
      }
      expect(s.sides[0].gems, 1);
      expect(s.sides[1].gems, 1);
    });

    test('a horn affects every unit of the team in that row', () {
      final s = team();
      add(s, 0, 'siege', 3, strict: true);
      act(s, 1, {'type': 'pass'});
      add(s, 2, 'siege', 4, strict: true);
      act(s, 3, {'type': 'pass'});
      act(s, 0, {'type': 'horn', 'row': 'siege'});
      expect(s.rowSum(0, 'siege'), 14);
    });
  });

  group('free-for-all', () {
    GameState ffa(List<String> f) =>
        GameState.create([for (var i = 0; i < f.length; i++) Seat('P$i', f[i])], MatchRules(mode: 'ffa'), rnd: Random(1));

    void passAll(GameState s) {
      final r = s.round;
      while (s.round == r && s.over == null) {
        act(s, s.turn, {'type': 'pass'});
      }
    }

    test('points per beaten opponent, target players + 1', () {
      final s = ffa(['nr', 'mo', 'sk']);
      expect(s.sides.length, 3);
      expect(s.ffaTarget, 4);
      add(s, 0, 'melee', 9, strict: true);
      add(s, 1, 'melee', 5, strict: true);
      add(s, 2, 'melee', 1, strict: true);
      passAll(s);
      expect([for (final x in s.sides) x.points], [2, 1, 0]);
      expect(s.starter, 0, reason: 'most points gained starts');
      add(s, 0, 'melee', 9, strict: true);
      passAll(s);
      expect(s.over, ['gameWon', 'P0']);
    });

    test('nilfgaard players who tie both score', () {
      final s = ffa(['nf', 'nf', 'mo']);
      add(s, 0, 'melee', 5, strict: true);
      add(s, 1, 'melee', 5, strict: true);
      passAll(s);
      expect([for (final x in s.sides) x.points], [2, 2, 0]);
    });

    test('unit scorch hits each opponent separately', () {
      final s = ffa(['nr', 'mo', 'sk']);
      add(s, 0, 'melee', 1, strict: true);
      add(s, 1, 'siege', 10, strict: true);
      add(s, 2, 'siege', 12, strict: true);
      add(s, 0, 'siege', 5, ab: 'scorch', strict: true);
      expect(s.total(1), 0);
      expect(s.total(2), 0);
    });
  });

  group('solo', () {
    GameState solo({String me = 'nr', String bot = 'mo'}) => GameState.create(
          [Seat('Me', me), Seat('Bot', bot, bot: true)],
          MatchRules(mode: 'solo'),
          rnd: Random(1),
        );

    test('opponent starts, weather gives it another turn, last turn after pass', () {
      final s = solo();
      expect(s.turn, 1);
      act(s, 1, {'type': 'weather', 'k': 'melee'}, strict: false);
      expect(s.turn, 1, reason: 'weather → opponent plays again');
      add(s, 1, 'siege', 6);
      expect(s.turn, 0);
      add(s, 0, 'siege', 4);
      expect(s.turn, 1);
      add(s, 1, 'siege', 2);
      act(s, 0, {'type': 'pass'}, strict: false);
      expect(s.turn, 1);
      expect(s.round, 1);
      add(s, 1, 'melee', 3);
      expect(s.round, 2, reason: 'opponent\'s last turn ends the round');
      expect(s.sides[0].gems, 1);
      expect(s.turn, 1, reason: 'opponent starts every round');
    });

    test('scoiatael player goes first', () {
      expect(solo(me: 'st').turn, 0);
    });
  });

  group('leaders', () {
    GameState withLeaders(String l0, String l1, {String f0 = 'nr', String f1 = 'mo'}) => GameState.create(
          [Seat('A', f0, leader: l0), Seat('B', f1, leader: l1)],
          MatchRules(mode: 'duel'),
          rnd: Random(1),
        );

    test('active leader once per game; horn leader', () {
      final s = withLeaders('nr_siege', 'mo_wildhunt');
      add(s, 0, 'siege', 5);
      expect(act(s, 0, {'type': 'leader'}), isNull);
      expect(s.rowSum(0, 'siege'), 10);
      expect(act(s, 0, {'type': 'leader'}), ['errLeaderUsed']);
    });

    test('weather leaders, any-weather needs a choice', () {
      final s = withLeaders('nr_temeria', 'mo_redriders');
      act(s, 0, {'type': 'leader'});
      expect(s.weather['ranged'], isTrue);
      expect(act(s, 1, {'type': 'leader'}), ['errLeaderArg']);
      expect(act(s, 1, {'type': 'leader', 'k': 'siege'}), isNull);
      expect(s.weather['siege'], isTrue);
    });

    test('Son of Medell burns without threshold, Steel-Forged needs 10', () {
      final s = withLeaders('nr_medell', 'mo_wildhunt');
      add(s, 1, 'ranged', 3);
      act(s, 0, {'type': 'leader'});
      expect(s.total(1), 0);
      final t = withLeaders('nr_steel', 'mo_wildhunt');
      add(t, 1, 'siege', 3);
      act(t, 0, {'type': 'leader'});
      expect(t.total(1), 3);
    });

    test('White Flame cancels the opponent leader', () {
      final s = withLeaders('nr_siege', 'nf_whiteflame', f1: 'nf');
      expect(act(s, 0, {'type': 'leader'}), ['errLeaderBlocked']);
    });

    test('Treacherous doubles spies; King Bran halves weather', () {
      final s = withLeaders('nr_siege', 'mo_treacherous');
      add(s, 1, 'melee', 4, ab: 'spy', side: 0);
      expect(s.rowSum(0, 'melee'), 8);
      final b = withLeaders('sk_bran', 'mo_wildhunt', f0: 'sk');
      add(b, 0, 'melee', 7);
      add(b, 1, 'melee', 7);
      act(b, 0, {'type': 'weather', 'k': 'melee'});
      expect(b.rowSum(0, 'melee'), 4);
      expect(b.rowSum(1, 'melee'), 1);
    });

    test('Invader of the North revives a random non-hero unit', () {
      final s = withLeaders('nr_siege', 'nf_invader', f1: 'nf');
      add(s, 0, 'melee', 4);
      add(s, 0, 'melee', 9, hero: true);
      add(s, 0, 'melee', 6);
      act(s, 0, {'type': 'endRound'});
      expect(s.sides[0].grave.length, 3);
      act(s, 0, {'type': 'revive', 'i': 1});
      expect(s.msg.first.first, 'invaderRandom');
      expect(s.sides[0].units.single.hero, isFalse);
    });

    test('Hope of the Aen Seidhe moves agile units to the better row', () {
      final s = withLeaders('st_hope', 'mo_wildhunt', f0: 'st');
      act(s, 0, {'type': 'starter', 'who': 0});
      add(s, 0, 'melee', 5, ab: 'agile');
      add(s, 0, 'ranged', 2);
      act(s, 0, {'type': 'horn', 'row': 'ranged'});
      act(s, 0, {'type': 'leader'});
      expect(s.sides[0].rows['ranged']!.length, 2);
      expect(s.total(0), 14);
    });

    test('leader survives json and resets on new game', () {
      final s = withLeaders('nr_siege', 'mo_wildhunt');
      act(s, 0, {'type': 'leader'});
      final r = GameState.decode(s.encode());
      expect(r.seats[0].leaderUsed, isTrue);
      r.apply({'type': 'newGame'}, 0, strict: false);
      expect(r.seats[0].leaderUsed, isFalse);
      expect(r.seats[0].leader, 'nr_siege');
    });
  });

  group('berserker', () {
    test('mardroeme transforms berserkers in its row', () {
      final s = duel(f0: 'sk');
      add(s, 0, 'melee', 4, ab: 'berserker');
      add(s, 0, 'melee', 2, ab: 'berserker');
      add(s, 0, 'melee', 2, ab: 'berserker');
      act(s, 0, {'type': 'mardroeme', 'row': 'melee'});
      // Vildkaarl 14 (morale: +1 to others), two young Vildkaarls 8 bonded ×2 +1
      expect(s.rowSum(0, 'melee'), 14 + 17 + 17);
      add(s, 0, 'melee', 4, ab: 'berserker');
      expect(s.sides[0].rows['melee']!.last.str, 14, reason: 'transforms on arrival');
    });

    test('a unit with mardroeme triggers it', () {
      final s = duel(f0: 'sk');
      add(s, 0, 'ranged', 4, ab: 'berserker');
      add(s, 0, 'ranged', 3, ab: 'mardroeme');
      expect(s.sides[0].rows['ranged']!.first.transformed, isTrue);
    });
  });

  group('summon and decoy', () {
    test('summon card is replaced when burned and at round end', () {
      final s = duel();
      final err = s.apply({'type': 'add', 'side': 0, 'row': 'melee', 'str': 0, 'ab': 'summon', 'name': 'Cow',
        'sum': {'n': 'Bovine Defense Force', 's': 8, 'r': 'melee'}}, 0, strict: false);
      expect(err, isNull);
      final cow = s.sides[0].rows['melee']!.single;
      act(s, 0, {'type': 'kill', 'id': cow.id});
      expect(s.sides[0].rows['melee']!.single.name, 'Bovine Defense Force');
      expect(s.total(0), 8);
      s.apply({'type': 'add', 'side': 1, 'row': 'ranged', 'str': 0, 'ab': 'summon',
        'sum': {'n': 'Hemdall', 's': 11, 'r': 'melee', 'h': true}}, 1, strict: false);
      act(s, 0, {'type': 'endRound'});
      expect(s.sides[1].rows['melee']!.single.hero, isTrue, reason: 'summoned at round end, stays');
      expect(s.total(1), 11);
    });

    test('decoy returns a unit to hand and leaves 0 strength', () {
      final s = duel();
      add(s, 0, 'siege', 6);
      final id = s.sides[0].rows['siege']!.single.id;
      act(s, 0, {'type': 'decoy', 'id': id});
      expect(s.total(0), 0);
      expect(s.sides[0].grave, isEmpty);
      expect(s.sides[0].rows['siege']!.single.ability, 'decoy');
    });
  });

  group('muster', () {
    test('muster card plus pulled cards in one move', () {
      final s = duel(turns: true);
      final err = s.apply({
        'type': 'add', 'side': 0, 'row': 'melee', 'str': 4, 'ab': 'muster',
        'extra': [
          {'s': 4}, {'s': 4}, {'s': 4}, {'s': 5, 'r': 'siege'},
        ],
      }, 0, strict: true);
      expect(err, isNull);
      expect(s.sides[0].rows['melee']!.length, 4);
      expect(s.sides[0].rows['siege']!.single.str, 5);
      expect(s.total(0), 21);
      expect(s.turn, 1, reason: 'one move');
    });

    test('count adds identical copies', () {
      final s = duel();
      s.apply({'type': 'add', 'side': 0, 'row': 'ranged', 'str': 3, 'ab': 'bond', 'count': 3}, 0, strict: false);
      expect(s.rowSum(0, 'ranged'), 27);
    });
  });
}
