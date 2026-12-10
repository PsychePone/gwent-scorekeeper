// The board: opponent on top, weather in the middle, you at the bottom.
import 'package:flutter/material.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import 'sheets.dart';
import 'theme.dart';

class GameScreen extends StatefulWidget {
  final GameSession session;
  const GameScreen({super.key, required this.session});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  GameSession get s => widget.session;
  GameState get g => s.state;
  int _msgSeq = 0;
  int _errSeq = 0;
  bool _lostShown = false;

  @override
  void initState() {
    super.initState();
    _msgSeq = g.msgSeq;
    s.addListener(_onChange);
  }

  @override
  void dispose() {
    s.removeListener(_onChange);
    s.leave();
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    final m = ScaffoldMessenger.of(context);
    if (s.errorSeq != _errSeq) {
      _errSeq = s.errorSeq;
      m.hideCurrentSnackBar();
      m.showSnackBar(SnackBar(content: Text(tm(s.error!)), backgroundColor: G.them));
    } else if (g.msgSeq != _msgSeq) {
      _msgSeq = g.msgSeq;
      if (g.msg.isNotEmpty) {
        m.hideCurrentSnackBar();
        m.showSnackBar(SnackBar(content: Text(tms(g.msg)), duration: const Duration(seconds: 3)));
      }
    }
    if (!s.connected && !_lostShown) {
      _lostShown = true;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(t('disconnected')),
          content: Text(t('disconnectedBody')),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
              child: Text(t('backToMenu')),
            ),
          ],
        ),
      );
    }
  }

  /// Bottom side: this device's player. Top: the opponent.
  int get bottom => g.sideOf(s.me);
  int get top => 1 - bottom;

  void act(Map<String, dynamic> a, {int? actor}) => s.act(a, actor: actor);

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('leaveQ')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(t('leave'))),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  String get _status {
    if (g.over != null) return tm(g.over!);
    if (g.choosing != null) return t('waitChooser', [g.seats[g.choosing!].name]);
    if (!g.rules.enforcedTurns) return t('round', ['${g.round}']);
    final turnText = s.isNet
        ? (g.turn == s.me ? t('yourTurn') : t('theirTurn', [g.seats[g.turn].name]))
        : t('theirTurn', [g.seats[g.turn].name]);
    return '${t('round', ['${g.round}'])} · $turnText';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Text(_status, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          leading: IconButton(icon: const Icon(Icons.close), onPressed: _leave, tooltip: t('leave')),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'new') act({'type': 'newGame'}, actor: s.me);
                if (v == 'leave') _leave();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'new', child: Text(t('newGameBtn'))),
                PopupMenuItem(value: 'leave', child: Text(t('leave'))),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                children: [
                  if (g.choosing != null) _chooser(),
                  _PlayerBar(screen: this, pi: top),
                  const SizedBox(height: 4),
                  for (final r in rowKeys.reversed) _RowView(screen: this, pi: top, row: r),
                  _weather(),
                  for (final r in rowKeys) _RowView(screen: this, pi: bottom, row: r),
                  const SizedBox(height: 4),
                  _PlayerBar(screen: this, pi: bottom),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: _actions(),
      ),
    );
  }

  Widget _chooser() {
    final c = g.choosing!;
    final mine = s.canEdit(c);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: G.row, borderRadius: BorderRadius.circular(10), border: Border.all(color: G.gold)),
      child: mine
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${g.seats[c].name}: ${t('chooseStarter')}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < g.seats.length; i++)
                  FilledButton(onPressed: () => act({'type': 'starter', 'who': i}, actor: c), child: Text(g.seats[i].name)),
              ]),
            ])
          : Text(t('waitChooser', [g.seats[c].name])),
    );
  }

  Widget _weather() {
    final w = g.weather;
    final items = <String, bool>{
      'melee': w['melee']!,
      'ranged': w['ranged']!,
      'siege': w['siege']!,
      'storm': w['ranged']! && w['siege']!,
      'clear': false,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final e in items.entries)
            FilterChip(
              label: Text(t('wx.${e.key}')),
              selected: e.value,
              showCheckmark: false,
              selectedColor: G.frost,
              side: BorderSide(color: e.value ? G.gold : Colors.transparent),
              onSelected: (_) => act({'type': 'weather', 'k': e.key}, actor: s.isNet ? s.me : g.turn),
            ),
        ],
      ),
    );
  }

  Widget _actions() {
    final turns = g.rules.enforcedTurns;
    Widget btn(String label, VoidCallback onTap, {bool primary = false}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: primary
                ? FilledButton(onPressed: onTap, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis))
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: G.ink,
                      side: const BorderSide(color: G.row),
                      backgroundColor: G.wood,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: onTap,
                    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
          ),
        );
    return SafeArea(
      child: Container(
        color: G.wood,
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
        child: Row(children: [
          btn(t('addCard'), () => openAdd(bottom, 'melee'), primary: true),
          btn(t('scorch'), () => act({'type': 'scorch'}, actor: s.isNet ? s.me : g.turn)),
          if (turns)
            btn(t('pass'), () => act({'type': 'pass'}, actor: s.isNet ? s.me : g.turn))
          else
            btn(t('endRound'), () => act({'type': 'endRound'}, actor: s.me)),
          btn(t('undo'), () => act({'type': 'undo'}, actor: s.me)),
        ]),
      ),
    );
  }

  Future<void> openAdd(int pi, String row) async {
    if (!s.canEdit(pi)) return;
    await showAddSheet(context, session: s, side: pi, row: row, submit: submit);
  }

  /// Sends an add/edit action; in local mode the actor is whoever played it
  /// (a spy lands on the other player's side).
  void submit(Map<String, dynamic> a) {
    final side = a['side'] as int;
    // Local play: the card is played by a player of that side, or by the
    // other side for a spy.
    final playedFrom = a['ab'] == 'spy' ? 1 - side : side;
    act(a, actor: s.isNet ? s.me : g.seatsOn(playedFrom).first);
  }

  void openCard(int pi, String row, CardValue cv) => showCardSheet(context, session: s, pi: pi, row: row, cardId: cv.card.id, submit: submit);

  void openGrave(int pi) => showGraveSheet(context, session: s, pi: pi);
}

class _PlayerBar extends StatelessWidget {
  final _GameScreenState screen;
  final int pi;
  const _PlayerBar({required this.screen, required this.pi});

  @override
  Widget build(BuildContext context) {
    final g = screen.g;
    final side = g.sides[pi];
    final seats = g.seatsOn(pi);
    final passed = seats.every((i) => g.seats[i].passed);
    final mine = pi == screen.bottom;
    final active = g.rules.enforcedTurns && g.sideOf(g.turn) == pi && g.over == null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: G.wood,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: active ? G.gold : Colors.transparent, width: 2),
      ),
      child: Row(children: [
        SizedBox(
          width: 64,
          child: Text('${g.total(pi)}',
              textAlign: TextAlign.right,
              style: G.display.copyWith(fontSize: 42, color: mine ? G.me : G.them)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(g.sideName(pi), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            Text(
              '${seats.map((i) => t('f.${g.seats[i].faction}')).join(' & ')}${passed ? ' · ${t('passedTag')}' : ''}',
              style: TextStyle(color: passed ? G.gold : G.muted, fontSize: 13),
            ),
          ]),
        ),
        Semantics(
          label: t('gems', ['${side.gems}']),
          child: Row(children: [
            for (var i = 0; i < 2; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Transform.rotate(
                  angle: 0.785,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: i < side.gems ? G.gold : Colors.transparent,
                      border: Border.all(color: G.gold, width: 2),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 6),
        TextButton(
          onPressed: () => screen.openGrave(pi),
          style: TextButton.styleFrom(foregroundColor: G.ink, minimumSize: const Size(44, 44)),
          child: Text(t('graveyard', ['${side.grave.length}']), style: const TextStyle(fontSize: 13)),
        ),
      ]),
    );
  }
}

class _RowView extends StatelessWidget {
  final _GameScreenState screen;
  final int pi;
  final String row;
  const _RowView({required this.screen, required this.pi, required this.row});

  @override
  Widget build(BuildContext context) {
    final g = screen.g;
    final s = screen.s;
    final values = g.rowValues(pi, row);
    final sum = values.fold(0, (a, x) => a + x.value);
    final weather = g.weather[row]!;
    final horn = g.sides[pi].horn[row]!;
    final editable = s.canEdit(pi);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        borderRadius: BorderRadius.circular(8),
        color: G.row,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: weather ? const LinearGradient(colors: [G.frost, G.row], stops: [0, .7]) : null,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: editable ? () => screen.openAdd(pi, row) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 78),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                SizedBox(
                  width: 82,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('$sum', style: G.display.copyWith(fontSize: 28)),
                    Text(t('row.$row'),
                        textAlign: TextAlign.center, style: const TextStyle(color: G.muted, fontSize: 11, height: 1.1)),
                    const SizedBox(height: 2),
                    SizedBox(
                      height: 30,
                      child: TextButton(
                        onPressed: editable
                            ? () => screen.act({'type': 'horn', 'side': pi, 'row': row}, actor: g.seatsOn(pi).first)
                            : null,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(44, 30),
                          backgroundColor: horn ? G.gold : Colors.transparent,
                          foregroundColor: horn ? G.cardInk : G.muted,
                          disabledForegroundColor: horn ? G.cardInk : G.muted.withValues(alpha: .5),
                          shape: StadiumBorder(side: BorderSide(color: horn ? G.gold : G.muted.withValues(alpha: .6))),
                        ),
                        child: Text(t('hornBtn'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ]),
                ),
                Container(width: 1, height: 64, color: G.gold.withValues(alpha: .3)),
                const SizedBox(width: 6),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: values.isEmpty
                        ? Text(editable ? t('tapToAdd') : '', style: const TextStyle(color: G.muted, fontSize: 13))
                        : Wrap(spacing: 5, runSpacing: 5, children: [
                            for (final cv in values) CardChip(cv: cv, onTap: () => screen.openCard(pi, row, cv)),
                          ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class CardChip extends StatelessWidget {
  final CardValue cv;
  final VoidCallback onTap;
  const CardChip({super.key, required this.cv, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = cv.card;
    final color = cv.value > c.str ? G.up : (cv.value < c.str ? G.down : G.cardInk);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 68,
        padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
        decoration: BoxDecoration(
          gradient: c.hero ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6E3A6), G.parchment]) : null,
          color: c.hero ? null : G.parchment,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.hero ? const Color(0xFFB88A2A) : Colors.transparent, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black45, offset: Offset(0, 2))],
        ),
        child: Column(children: [
          Text('${cv.value}', style: G.display.copyWith(fontSize: 24, color: color)),
          Text(cardLabel(c), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: G.cardInk, fontSize: 10.5)),
          Text(cardTag(c),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF6B4A12), fontSize: 9.5, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}
