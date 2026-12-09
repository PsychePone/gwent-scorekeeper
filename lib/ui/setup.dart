// Match setup. Every choice is saved immediately and restored next time.
import 'dart:math';

import 'package:flutter/material.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../prefs.dart';
import 'game.dart';
import 'lobby.dart';
import 'theme.dart';

class SetupScreen extends StatefulWidget {
  final bool wifi;
  const SetupScreen({super.key, required this.wifi});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final _nick = TextEditingController(text: Prefs.nickname);
  late final _opp = TextEditingController(text: Prefs.oppName);

  Map<String, String> get _factions => {for (final f in factionKeys) f: t('f.$f')};

  void _continue() {
    final nick = _nick.text.trim().isEmpty ? t('defaultPlayer') : _nick.text.trim();
    Prefs.nickname = nick;
    if (widget.wifi) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LobbyScreen()));
      return;
    }
    final opp = _opp.text.trim().isEmpty ? t('startOpp') : _opp.text.trim();
    Prefs.oppName = _opp.text.trim();
    final starter = switch (Prefs.firstStarter) {
      'me' => 0,
      'opp' => 1,
      _ => Random().nextInt(2),
    };
    final state = GameState.create(
      GPlayer(nick, Prefs.faction),
      GPlayer(opp, Prefs.oppFaction),
      MatchRules(turns: Prefs.turns, nextRule: Prefs.nextRule),
      starter: starter,
    );
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => GameScreen(session: GameSession.local(state))));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('setup'), style: G.display.copyWith(fontSize: 24))),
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
                Label(t('faction')),
                Choice(options: _factions, value: Prefs.faction, onChanged: (v) => setState(() => Prefs.faction = v)),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(t('fp.${Prefs.faction}'), style: const TextStyle(color: G.muted, fontSize: 13)),
                ),
                if (!widget.wifi) ...[
                  const SizedBox(height: 18),
                  Label(t('opponent')),
                  TextField(
                    controller: _opp,
                    maxLength: 20,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(hintText: t('oppName'), counterText: ''),
                  ),
                  const SizedBox(height: 10),
                  Choice(options: _factions, value: Prefs.oppFaction, onChanged: (v) => setState(() => Prefs.oppFaction = v)),
                ],
                const SizedBox(height: 18),
                Label(t('turnMode')),
                _ModeTile(
                  title: t('turnsFree'),
                  sub: t('turnsFreeSub'),
                  selected: !Prefs.turns,
                  onTap: () => setState(() => Prefs.turns = false),
                ),
                _ModeTile(
                  title: t('turnsStrict'),
                  sub: t('turnsStrictSub'),
                  selected: Prefs.turns,
                  onTap: () => setState(() => Prefs.turns = true),
                ),
                const SizedBox(height: 14),
                Label(t('firstStarter')),
                Choice(
                  options: {'random': t('startRandom'), 'me': t('startMe'), 'opp': t('startOpp')},
                  value: Prefs.firstStarter,
                  onChanged: (v) => setState(() => Prefs.firstStarter = v),
                ),
                const SizedBox(height: 14),
                Label(t('nextStarter')),
                Choice(
                  options: {for (final r in nextRoundRules) r: t('next.$r')},
                  value: Prefs.nextRule,
                  onChanged: (v) => setState(() => Prefs.nextRule = v),
                ),
                const SizedBox(height: 16),
                Text(t('savedNote'), style: const TextStyle(color: G.muted, fontSize: 12)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _continue,
                  icon: Icon(widget.wifi ? Icons.wifi_find : Icons.play_arrow),
                  label: Text(widget.wifi ? t('findPlayers') : t('startGame')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  final String title, sub;
  final bool selected;
  final VoidCallback onTap;
  const _ModeTile({required this.title, required this.sub, required this.selected, required this.onTap});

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
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? G.gold : G.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(sub, style: const TextStyle(color: G.muted, fontSize: 13)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}
