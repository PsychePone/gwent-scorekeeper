// Guest: browse games on the Wi-Fi, join one and wait for the host to
// start it.
import 'package:flutter/material.dart';

import '../i18n.dart';
import '../net.dart';
import '../prefs.dart';
import 'game.dart';
import 'room.dart' show leaderLabelOf;
import 'card_icons.dart';
import 'theme.dart';

class JoinScreen extends StatefulWidget {
  final Profile profile;
  const JoinScreen({super.key, required this.profile});
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  late final RoomBrowser _browser = RoomBrowser(Prefs.deviceId);
  JoinedRoom? _room;
  RoomInfo? _joining;

  @override
  void initState() {
    super.initState();
    _browser.addListener(() => mounted ? setState(() {}) : null);
    _browser.start();
  }

  @override
  void dispose() {
    _browser.stop();
    _room?.leave();
    super.dispose();
  }

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _join(RoomInfo info) async {
    setState(() => _joining = info);
    try {
      final room = await JoinedRoom.join(info.host, info.port, widget.profile);
      if (!mounted) {
        room.leave();
        return;
      }
      room.addListener(() => mounted ? setState(() {}) : null);
      setState(() => _room = room);
      final session = await room.waitForStart();
      if (!mounted) return;
      if (session == null) {
        _snack(t(switch (room.reason) { 'full' => 'roomFull', 'started' => 'roomStarted', _ => 'roomClosed' }));
        setState(() {
          _room = null;
          _joining = null;
        });
        return;
      }
      _room = null;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => GameScreen(session: session)));
    } catch (_) {
      if (!mounted) return;
      _snack(t('connectFail', [info.hostName]));
      setState(() {
        _room = null;
        _joining = null;
      });
    }
  }

  void _cancel() {
    _room?.leave();
    setState(() {
      _room = null;
      _joining = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _room == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(t('rooms'), style: G.display.copyWith(fontSize: 24))),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _room != null || _joining != null ? _waiting() : _list(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _list() {
    final rooms = _browser.rooms;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Text(t('visibleAs', ['${widget.profile.name} · ${t('f.${widget.profile.faction}')}']), style: const TextStyle(color: G.muted)),
        const SizedBox(height: 16),
        if (_browser.error != null) Text(t('netError', [_browser.error!]), style: const TextStyle(color: G.them)),
        for (final r in rooms)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: G.wood,
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading: const Icon(Icons.style_outlined, color: G.gold, size: 30),
                title: Text(r.hostName.isEmpty ? '?' : r.hostName, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(t('mode.${r.mode}'), style: const TextStyle(color: G.muted)),
                trailing: FilledButton(onPressed: () => _join(r), child: Text(t('join'))),
              ),
            ),
          ),
        if (rooms.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(children: [
              const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3)),
              const SizedBox(height: 16),
              Text(t('searchingRooms'), textAlign: TextAlign.center, style: const TextStyle(color: G.muted)),
            ]),
          ),
      ],
    );
  }

  Widget _waiting() {
    final room = _room;
    final claim = room?.claimSeats;
    if (claim != null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(t('claimTitle'), style: G.display.copyWith(fontSize: 30)),
          const SizedBox(height: 8),
          Text(t('claimHelp'), style: const TextStyle(color: G.muted)),
          const SizedBox(height: 16),
          for (final c in claim)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: G.wood,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  leading: factionGlyph('${c['faction']}', size: 32),
                  title: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    [t('f.${c['faction']}'), if (c['online'] == true) t('connectedTag')].join(' · '),
                    style: const TextStyle(color: G.muted),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => room!.claim(c['seat'] as int),
                ),
              ),
            ),
        ],
      );
    }
    final host = room?.members.where((m) => m['host'] == true).firstOrNull;
    final hostName = (host?['name'] ?? _joining?.hostName ?? '?') as String;
    final team = room?.mode == 'team';
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Text(t('mode.${room?.mode ?? _joining?.mode ?? 'duel'}'), style: G.display.copyWith(fontSize: 30)),
        const SizedBox(height: 12),
        Row(children: [
          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Expanded(child: Text(t('waitHost', [hostName]))),
        ]),
        const SizedBox(height: 16),
        for (final m in room?.members ?? const <Map<String, dynamic>>[])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: G.wood,
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: team ? (m['team'] == 0 ? G.me : G.them) : G.row,
                  child: Text(team ? (m['team'] == 0 ? 'A' : 'B') : '${m['name']}'.characters.first.toUpperCase(),
                      style: const TextStyle(color: G.cardInk, fontWeight: FontWeight.w700)),
                ),
                title: Text(
                  '${m['name']}${m['id'] == Prefs.deviceId ? ' (${t('you')})' : ''}${m['host'] == true ? ' · ${t('hostTag')}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: factionLine(
                  ['${m['faction']}'],
                  [t('f.${m['faction']}'), if (m['ld'] != null) leaderLabelOf(m['ld'] as String?, (m['ldn'] ?? '') as String)].join(' · '),
                  style: const TextStyle(color: G.muted),
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: _cancel, child: Text(t('cancel'))),
      ],
    );
  }
}
