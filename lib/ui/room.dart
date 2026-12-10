// Host's waiting room: shows who joined, team assignment, a QR code for
// browser players, and starts the game.
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import 'game.dart';
import 'card_icons.dart';
import 'theme.dart';

class RoomScreen extends StatefulWidget {
  final Profile profile;
  final MatchRules rules;
  final String firstStarter;
  const RoomScreen({super.key, required this.profile, required this.rules, required this.firstStarter});
  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  late final RoomHost room = RoomHost(widget.profile, widget.rules, widget.firstStarter);
  bool _started = false;

  @override
  void initState() {
    super.initState();
    room.addListener(() => mounted ? setState(() {}) : null);
    room.start();
  }

  @override
  void dispose() {
    if (!_started) room.close();
    super.dispose();
  }

  void _start() {
    _started = true;
    final s = room.startGame();
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => GameScreen(session: s)));
  }

  Future<void> _qr() async {
    final ip = await localIp();
    if (!mounted) return;
    showQrDialog(context, ip == null || room.port == null ? null : 'http://$ip:${room.port}/');
  }

  @override
  Widget build(BuildContext context) {
    final team = widget.rules.mode == 'team';
    return Scaffold(
      appBar: AppBar(title: Text(t('roomTitle'), style: G.display.copyWith(fontSize: 24))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                Text(t('mode.${widget.rules.mode}'), style: G.display.copyWith(fontSize: 30)),
                const SizedBox(height: 4),
                Text(t('modeSub.${widget.rules.mode}'), style: const TextStyle(color: G.muted)),
                const SizedBox(height: 16),
                if (room.error != null) Text(t('netError', [room.error!]), style: const TextStyle(color: G.them)),
                Label(t('roomPlayers', ['${room.members.length}', '${room.max}'])),
                if (team) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t('roomTeams'), style: const TextStyle(color: G.muted, fontSize: 13))),
                for (final m in room.members)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: G.wood,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        onTap: team ? () => room.setTeam(m, 1 - m.team) : null,
                        leading: CircleAvatar(
                          backgroundColor: team ? (m.team == 0 ? G.me : G.them) : G.row,
                          child: Text(
                            team ? (m.team == 0 ? 'A' : 'B') : (m.profile.name.characters.firstOrNull ?? '?').toUpperCase(),
                            style: const TextStyle(color: G.cardInk, fontWeight: FontWeight.w700),
                          ),
                        ),
                        title: Text('${m.profile.name}${m.isHost ? ' (${t('you')})' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: factionLine(
                          [m.profile.faction],
                          [t('f.${m.profile.faction}'), if (m.profile.leader != null) leaderLabelOf(m.profile.leader, m.profile.leaderName)]
                              .join(' · '),
                          style: const TextStyle(color: G.muted),
                        ),
                      ),
                    ),
                  ),
                if (room.members.length < room.max)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(children: [
                      const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 12),
                      Expanded(child: Text(t('roomNeed'), style: const TextStyle(color: G.muted))),
                    ]),
                  ),
                const SizedBox(height: 8),
                Material(
                  color: G.row,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: G.gold)),
                  child: ListTile(
                    leading: const Icon(Icons.qr_code_2, color: G.gold, size: 32),
                    title: Text(t('qrTitle'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(t('qrSub'), style: const TextStyle(color: G.muted)),
                    onTap: _qr,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: room.canStart ? _start : null,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(t('startGame')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String leaderLabelOf(String? id, String customName) {
  if (id == 'custom') return customName.isEmpty ? t('customLeader') : customName;
  return leaderById(id)?.name ?? '';
}

void showQrDialog(BuildContext context, String? url) => showDialog(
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
