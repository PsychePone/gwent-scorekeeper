// Bottom sheets: add/edit card, card actions, graveyard.
import 'package:flutter/material.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../prefs.dart';
import 'theme.dart';

typedef Submit = void Function(Map<String, dynamic> action);

const _strengths = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 15];

GCard? _findCard(GameState g, int id) {
  for (final sd in g.sides) {
    for (final r in rowKeys) {
      for (final c in sd.rows[r]!) {
        if (c.id == id) return c;
      }
    }
  }
  return null;
}

// ---------------- Add / edit ----------------

Future<void> showAddSheet(
  BuildContext context, {
  required GameSession session,
  required int side,
  required String row,
  GCard? edit,
  int? editSide,
  required Submit submit,
}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddSheet(session: session, side: editSide ?? side, row: row, edit: edit, submit: submit),
    );

class _AddSheet extends StatefulWidget {
  final GameSession session;
  final int side;
  final String row;
  final GCard? edit;
  final Submit submit;
  const _AddSheet({required this.session, required this.side, required this.row, this.edit, required this.submit});
  @override
  State<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<_AddSheet> {
  late int side = widget.side;
  late String row = widget.edit?.row ?? widget.row;
  late int str = widget.edit?.str ?? _lastStr;
  late String ab = widget.edit?.ability ?? 'none';
  late bool hero = widget.edit?.hero ?? false;
  late final name = TextEditingController(text: widget.edit?.name ?? '');
  late final strCtrl = TextEditingController(text: '$str');

  static int _lastStr = 4;

  GameSession get s => widget.session;
  bool get editing => widget.edit != null;

  int get mySide => s.state.sideOf(s.me);

  /// In network games a spy always lands on the opponent's side.
  int get targetSide => s.isNet ? (ab == 'spy' ? 1 - mySide : mySide) : side;

  Map<String, dynamic> _action() => {
        'type': editing ? 'edit' : 'add',
        if (editing) 'id': widget.edit!.id,
        'side': targetSide,
        'row': row,
        'str': str,
        'ab': ab,
        'hero': hero,
        'name': name.text.trim(),
      };

  void _submit({bool close = true}) {
    final a = _action();
    _lastStr = str;
    widget.submit(a);
    if (!editing) Prefs.pushRecent(a);
    if (close) {
      Navigator.of(context).pop();
    } else {
      setState(() => name.clear());
    }
  }

  void _setStr(int v) => setState(() {
        str = v;
        strCtrl.text = '$v';
      });

  @override
  Widget build(BuildContext context) {
    final g = s.state;
    final recents = editing ? <Map<String, dynamic>>[] : Prefs.recents;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(editing ? t('editTitle') : t('addTitle'), style: G.display.copyWith(fontSize: 26)),
            const SizedBox(height: 10),
            if (!s.isNet) ...[
              Label(t('side')),
              Choice(options: {0: g.sideName(0), 1: g.sideName(1)}, value: side, onChanged: (v) => setState(() => side = v)),
              const SizedBox(height: 8),
            ],
            Label(t('row')),
            Choice(options: {for (final r in rowKeys) r: t('row.$r')}, value: row, onChanged: (v) => setState(() => row = v)),
            const SizedBox(height: 8),
            Label(t('strength')),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final n in _strengths)
                SizedBox(
                  width: 46,
                  height: 46,
                  child: ChoiceChip(
                    label: SizedBox(width: double.infinity, child: Text('$n', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))),
                    labelPadding: EdgeInsets.zero,
                    padding: EdgeInsets.zero,
                    selected: str == n,
                    showCheckmark: false,
                    side: BorderSide(color: str == n ? G.gold : Colors.transparent),
                    onSelected: (_) => _setStr(n),
                  ),
                ),
              SizedBox(
                width: 84,
                child: TextField(
                  controller: strCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(hintText: t('other'), isDense: true),
                  onChanged: (v) => setState(() => str = int.tryParse(v) ?? 0),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Label(t('perks')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in abilityKeys)
                ChoiceChip(
                  label: Text(t('ab.$k')),
                  selected: ab == k,
                  showCheckmark: false,
                  side: BorderSide(color: ab == k ? G.gold : Colors.transparent),
                  onSelected: (_) => setState(() => ab = k),
                ),
              FilterChip(
                label: Text(t('hero')),
                selected: hero,
                showCheckmark: false,
                side: BorderSide(color: hero ? G.gold : Colors.transparent),
                onSelected: (v) => setState(() => hero = v),
              ),
            ]),
            if (s.isNet && ab == 'spy')
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(t('spyHint'), style: const TextStyle(color: G.gold, fontSize: 13))),
            const SizedBox(height: 8),
            Label(t('nameOpt')),
            TextField(controller: name, maxLength: 24, decoration: const InputDecoration(counterText: '')),
            if (recents.isNotEmpty) ...[
              const SizedBox(height: 8),
              Label(t('recent')),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final r in recents)
                  ActionChip(
                    label: Text('${(r['name'] as String?)?.isNotEmpty == true ? r['name'] : t('card')} ${r['str']}'
                        '${r['ab'] != 'none' ? ' · ${t('ab.${r['ab']}')}' : ''}${r['hero'] == true ? ' ★' : ''}'),
                    onPressed: () {
                      final isSpy = r['ab'] == 'spy';
                      widget.submit({
                        'type': 'add',
                        'side': s.isNet ? (isSpy ? 1 - mySide : mySide) : side,
                        'row': r['row'] ?? row,
                        'str': r['str'],
                        'ab': r['ab'],
                        'hero': r['hero'],
                        'name': r['name'] ?? '',
                      });
                      Navigator.of(context).pop();
                    },
                  ),
              ]),
            ],
            const SizedBox(height: 16),
            Row(children: [
              if (!editing)
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: G.ink),
                    onPressed: () => _submit(close: false),
                    child: Text(t('addMore')),
                  ),
                ),
              if (!editing) const SizedBox(width: 10),
              Expanded(child: FilledButton(onPressed: _submit, child: Text(editing ? t('save') : t('add')))),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ---------------- Card actions ----------------

Future<void> showCardSheet(
  BuildContext context, {
  required GameSession session,
  required int pi,
  required String row,
  required int cardId,
  required Submit submit,
}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CardSheet(session: session, pi: pi, row: row, cardId: cardId, submit: submit),
    );

class _CardSheet extends StatelessWidget {
  final GameSession session;
  final int pi;
  final String row;
  final int cardId;
  final Submit submit;
  const _CardSheet({required this.session, required this.pi, required this.row, required this.cardId, required this.submit});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final g = session.state;
        final c = _findCard(g, cardId);
        if (c == null) {
          return const SizedBox(height: 80);
        }
        final value = g.rowValues(pi, c.row).firstWhere((x) => x.card.id == c.id).value;
        final mine = !session.isNet || c.owner == session.me;
        final actor = session.isNet ? session.me : c.owner;
        void act(Map<String, dynamic> a, {bool close = true}) {
          session.act(a, actor: actor);
          if (close) Navigator.of(context).pop();
        }

        final tag = cardTag(c);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(cardLabel(c), style: G.display.copyWith(fontSize: 26)),
              const SizedBox(height: 4),
              Text('${t('baseNow', ['${c.str}', '$value'])}${tag.isEmpty ? '' : ' · $tag'} · ${t('row.${c.row}')}',
                  style: const TextStyle(color: G.muted)),
              const SizedBox(height: 14),
              if (!mine)
                Text(t('readOnly'), style: const TextStyle(color: G.gold))
              else ...[
                Row(children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        showAddSheet(context, session: session, side: pi, row: c.row, edit: c, editSide: pi, submit: submit);
                      },
                      child: Text(t('edit')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: G.ink),
                      onPressed: () => act({'type': 'dup', 'id': c.id}, close: false),
                      child: Text(t('duplicate')),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: G.ink),
                  onPressed: () => act({'type': 'kill', 'id': c.id}),
                  child: Text(t('toGraveBtn')),
                ),
                const SizedBox(height: 10),
                Label(t('row')),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final r in rowKeys.where((r) => r != c.row))
                    ActionChip(
                      label: Text('→ ${t('row.$r')}'),
                      onPressed: () => act({'type': 'edit', 'id': c.id, 'row': r}),
                    ),
                ]),
                if (c.ability == 'bond' && !c.hero) ...[
                  const SizedBox(height: 10),
                  Label(t('bondGroup')),
                  Choice<String>(
                    options: {'': t('auto'), 'A': 'A', 'B': 'B', 'C': 'C'},
                    value: c.group ?? '',
                    onChanged: (v) => act({'type': 'group', 'id': c.id, 'g': v}, close: false),
                  ),
                ],
              ],
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => act({'type': 'rowScorch', 'side': pi, 'row': c.row}),
                child: Text(t('rowScorchBtn')),
              ),
            ]),
          ),
        );
      },
    );
  }
}

// ---------------- Graveyard ----------------

Future<void> showGraveSheet(BuildContext context, {required GameSession session, required int pi}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final g = session.state;
          final p = g.sides[pi];
          final canRevive = session.canEdit(pi);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                children: [
                  Text(t('graveTitle', [g.sideName(pi)]), style: G.display.copyWith(fontSize: 24)),
                  const SizedBox(height: 10),
                  if (p.grave.isEmpty) Text(t('empty'), style: const TextStyle(color: G.muted)),
                  for (var i = 0; i < p.grave.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: G.wood,
                        borderRadius: BorderRadius.circular(10),
                        child: ListTile(
                          title: Text('${cardLabel(p.grave[i])} · ${p.grave[i].str}${p.grave[i].hero ? ' ★' : ''}'),
                          subtitle: Text(
                            [t('row.${p.grave[i].row}'), cardTag(p.grave[i])].where((x) => x.isNotEmpty).join(' · '),
                            style: const TextStyle(color: G.muted),
                          ),
                          trailing: canRevive
                              ? TextButton(
                                  onPressed: () => session.act({'type': 'revive', 'side': pi, 'i': i}, actor: g.seatsOn(pi).first),
                                  child: Text(t('revive')),
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
