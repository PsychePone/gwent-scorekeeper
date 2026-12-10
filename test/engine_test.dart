import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gwent_counter/engine.dart';

GameState newGame({bool turns = false, String f0 = 'nr', String f1 = 'nr'}) =>
    GameState.create(GPlayer('A', f0), GPlayer('B', f1), MatchRules(turns: turns));

void add(GameState s, int pi, String row, int str, {String ab = 'none', bool hero = false, bool strict = false}) {
  final err = s.apply({'type': 'add', 'pi': pi, 'row': row, 'str': str, 'ab': ab, 'hero': hero}, pi, strict: strict);
  expect(err, isNull);
}

void main() {
  test('tight bond pairs by base strength in a row', () {
    final s = newGame();
    add(s, 0, 'melee', 4, ab: 'bond');
    add(s, 0, 'melee', 4, ab: 'bond');
    add(s, 0, 'melee', 4, ab: 'bond');
    add(s, 0, 'melee', 5, ab: 'bond');
    expect(s.rowSum(0, 'melee'), 4 * 3 * 3 + 5);
  });

  test('manual bond group overrides strength pairing', () {
    final s = newGame();
    add(s, 0, 'melee', 4, ab: 'bond');
    add(s, 0, 'melee', 4, ab: 'bond');
    final id = s.p[0].rows['melee']!.first.id;
    s.apply({'type': 'group', 'id': id, 'g': 'A'}, 0, strict: false);
    expect(s.rowSum(0, 'melee'), 8);
  });

  test('weather, bond, morale, horn order; heroes immune', () {
    final s = newGame();
    add(s, 0, 'melee', 6, ab: 'bond');
    add(s, 0, 'melee', 6, ab: 'bond');
    add(s, 0, 'melee', 3, ab: 'morale');
    add(s, 0, 'melee', 10, hero: true);
    s.apply({'type': 'weather', 'k': 'melee'}, 0, strict: false);
    s.apply({'type': 'horn', 'pi': 0, 'row': 'melee'}, 0, strict: false);
    // bond cards: (1*2 + 1) * 2 = 6 each; morale: 1 * 2 = 2; hero 10
    expect(s.rowSum(0, 'melee'), 6 + 6 + 2 + 10);
  });

  test('horn unit does not double itself', () {
    final s = newGame();
    add(s, 0, 'ranged', 2, ab: 'horn');
    add(s, 0, 'ranged', 5);
    expect(s.rowSum(0, 'ranged'), 2 + 10);
  });

  test('scorch burns strongest non-hero on both sides', () {
    final s = newGame();
    add(s, 0, 'melee', 8);
    add(s, 1, 'siege', 8);
    add(s, 1, 'siege', 15, hero: true);
    add(s, 0, 'ranged', 3);
    s.apply({'type': 'scorch'}, 0, strict: false);
    expect(s.total(0), 3);
    expect(s.total(1), 15);
    expect(s.p[1].grave.length, 1);
  });

  test('nilfgaard wins ties; game ends at zero gems', () {
    final s = newGame(f1: 'nf');
    add(s, 0, 'melee', 5);
    add(s, 1, 'melee', 5);
    s.apply({'type': 'endRound'}, 0, strict: false);
    expect(s.p[0].gems, 1);
    expect(s.p[1].gems, 2);
    s.apply({'type': 'endRound'}, 0, strict: false);
    expect(s.over, ['gameWon', 'B']);
  });

  test('turn mode: actions alternate, both passing ends round', () {
    final s = newGame(turns: true);
    expect(s.apply({'type': 'add', 'pi': 1, 'row': 'melee', 'str': 3}, 1, strict: true), isNotNull);
    add(s, 0, 'melee', 3, strict: true);
    expect(s.turn, 1);
    s.apply({'type': 'pass'}, 1, strict: true);
    expect(s.turn, 0);
    add(s, 0, 'melee', 4, strict: true);
    expect(s.turn, 0, reason: 'opponent passed, turn stays');
    s.apply({'type': 'pass'}, 0, strict: true);
    expect(s.round, 2);
    expect(s.p[1].gems, 1);
    expect(s.turn, 0, reason: 'winner starts the next round by default');
  });

  test('strict mode: cannot edit opponent cards, spy goes to opponent', () {
    final s = newGame();
    add(s, 0, 'melee', 4, strict: true);
    final id = s.p[0].rows['melee']!.first.id;
    expect(s.apply({'type': 'kill', 'id': id}, 1, strict: true), ['errNotYours']);
    expect(s.apply({'type': 'add', 'pi': 0, 'row': 'melee', 'str': 4}, 1, strict: true), ['errSpyOnly']);
    expect(s.apply({'type': 'add', 'pi': 0, 'row': 'melee', 'str': 4, 'ab': 'spy'}, 1, strict: true), isNull);
    expect(s.p[0].rows['melee']!.last.owner, 1);
  });

  test('scoiatael chooses starter; monsters keep a unit; skellige revive', () {
    final s = newGame(f0: 'st', f1: 'mo');
    expect(s.choosing, 0);
    expect(s.apply({'type': 'add', 'pi': 0, 'row': 'melee', 'str': 1}, 0, strict: true), isNotNull);
    s.apply({'type': 'starter', 'who': 1}, 0, strict: true);
    add(s, 1, 'melee', 4, strict: true);
    add(s, 1, 'melee', 2, strict: true);
    s.apply({'type': 'endRound'}, 0, strict: true, rnd: Random(1));
    expect(s.p[1].units.length, 1);

    final k = newGame(f0: 'sk');
    add(k, 0, 'melee', 4);
    add(k, 0, 'melee', 2);
    add(k, 0, 'melee', 7);
    add(k, 1, 'melee', 20);
    k.apply({'type': 'endRound'}, 0, strict: false);
    add(k, 0, 'melee', 1);
    k.apply({'type': 'endRound'}, 0, strict: false);
    expect(k.round, 3);
    expect(k.p[0].units.length, 2);
  });

  test('json roundtrip', () {
    final s = newGame();
    add(s, 0, 'melee', 4, ab: 'bond');
    s.apply({'type': 'weather', 'k': 'storm'}, 0, strict: false);
    final r = GameState.decode(s.encode());
    expect(r.encode(), s.encode());
    expect(r.total(0), s.total(0));
  });
}
