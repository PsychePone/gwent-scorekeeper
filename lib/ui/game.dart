// The board: opponents on top, weather in the middle, you at the bottom.
// Free-for-all opponents fold into bars you can expand.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../nfc.dart';
import '../prefs.dart';
import 'card_icons.dart';
import 'fx.dart';
import 'room.dart' show showQrDialog;
import 'sheets.dart';
import 'theme.dart';

class GameScreen extends StatefulWidget {
  final GameSession session;
  const GameScreen({super.key, required this.session});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  GameSession get s => widget.session;
  GameState get g => s.state;
  int _msgSeq = 0;
  int _errSeq = 0;
  bool _leaving = false;
  final Set<int> _expanded = {};

  @override
  void initState() {
    super.initState();
    _msgSeq = g.msgSeq;
    s.addListener(_onChange);
    WidgetsBinding.instance.addObserver(this);
    // Keep the screen on during a game, so the phone does not sleep and
    // drop the connection.
    WakelockPlus.enable().catchError((_) {});
    _save();
    _maybeChooser();
    // Cards with NFC tags: holding one to the phone plays it.
    if (CardTags.supported) CardTags.listen(_onTag);
  }

  @override
  void dispose() {
    s.removeListener(_onChange);
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable().catchError((_) {});
    if (CardTags.supported) CardTags.stop();
    if (!_leaving) s.leave();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      s.reconnect();
      // The NFC reader is tied to the foreground; start it again.
      if (CardTags.supported) CardTags.stop().then((_) => CardTags.listen(_onTag));
    }
  }

  /// Persists the game so it can be resumed after the app was closed.
  void _save() {
    switch (s.mode) {
      case SessionMode.local:
        Prefs.saveResume({'kind': 'local', 'state': g.toJson()});
      case SessionMode.host:
        Prefs.saveResume({'kind': 'host', ...s.hostResumeInfo()});
      case SessionMode.guest:
        Prefs.saveResume({'kind': 'guest', ...s.guestResumeInfo()});
    }
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    _maybeChooser();
    _save();
    final m = ScaffoldMessenger.of(context);
    if (s.errorSeq != _errSeq) {
      _errSeq = s.errorSeq;
      m.hideCurrentSnackBar();
      m.showSnackBar(SnackBar(content: Text(tm(s.error!)), backgroundColor: G.them));
    } else if (g.msgSeq != _msgSeq) {
      _msgSeq = g.msgSeq;
      if (g.msg.isNotEmpty) {
        m.hideCurrentSnackBar();
        m.showSnackBar(SnackBar(content: Text(tms(g.msg)), duration: const Duration(seconds: 4)));
        // Random outcomes get a dialog so nobody misses them.
        final random = g.msg.where((x) => const {'monstersKeep', 'skelligeRevive', 'invaderRandom'}.contains(x.first)).toList();
        if (random.isNotEmpty) _showRandom(random);
      }
    }
  }

  void _showRandom(List<Msg> msgs) => showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.casino_outlined, color: G.gold, size: 36),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final m in msgs) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(tm(m), textAlign: TextAlign.center, style: const TextStyle(fontSize: 17))),
          ]),
          actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))],
        ),
      );

  int get mySide => g.sideOf(s.me);
  List<int> get opponents => [for (var i = 0; i < g.sides.length; i++) if (i != mySide) i];

  /// Seat that acts for [side] in local play.
  int seatFor(int side) => g.seatsOn(side).first;

  /// Actor for table-wide actions (weather, scorch, pass).
  int get tableActor => s.isNet ? s.me : g.turn;

  void act(Map<String, dynamic> a, {int? actor}) => s.act(a, actor: actor);

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('leaveQ')),
        content: s.isNet ? Text(t('leaveNet')) : null,
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(t('leave'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _leaving = true;
    Prefs.clearResume();
    await s.leave();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  String get _status {
    final parts = <String>[];
    final tour = g.tour;
    if (tour != null) parts.add(t('tourScore', ['${tour.game}', '${tour.wins[0]}', '${tour.wins[1]}']));
    if (g.over != null) return [...parts, tm(g.over!)].join(' · ');
    if (g.choosing != null) return [...parts, t('waitChooser', [g.seats[g.choosing!].name])].join(' · ');
    parts.add(t('round', ['${g.round}']));
    if (g.rules.enforcedTurns) {
      parts.add(s.isNet && g.turn == s.me ? t('yourTurn') : t('theirTurn', [g.seats[g.turn].name]));
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final offline = s.offlineSeats;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 4,
          title: Text(_status, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700), maxLines: 2),
          leading: IconButton(icon: const Icon(Icons.close), onPressed: _leave, tooltip: t('leave')),
          actions: [
            // The host can show the join QR again at any time, e.g. for a
            // browser player who lost the page.
            if (s.mode == SessionMode.host && s.server != null)
              IconButton(icon: const Icon(Icons.qr_code_2), tooltip: t('qrShow'), onPressed: _showQr),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'qr') _showQr();
                if (v == 'new') act({'type': 'newGame'}, actor: s.me);
                if (v == 'help') showHelpSheet(context);
                if (v == 'fx') setState(() => Prefs.fx = fxAnimate.value = !fxAnimate.value);
                if (v == 'leave') _leave();
              },
              itemBuilder: (_) => [
                if (s.mode == SessionMode.host && s.server != null) PopupMenuItem(value: 'qr', child: Text(t('qrShow'))),
                PopupMenuItem(value: 'new', child: Text(t('newGameBtn'))),
                PopupMenuItem(value: 'help', child: Text(t('menuHelp'))),
                PopupMenuItem(value: 'fx', child: Text(fxAnimate.value ? t('fxOn') : t('fxOff'))),
                PopupMenuItem(value: 'leave', child: Text(t('leave'))),
              ],
            ),
          ],
        ),
        backgroundColor: G.bg,
        // The table texture scrolls with the board, so the rows (darkened
        // grooves over the same planks) stay cut into it.
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              // Reversed: the board starts scrolled to the bottom, where your
              // side of the table is; the opponents are above.
              reverse: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: DecoratedBox(
                  decoration: Wood.table,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!s.connected) _banner(t('reconnecting'), Icons.wifi_off, spin: true),
                            if (offline.isNotEmpty)
                              _banner(t('offlinePlayers', [offline.map((i) => g.seats[i].name).join(', ')]), Icons.wifi_off),
                            if (g.tour?.picking ?? false) TournamentPicker(session: s),
                            if (g.choosing != null && s.isNet && g.choosing != s.me)
                              _banner(t('waitChooser', [g.seats[g.choosing!].name]), Icons.hourglass_empty),
                            if (g.isSolo && g.turn == 1 && g.over == null) _banner(t('soloBotTurn'), Icons.style_outlined),
                            for (final o in opponents) ..._sideBlock(o, top: true),
                            _weather(),
                            for (final r in rowKeys) _RowView(screen: this, side: mySide, row: r),
                          ],
                        ),
                          ),
                          // Your bar is docked edge to edge on the action bar.
                          _PlayerBar(screen: this, side: mySide, docked: true),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: _actions(),
      ),
    );
  }

  List<Widget> _sideBlock(int side, {required bool top}) {
    final fold = g.isFfa;
    final open = !fold || _expanded.contains(side);
    return [
      _PlayerBar(
        screen: this,
        side: side,
        onTap: fold ? () => setState(() => _expanded.contains(side) ? _expanded.remove(side) : _expanded.add(side)) : null,
        expanded: open,
      ),
      const SizedBox(height: 4),
      if (open) for (final r in rowKeys.reversed) _RowView(screen: this, side: side, row: r),
      const SizedBox(height: 6),
    ];
  }

  Widget _banner(String text, IconData icon, {bool spin = false}) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: G.row, borderRadius: BorderRadius.circular(10), border: Border.all(color: G.gold)),
        child: Row(children: [
          spin ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(icon, color: G.gold),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ]),
      );

  Future<void> _showQr() async {
    final ip = await localIp();
    final port = s.server?.port;
    if (!mounted) return;
    showQrDialog(context, ip == null || port == null ? null : 'http://$ip:$port/');
  }

  /// A card tag was read: play the card it holds.
  Future<void> _onTag(Map<String, dynamic>? card) async {
    if (!mounted) return;
    if (card == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('nfcBlank'))));
      return;
    }
    HapticFeedback.mediumImpact();
    final type = (card['type'] ?? 'add') as String;
    // Whose card: yours online; in one-device play the player to move, or ask.
    int? side;
    if (s.isNet) {
      side = mySide;
    } else if (g.rules.enforcedTurns) {
      side = g.sideOf(g.turn);
    } else {
      side = await _pick<int>(t('nfcPickSide'), {for (var i = 0; i < g.sides.length; i++) i: g.sideName(i)});
    }
    if (side == null || !mounted) return;
    switch (type) {
      case 'add':
        final a = {...card, 'type': 'add', 'from': side, 'side': side};
        if (a['ab'] == 'spy') a['side'] = [for (var i = 0; i < g.sides.length; i++) if (i != side) i].first;
        if (a['ab'] == 'muster') {
          final res = await showMusterDialog(context, initial: const [], defaultStr: (a['str'] ?? 0) as int, row: '${a['row']}');
          if (res == null || !mounted) return;
          if (res.isNotEmpty) a['extra'] = res;
        }
        submit(a);
        if (a['ab'] == 'medic' && mounted) await runMedic(context, s, side);
      case 'horn' || 'mardroeme':
        final row = await _pick<String>(t('nfcPickRow'), {for (final r in rowKeys) r: t('row.$r')});
        if (row == null) return;
        act({'type': type, 'side': side, 'row': row}, actor: s.isNet ? s.me : seatFor(side));
      case 'decoy':
        await openAdd(side, 'melee', tab: 1);
      default:
        act(card, actor: tableActor);
    }
  }

  Future<T?> _pick<T>(String title, Map<T, String> options) => showDialog<T>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(title),
          children: [
            for (final e in options.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, e.key),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(e.value, style: const TextStyle(fontSize: 16))),
              ),
          ],
        ),
      );

  bool _chooserOpen = false;

  /// Choosing who starts is the only thing that can happen at that moment,
  /// so the chooser gets a dialog instead of a banner somewhere on the board.
  void _maybeChooser() {
    final c = g.choosing;
    if (c == null || _chooserOpen || (s.isNet && c != s.me)) return;
    _chooserOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => ListenableBuilder(
          listenable: s,
          builder: (ctx, _) {
            final who = g.choosing;
            if (who == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
              });
              return const SizedBox();
            }
            return Dialog(
              backgroundColor: G.wood,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              clipBehavior: Clip.antiAlias,
              child: DecoratedBox(
                decoration: Wood.panel(border: G.gold),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      factionGlyph(g.seats[who].faction, size: 30),
                      const SizedBox(width: 10),
                      Expanded(child: Text(t('chooseStarter'), style: G.display.copyWith(fontSize: 24))),
                    ]),
                    const SizedBox(height: 4),
                    Text(g.seats[who].name, style: const TextStyle(color: G.muted)),
                    const SizedBox(height: 16),
                    for (var i = 0; i < g.seats.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 52),
                            backgroundColor: G.row,
                            foregroundColor: G.ink,
                            side: const BorderSide(color: G.gold),
                          ),
                          onPressed: () => act({'type': 'starter', 'who': i}, actor: who),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            factionGlyph(g.seats[i].faction, size: 22),
                            const SizedBox(width: 10),
                            Text(g.seats[i].name),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ),
            );
          },
        ),
      );
      _chooserOpen = false;
      if (mounted) _maybeChooser();
    });
  }

  /// Active weather between the two halves of the table. Weather cards are
  /// played from the play-card panel.
  Widget _weather() {
    final w = g.weather;
    final on = [
      if (w['melee']!) 'melee',
      if (w['ranged']! && w['siege']!) 'storm' else ...[if (w['ranged']!) 'ranged', if (w['siege']!) 'siege'],
    ];
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openAdd(mySide, 'melee', tab: 2),
      // The rows around already leave space of their own; measured on the
      // rendered board, top 0 / bottom 10 puts the tags in the middle.
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 10),
        child: Row(children: [
          const Expanded(child: Divider(color: G.row, thickness: 2)),
          const SizedBox(width: 10),
          if (on.isEmpty)
            const Icon(Icons.wb_sunny_outlined, size: 18, color: G.muted)
          else
            for (final k in on)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Chip(
                  avatar: weatherGlyph(k, size: 16, color: G.gold),
                  label: Text(t('wx.$k'), style: const TextStyle(fontSize: 12)),
                  backgroundColor: G.frost,
                  side: const BorderSide(color: G.gold),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
          const SizedBox(width: 10),
          const Expanded(child: Divider(color: G.row, thickness: 2)),
        ]),
      ),
    );
  }

  Widget _actions() {
    final turns = g.rules.enforcedTurns;
    Widget btn(String label, VoidCallback onTap, {bool primary = false}) => Expanded(
          flex: primary ? 3 : 2,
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
    // In solo, the virtual opponent's cards are entered on its turn.
    final addSide = g.isSolo && g.turn == 1 ? 1 : mySide;
    return SafeArea(
      child: Container(
        color: G.wood,
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
        child: Row(children: [
          btn(t('playCard'), () => openAdd(addSide, 'melee'), primary: true),
          if (turns)
            btn(t('pass'), () => act({'type': 'pass'}, actor: tableActor))
          else
            btn(t('endRound'), () => act({'type': 'endRound'}, actor: s.me)),
          // Undo as an icon keeps room for the two text buttons.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: IconButton.outlined(
              tooltip: t('undo'),
              style: IconButton.styleFrom(
                minimumSize: const Size(52, 48),
                foregroundColor: G.ink,
                backgroundColor: G.wood,
                side: const BorderSide(color: G.row),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => act({'type': 'undo'}, actor: s.me),
              icon: const Icon(Icons.undo),
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> openAdd(int side, String row, {int tab = 0}) async {
    if (!s.canEdit(side)) return;
    await showAddSheet(context, session: s, side: side, row: row, tab: tab, submit: submit);
  }

  /// Sends an add/edit action; in local play the actor is a player of the
  /// side the card is played from (a spy lands on another side).
  void submit(Map<String, dynamic> a) {
    final side = a['side'] as int;
    final from = a['from'] as int? ?? side;
    act(a, actor: s.isNet ? s.me : seatFor(from));
  }

  void openCard(int side, CardValue cv) => showCardSheet(context, session: s, side: side, cardId: cv.card.id, submit: submit);
  void openGrave(int side) => showGraveSheet(context, session: s, side: side);
  void openLeader(int seat) => showLeaderSheet(context, session: s, seat: seat);
}

class _PlayerBar extends StatelessWidget {
  final _GameScreenState screen;
  final int side;
  final VoidCallback? onTap;
  final bool expanded;
  final bool docked;
  const _PlayerBar({required this.screen, required this.side, this.onTap, this.expanded = true, this.docked = false});

  @override
  Widget build(BuildContext context) {
    final g = screen.g;
    final sd = g.sides[side];
    final seats = g.seatsOn(side);
    final passed = seats.every((i) => g.seats[i].passed);
    final mine = side == screen.mySide;
    final active = g.rules.enforcedTurns && g.sideOf(g.turn) == side && g.over == null;
    final radius = docked ? const BorderRadius.vertical(top: Radius.circular(12)) : BorderRadius.circular(12);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: Wood.panel(border: active ? G.gold : Colors.transparent, docked: docked),
        child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              // Starts at the panel's left edge, in line with the leader chip
              // below; a minimum width keeps the name steady from 0 to 99.
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44),
                child: Text('${g.total(side)}', style: G.digits(42, color: mine ? G.me : G.them)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g.sideName(side),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  factionLine(
                    [for (final i in seats) g.seats[i].faction],
                    '${seats.map((i) => t('f.${g.seats[i].faction}')).join(' & ')}${passed ? ' · ${t('passedTag')}' : ''}',
                    style: TextStyle(color: passed ? G.gold : G.muted, fontSize: 13),
                  ),
                ]),
              ),
              if (g.isFfa)
                Text(t('pts', ['${sd.points}', '${g.ffaTarget}']), style: const TextStyle(color: G.gold, fontWeight: FontWeight.w700))
              else
                Semantics(
                  label: t('gems', ['${sd.gems}']),
                  child: Row(children: [
                    for (var i = 0; i < 2; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: RubyGem(lit: i < sd.gems, size: 24),
                      ),
                  ]),
                ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () => screen.openGrave(side),
                style: TextButton.styleFrom(foregroundColor: G.ink, minimumSize: const Size(44, 44)),
                child: Text(t('graveyard', ['${sd.grave.length}']), style: const TextStyle(fontSize: 13)),
              ),
              if (onTap != null) Icon(expanded ? Icons.expand_less : Icons.expand_more, color: G.muted),
            ]),
            if (seats.any((i) => g.seats[i].leader != null))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final i in seats)
                    if (g.seats[i].leader != null) _LeaderChip(screen: screen, seat: i),
                ]),
              ),
          ]),
        ),
      ),
      ),
    );
  }
}

class _LeaderChip extends StatelessWidget {
  final _GameScreenState screen;
  final int seat;
  const _LeaderChip({required this.screen, required this.seat});

  @override
  Widget build(BuildContext context) {
    final g = screen.g;
    final st = g.seats[seat];
    final ld = st.leaderDef;
    final blocked = g.leaderBlocked(seat);
    final spent = st.leaderUsed || blocked;
    final label = st.leaderLabel.isEmpty ? t('customLeader') : st.leaderLabel;
    return ActionChip(
      avatar: Icon(ld?.passive == true ? Icons.auto_awesome : Icons.workspace_premium_outlined,
          size: 18, color: spent ? G.muted : G.gold),
      label: Text(label.split(': ').last, style: TextStyle(color: spent ? G.muted : G.ink, fontSize: 13)),
      backgroundColor: G.row,
      side: BorderSide(color: spent ? Colors.transparent : G.gold.withValues(alpha: .6)),
      onPressed: () => screen.openLeader(seat),
    );
  }
}

class _RowView extends StatelessWidget {
  final _GameScreenState screen;
  final int side;
  final String row;
  const _RowView({required this.screen, required this.side, required this.row});

  @override
  Widget build(BuildContext context) {
    final g = screen.g;
    final s = screen.s;
    final values = g.rowValues(side, row);
    final sum = values.fold(0, (a, x) => a + x.value);
    final weather = g.weather[row]!;
    final sd = g.sides[side];
    final horn = sd.horn[row]!;
    final mard = sd.mardroeme[row]!;
    final editable = s.canEdit(side);
    final actor = s.isNet ? s.me : screen.seatFor(side);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        borderRadius: BorderRadius.circular(8),
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: Wood.lane(),
          child: Stack(children: [
            const Positioned.fill(child: Recess()),
            Positioned.fill(child: RowEngraving(row: row)),
            if (weather) Positioned.fill(child: WeatherFx(row: row)),
            InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: editable ? () => screen.openAdd(side, row) : null,
            onLongPress: editable ? () => screen.act({'type': 'mardroeme', 'side': side, 'row': row}, actor: actor) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 78),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                SizedBox(
                  width: 82,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Semantics(
                      label: t('row.$row'),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        rowGlyph(row, size: CardIcons.path('row.$row') != null ? 22 : 18, color: G.muted),
                        const SizedBox(width: 4),
                        Text('$sum', style: G.digits(26)),
                      ]),
                    ),
                    // With the card icons the symbol says which row it is; the name is only a fallback.
                    if (CardIcons.path('row.$row') == null)
                      Text(t('row.$row'), textAlign: TextAlign.center, style: const TextStyle(color: G.muted, fontSize: 11, height: 1.1)),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 30,
                      child: TextButton.icon(
                        onPressed: editable ? () => screen.act({'type': 'horn', 'side': side, 'row': row}, actor: actor) : null,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(44, 30),
                          // Dark backdrop so it stays visible over frost and fog.
                          backgroundColor: horn ? G.gold : const Color(0xB3120C07),
                          foregroundColor: horn ? G.cardInk : G.muted,
                          disabledForegroundColor: horn ? G.cardInk : G.muted.withValues(alpha: .5),
                          shape: StadiumBorder(side: BorderSide(color: horn ? G.gold : G.muted.withValues(alpha: .5))),
                        ),
                        icon: Opacity(opacity: horn ? 1 : .55, child: abilityGlyph('horn', size: 17)),
                        label: const Text('×2', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    if (mard)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: abilityGlyph('mardroeme', size: 16, color: G.gold),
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
                            for (final cv in values) CardChip(cv: cv, onTap: () => screen.openCard(side, cv)),
                          ]),
                  ),
                ),
              ]),
            ),
          ),
          ]),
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
        height: 74,
        padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
        decoration: BoxDecoration(
          gradient: c.hero
              ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF6E3A6), G.parchment])
              : null,
          color: c.hero ? null : G.parchment,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.hero ? const Color(0xFFB88A2A) : Colors.transparent, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black45, offset: Offset(0, 2))],
        ),
        child: Column(children: [
          Text('${cv.value}', style: G.digits(24, color: color)),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (c.hero) heroGlyph(size: 17, color: const Color(0xFF9A6F14)),
            if (c.ability != 'none') abilityGlyph(c.ability, size: 18, color: const Color(0xFF6B4A12)),
            if (c.ability == 'bond' && c.group != null)
              Text(c.group!, style: const TextStyle(color: Color(0xFF6B4A12), fontSize: 11, fontWeight: FontWeight.w700)),
          ]),
          if (c.name.isNotEmpty)
            Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: G.cardInk, fontSize: 10)),
        ]),
      ),
    );
  }
}

void showHelpSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('helpTitle'), style: G.display.copyWith(fontSize: 26)),
            const SizedBox(height: 12),
            for (final k in ['help1', 'help2', 'help3', 'help4'])
              Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(t(k), style: const TextStyle(fontSize: 15))),
            const SizedBox(height: 4),
            for (final a in abilityKeys.where((a) => a != 'none'))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  abilityGlyph(a, size: 20, color: G.gold),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t('ab.$a'), style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
              ),
            const SizedBox(height: 8),
            for (final f in factionKeys)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(right: 10), child: factionGlyph(f, size: 24)),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '${t('f.$f')}: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(text: t('fp.$f')),
                    ])),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
