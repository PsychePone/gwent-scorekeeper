// Lobby: lists players found on the same Wi-Fi, sends and answers invites.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../prefs.dart';
import 'game.dart';
import 'theme.dart';

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key});
  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  late final Lobby _lobby = Lobby(Prefs.deviceId, Prefs.nickname, Prefs.faction);
  Conn? _outgoing;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _lobby.onInvite = _onInvite;
    _lobby.addListener(() => mounted ? setState(() {}) : null);
    _lobby.start();
  }

  @override
  void dispose() {
    if (!_started) _lobby.stop();
    _outgoing?.close();
    super.dispose();
  }

  MatchRules get _rules => MatchRules(turns: Prefs.turns, nextRule: Prefs.nextRule);

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ---------- Outgoing invite (we become the guest) ----------

  Future<void> _invite(Peer peer) async {
    if (_lobby.busy) return;
    _lobby.busy = true;
    var cancelled = false;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        content: Row(children: [
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 16),
          Expanded(child: Text(t('waiting', [peer.name]))),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              _outgoing?.close();
              Navigator.of(ctx).pop();
            },
            child: Text(t('cancel')),
          ),
        ],
      ),
    );
    void closeDialog() {
      if (!cancelled && mounted) Navigator.of(context, rootNavigator: true).pop();
    }

    try {
      final ws = await WebSocket.connect('ws://${peer.host}:${peer.port}').timeout(const Duration(seconds: 6));
      final conn = _outgoing = Conn(ws);
      final it = StreamIterator(conn.messages);
      conn.send({
        't': 'hello',
        'v': protocolVersion,
        'id': Prefs.deviceId,
        'name': Prefs.nickname,
        'faction': Prefs.faction,
        'rules': _rules.toJson(),
        'first': Prefs.firstStarter,
      });
      final got = await it.moveNext().timeout(const Duration(minutes: 2), onTimeout: () => false);
      if (cancelled) return;
      final reply = got ? it.current['t'] : null;
      if (reply == 'accept' && await it.moveNext() && it.current['t'] == 'state') {
        final state = GameState.fromJson(it.current['s'] as Map<String, dynamic>);
        closeDialog();
        _start(GameSession.guest(state, conn, it));
        return;
      }
      closeDialog();
      _snack(t(reply == 'busy' ? 'busy' : 'declined', [peer.name]));
      await conn.close();
    } catch (_) {
      closeDialog();
      if (!cancelled) _snack(t('connectFail', [peer.name]));
    }
    _outgoing = null;
    _lobby.busy = false;
  }

  // ---------- Incoming invite (we become the host) ----------

  Future<void> _onInvite(Invite inv) async {
    // Browser guests have no setup screen, so the host's settings apply.
    final rules = inv.web ? _rules : inv.rules;
    final rulesText = t('inviteRules', [
      rules.turns ? t('turnsStrict') : t('turnsFree'),
      t('f.${inv.faction}'),
    ]);
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(t('inviteFrom', [inv.name])),
        content: Text(rulesText),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t('decline'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(t('accept'))),
        ],
      ),
    );
    if (ok != true || !inv.conn.isOpen) {
      inv.conn.send({'t': 'decline'});
      await inv.conn.close();
      _lobby.busy = false;
      if (ok == true) _snack(t('connectFail', [inv.name]));
      return;
    }
    // The inviter's settings apply; "me"/"opp" are from the inviter's view.
    // Host is player 0, inviter is player 1.
    final starter = inv.web
        ? switch (Prefs.firstStarter) { 'me' => 0, 'opp' => 1, _ => Random().nextInt(2) }
        : switch (inv.first) { 'me' => 1, 'opp' => 0, _ => Random().nextInt(2) };
    final state = GameState.create(
      GPlayer(Prefs.nickname, Prefs.faction),
      GPlayer(inv.name, inv.faction),
      rules,
      starter: starter,
    );
    inv.conn.send({'t': 'accept', 'name': Prefs.nickname, 'faction': Prefs.faction});
    _start(GameSession.host(state, inv.conn, _lobby.takeServer(), inv.it));
  }

  Future<void> _showQr() async {
    final ip = await localIp();
    final port = _lobby.port;
    if (!mounted) return;
    final url = (ip == null || port == null) ? null : 'http://$ip:$port/';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('qrTitle')),
        content: SizedBox(
          width: 280,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (url == null)
              Text(t('qrNoIp'))
            else ...[
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(data: url, size: 232, backgroundColor: Colors.white),
              ),
              const SizedBox(height: 12),
              SelectableText(url, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 8),
              Text(t('qrScan'), textAlign: TextAlign.center, style: const TextStyle(color: G.muted, fontSize: 13)),
            ],
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(t('close')))],
      ),
    );
  }

  void _start(GameSession s) {
    _started = true;
    _outgoing = null;
    _lobby.stop();
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => GameScreen(session: s)));
  }

  @override
  Widget build(BuildContext context) {
    final peers = _lobby.peers;
    return Scaffold(
      appBar: AppBar(title: Text(t('lobby'), style: G.display.copyWith(fontSize: 24))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                Text(t('visibleAs', ['${Prefs.nickname} · ${t('f.${Prefs.faction}')}']),
                    style: const TextStyle(color: G.muted)),
                const SizedBox(height: 12),
                Material(
                  color: G.row,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: G.gold)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: const Icon(Icons.qr_code_2, color: G.gold, size: 32),
                    title: Text(t('qrTitle'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(t('qrSub'), style: const TextStyle(color: G.muted)),
                    onTap: _showQr,
                  ),
                ),
                const SizedBox(height: 16),
                if (_lobby.error != null)
                  Text(t('netError', [_lobby.error!]), style: const TextStyle(color: G.them)),
                for (final p in peers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: G.wood,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        leading: CircleAvatar(
                          backgroundColor: G.row,
                          child: Text(p.name.isEmpty ? '?' : p.name.characters.first.toUpperCase(),
                              style: const TextStyle(color: G.gold, fontWeight: FontWeight.w700)),
                        ),
                        title: Text(p.name.isEmpty ? '?' : p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(t('f.${p.faction}'), style: const TextStyle(color: G.muted)),
                        trailing: FilledButton(onPressed: () => _invite(p), child: Text(t('invite'))),
                      ),
                    ),
                  ),
                if (peers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(children: [
                      const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3)),
                      const SizedBox(height: 16),
                      Text(t('searching'), textAlign: TextAlign.center, style: const TextStyle(color: G.muted)),
                    ]),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
