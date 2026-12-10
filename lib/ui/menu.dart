import 'dart:io';

import 'package:flutter/material.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../nfc.dart';
import '../prefs.dart';
import '../updater.dart';
import 'game.dart';
import 'nfc_cards.dart';
import 'setup.dart';
import 'theme.dart';

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});
  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  Release? _release;
  int? _progress;

  @override
  void initState() {
    super.initState();
    Updater.check().then((r) {
      if (mounted) setState(() => _release = r);
    });
  }

  Future<void> _update() async {
    final r = _release!;
    setState(() => _progress = 0);
    try {
      await for (final p in Updater.install(r)) {
        if (mounted) setState(() => _progress = p);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('updateFail', ['$e']))));
      }
    }
    if (mounted) setState(() => _progress = null);
  }

  void _go(SetupKind kind) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SetupScreen(kind: kind)))
      .then((_) => setState(() {}));

  bool _resuming = false;

  /// Reopens the game that was running when the app was closed.
  Future<void> _resume(Map<String, dynamic> r) async {
    setState(() => _resuming = true);
    try {
      final GameSession session = switch (r['kind']) {
        'host' => await GameSession.resumeHost(r),
        'guest' => await GameSession.resumeGuest(r),
        _ => GameSession.local(GameState.fromJson(r['state'] as Map<String, dynamic>)),
      };
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => GameScreen(session: session)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('resumeFail'))));
    }
    if (mounted) setState(() => _resuming = false);
  }

  Widget? _resumeTile() {
    final r = Prefs.resume;
    if (r == null) return null;
    try {
      final st = GameState.fromJson(r['state'] as Map<String, dynamic>);
      if (st.over != null) return null;
      return Dismissible(
        key: const ValueKey('resume'),
        onDismissed: (_) => setState(Prefs.clearResume),
        child: _MenuTile(
          icon: _resuming ? Icons.hourglass_top : Icons.replay,
          title: t('menuResume'),
          sub: t('menuResumeSub', ['${st.round}', t('mode.${st.rules.mode}')]),
          primary: true,
          onTap: _resuming ? () {} : () => _resume(r),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final nick = Prefs.nickname;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
              children: [
                const _Emblem(),
                const SizedBox(height: 18),
                Text(t('appTitle'), textAlign: TextAlign.center, style: G.display.copyWith(fontSize: 40)),
                if (nick.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('$nick · ${t('f.${Prefs.faction}')}',
                      textAlign: TextAlign.center, style: const TextStyle(color: G.muted)),
                ],
                const SizedBox(height: 28),
                if (_release != null) _updateBanner(),
                ?_resumeTile(),
                _MenuTile(
                    icon: Icons.add_circle_outline,
                    title: t('menuCreate'),
                    sub: t('menuCreateSub'),
                    primary: Prefs.resume == null,
                    onTap: () => _go(SetupKind.create)),
                _MenuTile(icon: Icons.wifi_find, title: t('menuJoin'), sub: t('menuJoinSub'), onTap: () => _go(SetupKind.join)),
                _MenuTile(icon: Icons.phone_android, title: t('menuLocal'), sub: t('menuLocalSub'), onTap: () => _go(SetupKind.local)),
                if (CardTags.supported)
                  _MenuTile(
                      icon: Icons.nfc,
                      title: t('nfcTitle'),
                      sub: t('nfcSub'),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NfcCardsScreen()))),
                _MenuTile(icon: Icons.menu_book_outlined, title: t('menuHelp'), onTap: () => showHelpSheet(context)),
                const SizedBox(height: 24),
                Text(t('version', ['${Updater.version} (${Updater.build})']),
                    textAlign: TextAlign.center, style: const TextStyle(color: G.muted, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _updateBanner() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: G.gold,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _progress == null ? _update : null,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(Icons.system_update, color: G.cardInk),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t('updateAvail', [_release!.tag]),
                        style: const TextStyle(color: G.cardInk, fontWeight: FontWeight.w700)),
                    Text(
                      _progress != null
                          ? t('updating', ['$_progress'])
                          : (Platform.isAndroid ? t('updateTap') : t('updateIos')),
                      style: const TextStyle(color: G.cardInk, fontSize: 13),
                    ),
                    if (_progress != null) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: _progress! / 100, color: G.cardInk, backgroundColor: G.parchment),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _MenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? sub;
  final bool primary;
  final VoidCallback onTap;
  const _MenuTile({required this.icon, required this.title, this.sub, this.primary = false, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: primary ? G.row : G.wood,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: primary ? G.gold : Colors.transparent),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(children: [
                Icon(icon, color: G.gold),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    if (sub != null) Text(sub!, style: const TextStyle(color: G.muted, fontSize: 13)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: G.muted),
              ]),
            ),
          ),
        ),
      );
}

/// Two crossed cards with a gold gem — drawn, no image assets.
class _Emblem extends StatelessWidget {
  const _Emblem();
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 120,
        child: Stack(alignment: Alignment.center, children: [
          for (final a in [-0.22, 0.22])
            Transform.rotate(
              angle: a,
              child: Container(
                width: 70,
                height: 98,
                decoration: BoxDecoration(
                  color: G.parchment,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFB88A2A), width: 2),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4))],
                ),
              ),
            ),
          Transform.rotate(
            angle: 0.785,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: G.gold,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: G.cardInk, width: 2),
              ),
            ),
          ),
        ]),
      );
}
