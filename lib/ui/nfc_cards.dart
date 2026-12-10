import 'package:flutter/material.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../nfc.dart';
import 'sheets.dart';
import 'theme.dart';

/// "Card tags": describe a card with the usual add-card panel, then hold
/// its NFC sticker to the phone to store it there.
class NfcCardsScreen extends StatefulWidget {
  const NfcCardsScreen({super.key});
  @override
  State<NfcCardsScreen> createState() => _NfcCardsScreenState();
}

class _NfcCardsScreenState extends State<NfcCardsScreen> {
  // The panel needs a game to read rows and weather from; nothing is played.
  final _session = GameSession.local(GameState.create([Seat('', 'nr'), Seat('', 'nf')], MatchRules(mode: 'duel')));
  int _written = 0;

  /// Short description of what is being written, for the prompt and toast.
  String _describe(Map<String, dynamic> a) => switch (a['type']) {
        'add' => [
            if ('${a['name'] ?? ''}'.isNotEmpty) '${a['name']}',
            '${a['str']}',
            if (a['hero'] == true) t('hero'),
            if (a['ab'] != 'none') t('ab.${a['ab']}'),
            t('row.${a['row']}'),
          ].join(' · '),
        'weather' => t('wx.${a['k']}'),
        'scorch' => t('scorch'),
        final String k => t('ab.$k'),
        _ => '?',
      };

  Future<void> _write(Map<String, dynamic> a) async {
    final what = _describe(a);
    final dialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.nfc, size: 40, color: G.gold),
        title: Text(t('nfcHold')),
        content: Text(what, textAlign: TextAlign.center),
        actions: [TextButton(onPressed: CardTags.cancelWrite, child: Text(t('cancel')))],
      ),
    );
    final err = await CardTags.write(a);
    if (!mounted) return;
    Navigator.of(context).pop();
    await dialog;
    if (!mounted || err == 'nfcCancelled') return;
    if (err == null) setState(() => _written++);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(err == null ? t('nfcSaved', [what]) : t(err)),
      backgroundColor: err == null ? null : G.down,
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('nfcTitle'))),
        body: FutureBuilder<bool>(
          future: CardTags.enabled(),
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            return ListView(padding: const EdgeInsets.only(top: 4), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(snap.data! ? t('nfcHelp') : t('nfcOff'), style: TextStyle(color: snap.data! ? G.muted : G.down)),
              ),
              if (_written > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(t('nfcCount', ['$_written']), style: const TextStyle(color: G.gold)),
                ),
              AddCardPanel(session: _session, side: 0, row: 'melee', submit: (_) {}, program: _write),
            ]);
          },
        ),
      );
}
