import 'dart:io';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../prefs.dart';
import '../updater.dart';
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

  void _go(bool wifi) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SetupScreen(wifi: wifi)))
      .then((_) => setState(() {}));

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
                _MenuTile(icon: Icons.wifi, title: t('menuWifi'), sub: t('menuWifiSub'), primary: true, onTap: () => _go(true)),
                _MenuTile(icon: Icons.phone_android, title: t('menuLocal'), sub: t('menuLocalSub'), onTap: () => _go(false)),
                _MenuTile(icon: Icons.menu_book_outlined, title: t('menuHelp'), onTap: () => showHelp(context)),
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

void showHelp(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('helpTitle'), style: G.display.copyWith(fontSize: 26)),
            const SizedBox(height: 12),
            for (final k in ['help1', 'help2', 'help3', 'help4'])
              Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(t(k), style: const TextStyle(fontSize: 15))),
            for (final f in ['nr', 'nf', 'st', 'mo', 'sk'])
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${t('f.$f')}: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: t('fp.$f')),
                ])),
              ),
          ]),
        ),
      ),
    );
