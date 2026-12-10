// Setup for the three entry points:
// - create: your profile + match rules, then the room waits for players
// - join:   your profile only (the host's rules apply), then browse games
// - local:  both players' profiles + rules, played on this device
// Every choice is saved immediately and restored next time; the leader is
// remembered per faction.
import 'dart:math';

import 'package:flutter/material.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../prefs.dart';
import 'game.dart';
import 'join.dart';
import 'room.dart';
import 'card_icons.dart';
import 'theme.dart';

enum SetupKind { create, join, local }

class SetupScreen extends StatefulWidget {
  final SetupKind kind;
  const SetupScreen({super.key, required this.kind});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final _nick = TextEditingController(text: Prefs.nickname);
  late final _opp = TextEditingController(text: Prefs.oppName);

  SetupKind get kind => widget.kind;

  List<String> get _modes => kind == SetupKind.local ? ['duel', 'tournament', 'solo'] : ['duel', 'tournament', 'team', 'ffa'];

  String get _mode {
    final m = kind == SetupKind.local ? Prefs.localMode : Prefs.netMode;
    return _modes.contains(m) ? m : 'duel';
  }

  set _mode(String v) => kind == SetupKind.local ? Prefs.localMode = v : Prefs.netMode = v;

  bool get _duelLike => _mode == 'duel' || _mode == 'tournament';

  String _nickOr() => _nick.text.trim().isEmpty ? t('defaultPlayer') : _nick.text.trim();

  Profile _profile() => Profile(
        Prefs.deviceId,
        _nickOr(),
        Prefs.faction,
        Prefs.leaderFor(Prefs.faction),
        Prefs.leaderNameFor(Prefs.faction),
      );

  MatchRules _rules() => MatchRules(
        mode: _mode,
        turns: Prefs.turns,
        nextRule: Prefs.nextRule,
        soloLeaders: _mode == 'solo' && Prefs.soloLeaders,
      );

  void _continue() {
    Prefs.nickname = _nickOr();
    final nav = Navigator.of(context);
    switch (kind) {
      case SetupKind.join:
        nav.push(MaterialPageRoute(builder: (_) => JoinScreen(profile: _profile())));
      case SetupKind.create:
        nav.push(MaterialPageRoute(
            builder: (_) => RoomScreen(profile: _profile(), rules: _rules(), firstStarter: Prefs.firstStarter)));
      case SetupKind.local:
        Prefs.oppName = _opp.text.trim();
        final opp = _opp.text.trim().isEmpty ? t('startOpp') : _opp.text.trim();
        final starter = switch (Prefs.firstStarter) { 'me' => 0, 'opp' => 1, _ => Random().nextInt(2) };
        final of = Prefs.oppFaction;
        final state = GameState.create(
          [
            _profile().toSeat(),
            Seat(opp, of,
                bot: _mode == 'solo',
                leader: Prefs.leaderFor(of, opp: true),
                leaderName: Prefs.leaderNameFor(of, opp: true)),
          ],
          _rules(),
          starter: starter,
        );
        nav.push(MaterialPageRoute(builder: (_) => GameScreen(session: GameSession.local(state))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (kind) {
      SetupKind.create => t('menuCreate'),
      SetupKind.join => t('menuJoin'),
      SetupKind.local => t('menuLocal'),
    };
    return Scaffold(
      appBar: AppBar(title: Text(title, style: G.display.copyWith(fontSize: 24))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Label(t('nickname')),
                TextField(
                  controller: _nick,
                  maxLength: 20,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: t('nicknameHint'), counterText: ''),
                  onChanged: (v) => Prefs.nickname = v.trim(),
                ),
                const SizedBox(height: 14),
                ProfilePicker(onChanged: () => setState(() {})),
                if (kind == SetupKind.local) ...[
                  const SizedBox(height: 20),
                  Label(t('opponent')),
                  TextField(
                    controller: _opp,
                    maxLength: 20,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(hintText: t('oppName'), counterText: ''),
                  ),
                  const SizedBox(height: 10),
                  ProfilePicker(opp: true, onChanged: () => setState(() {})),
                ],
                if (kind != SetupKind.join) ...[
                  const SizedBox(height: 20),
                  Label(t('mode')),
                  for (final m in _modes)
                    OptionTile(
                      title: t('mode.$m'),
                      sub: t('modeSub.$m'),
                      selected: _mode == m,
                      onTap: () => setState(() => _mode = m),
                    ),
                  if (_mode == 'solo')
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: Prefs.soloLeaders,
                      title: Text(t('soloLeadersOpt'), style: const TextStyle(fontSize: 14)),
                      onChanged: (v) => setState(() => Prefs.soloLeaders = v ?? false),
                    ),
                  if (_duelLike) ...[
                    const SizedBox(height: 14),
                    Label(t('turnMode')),
                    OptionTile(
                      title: t('turnsFree'),
                      sub: t('turnsFreeSub'),
                      selected: !Prefs.turns,
                      onTap: () => setState(() => Prefs.turns = false),
                    ),
                    OptionTile(
                      title: t('turnsStrict'),
                      sub: t('turnsStrictSub'),
                      selected: Prefs.turns,
                      onTap: () => setState(() => Prefs.turns = true),
                    ),
                  ],
                  if (_mode != 'solo') ...[
                    const SizedBox(height: 14),
                    Label(t('firstStarter')),
                    Choice(
                      options: {'random': t('startRandom'), 'me': t('startMe'), 'opp': t('startOpp')},
                      value: Prefs.firstStarter,
                      onChanged: (v) => setState(() => Prefs.firstStarter = v),
                    ),
                  ],
                  if (_duelLike || _mode == 'team') ...[
                    const SizedBox(height: 14),
                    Label(t('nextStarter')),
                    Choice(
                      options: {for (final r in nextRoundRules) r: t('next.$r')},
                      value: Prefs.nextRule,
                      onChanged: (v) => setState(() => Prefs.nextRule = v),
                    ),
                  ],
                ] else
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(t('webRulesNote'), style: const TextStyle(color: G.muted, fontSize: 13)),
                  ),
                const SizedBox(height: 16),
                Text(t('savedNote'), style: const TextStyle(color: G.muted, fontSize: 12)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _continue,
                  icon: Icon(switch (kind) {
                    SetupKind.create => Icons.add_circle_outline,
                    SetupKind.join => Icons.wifi_find,
                    SetupKind.local => Icons.play_arrow,
                  }),
                  label: Text(switch (kind) {
                    SetupKind.create => t('createBtn'),
                    SetupKind.join => t('findGames'),
                    SetupKind.local => t('startGame'),
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Faction + leader for the player (or the local opponent). The leader is
/// remembered per faction: same deck, same leader.
class ProfilePicker extends StatefulWidget {
  final bool opp;
  final VoidCallback onChanged;
  const ProfilePicker({super.key, this.opp = false, required this.onChanged});
  @override
  State<ProfilePicker> createState() => _ProfilePickerState();
}

class _ProfilePickerState extends State<ProfilePicker> {
  bool get opp => widget.opp;
  String get faction => opp ? Prefs.oppFaction : Prefs.faction;
  set faction(String v) => opp ? Prefs.oppFaction = v : Prefs.faction = v;
  late final _custom = TextEditingController(text: Prefs.leaderNameFor(faction, opp: opp));

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final leader = Prefs.leaderFor(faction, opp: opp);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Label(opp ? t('oppFaction') : t('faction')),
      Choice(
        options: {for (final f in factionKeys) f: t('f.$f')},
        avatar: (f) => factionGlyph(f, size: 30),
        value: faction,
        onChanged: (v) {
          faction = v;
          _custom.text = Prefs.leaderNameFor(v, opp: opp);
          _changed();
        },
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(t('fp.$faction'), style: const TextStyle(color: G.muted, fontSize: 13)),
      ),
      const SizedBox(height: 12),
      Label(opp ? t('oppLeader') : t('leaderPick')),
      for (final l in leadersFor(faction))
        OptionTile(
          title: l.id == 'custom' ? t('customLeader') : l.name,
          sub: t('ldd.${l.id}'),
          selected: leader == l.id,
          dense: true,
          onTap: () {
            Prefs.setLeader(faction, leader == l.id ? null : l.id, opp: opp);
            _changed();
          },
        ),
      if (leader == 'custom')
        TextField(
          controller: _custom,
          maxLength: 40,
          decoration: InputDecoration(hintText: t('leaderNameHint'), counterText: ''),
          onChanged: (v) => Prefs.setLeaderName(faction, v.trim(), opp: opp),
        ),
    ]);
  }
}

/// Selectable card-like row used for modes, turn modes and leaders.
class OptionTile extends StatelessWidget {
  final String title, sub;
  final bool selected;
  final bool dense;
  final VoidCallback onTap;
  const OptionTile(
      {super.key, required this.title, required this.sub, required this.selected, required this.onTap, this.dense = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: selected ? G.row : G.wood,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: selected ? G.gold : Colors.transparent),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.all(dense ? 10 : 12),
              child: Row(children: [
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? G.gold : G.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(sub, style: TextStyle(color: G.muted, fontSize: dense ? 12 : 13)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}
