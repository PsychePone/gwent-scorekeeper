// Bottom sheets: add/edit card, card actions, graveyard, leader; and the
// tournament faction picker.
import 'dart:math';

import 'package:flutter/material.dart';

import '../engine.dart';
import '../i18n.dart';
import '../net.dart';
import '../prefs.dart';
import 'card_icons.dart';
import 'theme.dart';

typedef Submit = void Function(Map<String, dynamic> action);

const _strengths = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 15];

/// Side-deck presets: Summon and Berserker transformations.
const _summonPresets = {
  'summonCow': {'n': 'Bovine Defense Force', 's': 8, 'r': 'melee', 'h': false},
  'summonKambi': {'n': 'Hemdall', 's': 11, 'r': 'melee', 'h': true},
};
const _berserkPresets = {
  'berserkBig': (14, 'morale'),
  'berserkYoung': (8, 'bond'),
};

(int, String, GCard)? findCard(GameState g, int id) {
  for (var sd = 0; sd < g.sides.length; sd++) {
    for (final r in rowKeys) {
      for (final c in g.sides[sd].rows[r]!) {
        if (c.id == id) return (sd, r, c);
      }
    }
  }
  return null;
}

/// Seat acting on behalf of [side] (local play) or this device (network).
int actorFor(GameSession s, int side) => s.isNet ? s.me : s.state.seatsOn(side).first;

// ---------------- Add / edit ----------------

Future<void> showAddSheet(
  BuildContext context, {
  required GameSession session,
  required int side,
  required String row,
  GCard? edit,
  int tab = 0,
  required Submit submit,
}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddCardPanel(session: session, side: side, row: row, edit: edit, tab: tab, submit: submit),
    );

class AddCardPanel extends StatefulWidget {
  final GameSession session;
  final int side;
  final String row;
  final GCard? edit;
  final Submit submit;

  /// 0 = unit, 1 = special card, 2 = weather.
  final int tab;

  /// Card-tag mode: the panel describes a card to write to an NFC tag
  /// instead of playing it. Gets the finished action.
  final Future<void> Function(Map<String, dynamic> a)? program;
  const AddCardPanel(
      {super.key,
      required this.session,
      required this.side,
      required this.row,
      this.edit,
      this.tab = 0,
      required this.submit,
      this.program});
  @override
  State<AddCardPanel> createState() => AddCardPanelState();
}

class AddCardPanelState extends State<AddCardPanel> {
  late int tab = widget.edit != null ? 0 : widget.tab;
  bool picking = false; // decoy: choosing the unit to take back
  late int side = widget.side;
  late String row = widget.edit?.row ?? widget.row;
  late int str = widget.edit?.str ?? _lastStr;
  late String ab = widget.edit?.ability ?? 'none';
  late bool hero = widget.edit?.hero ?? false;
  late final name = TextEditingController(text: widget.edit?.name ?? '');
  late final strCtrl = TextEditingController(text: '$str');

  // Spy target (free-for-all) and side-deck settings.
  int? spySide;
  late Map<String, dynamic> summon = {...(widget.edit?.summon ?? _summonPresets['summonCow']!)};
  late final sumName = TextEditingController(text: (summon['n'] ?? '') as String);
  late final sumStr = TextEditingController(text: '${summon['s'] ?? 8}');
  late int? toStr = widget.edit?.toStr;

  // Several cards in one move: identical copies, or cards pulled by Muster.
  final List<Map<String, dynamic>> pulled = [];
  late String? toAb = widget.edit?.toAbility;

  static int _lastStr = 4;

  GameSession get s => widget.session;
  GameState get g => s.state;
  bool get editing => widget.edit != null;
  bool get programming => widget.program != null;

  /// The side the card is played from (yours; in local play, the chosen one).
  int get fromSide => s.isNet ? g.sideOf(s.me) : side;

  List<int> get opponentSides => [for (var i = 0; i < g.sides.length; i++) if (i != fromSide) i];

  int get targetSide {
    if (ab != 'spy') return fromSide;
    final opp = opponentSides;
    return spySide != null && opp.contains(spySide) ? spySide! : opp.first;
  }

  Map<String, dynamic> _action() => {
        'type': editing ? 'edit' : 'add',
        if (editing) 'id': widget.edit!.id,
        'side': targetSide,
        'from': fromSide,
        'row': row,
        'str': str,
        'ab': ab,
        'hero': hero,
        'name': name.text.trim(),
        if (ab == 'summon') 'sum': {...summon, 'n': sumName.text.trim(), 's': int.tryParse(sumStr.text) ?? 0},
        if (ab == 'berserker') ...{'ts': toStr, 'ta': toAb},
        if (!editing && ab == 'muster' && pulled.isNotEmpty) 'extra': [...pulled],
      };

  Future<void> _submit({bool close = true}) async {
    // Muster: after Add, ask which cards came from the deck and where.
    if (ab == 'muster' && !editing) {
      final res = await showMusterDialog(context, initial: const [], defaultStr: str, row: row);
      if (res == null || !mounted) return;
      pulled
        ..clear()
        ..addAll(res);
    }
    final a = _action();
    _lastStr = str;
    widget.submit(a);
    if (!editing) Prefs.pushRecent(a);
    // Medic: right after it lands, pick the unit it brings back.
    if (ab == 'medic' && !editing) await runMedic(context, s, fromSide);
    if (!mounted) return;
    if (close) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        name.clear();
        pulled.clear();
      });
    }
  }

  void _setStr(int v) => setState(() {
        str = v;
        strCtrl.text = '$v';
      });

  void _special(String type) {
    // A tag doesn't fix the row: it's chosen when the card is played.
    if (programming) {
      widget.program!({'type': type});
      return;
    }
    Navigator.of(context).pop();
    s.act({'type': type, 'side': fromSide, 'row': row}, actor: actorFor(s, fromSide));
  }

  Widget _chip(String label, Widget Function(double size, Color color) icon, bool selected, VoidCallback onTap) => ChoiceChip(
        avatar: icon(25, selected ? G.gold : G.muted),
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        side: BorderSide(color: selected ? G.gold : Colors.transparent),
        onSelected: (_) => onTap(),
      );

  void _table(Map<String, dynamic> a) {
    if (programming) {
      widget.program!(a);
      return;
    }
    Navigator.of(context).pop();
    s.act(a, actor: s.isNet ? s.me : (g.rules.enforcedTurns ? g.turn : actorFor(s, fromSide)));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!programming) Text(editing ? t('editTitle') : t('playCard'), style: G.display.copyWith(fontSize: 26)),
            const SizedBox(height: 12),
            if (!editing) ...[
              LayoutBuilder(builder: (context, box) {
                // Icons only when there is room; labels never wrap, they
                // shrink a little instead (large system font sizes).
                final icons = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) > 360;
                Widget label(String k) => FittedBox(fit: BoxFit.scaleDown, child: Text(t(k), maxLines: 1, softWrap: false));
                return SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 0, icon: icons ? const Icon(Icons.person_outline) : null, label: label('tabUnit')),
                  ButtonSegment(value: 1, icon: icons ? const Icon(Icons.auto_awesome_outlined) : null, label: label('tabSpecial')),
                  ButtonSegment(value: 2, icon: icons ? const Icon(Icons.cloud_outlined) : null, label: label('tabWeather')),
                ],
                selected: {tab},
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor: G.row,
                  selectedForegroundColor: G.gold,
                  foregroundColor: G.ink,
                  side: const BorderSide(color: G.row),
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onSelectionChanged: (v) => setState(() {
                  tab = v.first;
                  picking = false;
                }),
              );
              }),
              const SizedBox(height: 12),
            ],
            if (!s.isNet && tab != 2 && !programming) ...[
              Label(t('side')),
              Choice(
                options: {for (var i = 0; i < g.sides.length; i++) i: g.sideName(i)},
                value: side,
                onChanged: (v) => setState(() => side = v),
              ),
              const SizedBox(height: 8),
            ],
            ...switch (tab) { 1 => _specialTab(), 2 => _weatherTab(), _ => _unitTab() },
          ]),
        ),
      ),
    );
  }

  List<Widget> _unitTab() {
    final recents = editing || programming ? <Map<String, dynamic>>[] : Prefs.recents;
    return [
      Label(t('row')),
      RowGrid(value: row, onChanged: (r) => setState(() => row = r)),
      const SizedBox(height: 8),
      Label(t('strength')),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final n in _strengths)
          SizedBox(
            width: 46,
            height: 46,
            child: ChoiceChip(
              label: SizedBox(
                  width: double.infinity,
                  child: Text('$n', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))),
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
      PerkGrid(value: ab, onChanged: (k) => setState(() => ab = k)),
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
        child: Text(t('abx.$ab'), style: const TextStyle(color: G.muted, fontSize: 13)),
      ),
      _HeroToggle(value: hero, onChanged: (v) => setState(() => hero = v)),
      if (ab == 'spy') ...[
        const SizedBox(height: 8),
        if (opponentSides.length > 1) ...[
          Label(t('spyTarget')),
          Choice(
            options: {for (final o in opponentSides) o: g.sideName(o)},
            value: targetSide,
            onChanged: (v) => setState(() => spySide = v),
          ),
        ] else
          Text(t('spyHint'), style: const TextStyle(color: G.gold, fontSize: 13)),
      ],
      if (ab == 'summon') ..._summonFields(),
      if (ab == 'berserker') ..._berserkFields(),
      const SizedBox(height: 8),
      Label(t('nameOpt')),
      TextField(controller: name, maxLength: 24, decoration: const InputDecoration(counterText: '')),
      if (recents.isNotEmpty) ...[
        const SizedBox(height: 8),
        Label(t('recent')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final r in recents)
            ActionChip(
              avatar: r['hero'] == true ? heroGlyph(size: 22) : abilityGlyph((r['ab'] ?? 'none') as String, size: 22),
              label: Text('${(r['name'] as String?)?.isNotEmpty == true ? '${r['name']} ' : ''}${r['str']}'
                  '${r['extra'] != null ? ' + ${((r['extra']) as List).map((e) => e['s']).join(',')}' : ''}'),
              onPressed: () {
                final isSpy = r['ab'] == 'spy';
                widget.submit({
                  'type': 'add',
                  'side': isSpy ? opponentSides.first : fromSide,
                  'from': fromSide,
                  'row': r['row'] ?? row,
                  'str': r['str'],
                  'ab': r['ab'],
                  'hero': r['hero'],
                  'name': r['name'] ?? '',
                  if (r['extra'] != null) 'extra': r['extra'],
                });
                Navigator.of(context).pop();
              },
            ),
        ]),
      ],
      const SizedBox(height: 16),
      if (programming)
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
          icon: const Icon(Icons.nfc),
          label: Text(t('nfcWrite')),
          onPressed: () => widget.program!(_action()),
        )
      else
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
    ];
  }

  Widget _tile({required Widget icon, required String title, required String sub, bool active = false, VoidCallback? onTap}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: active ? G.frost : G.wood,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: active ? G.gold : Colors.transparent),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                // Card icon images bring their own medallion; built-in icons get one.
                icon is Image
                    ? SizedBox(width: 50, height: 50, child: FittedBox(child: icon))
                    : Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: G.parchment,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFB88A2A), width: 2),
                        ),
                        child: Center(child: icon),
                      ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                      if (active) ...[
                        const SizedBox(width: 8),
                        Text(t('activeTag'), style: const TextStyle(color: G.gold, fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ]),
                    const SizedBox(height: 2),
                    Text(sub, style: const TextStyle(color: G.muted, fontSize: 13)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );

  List<Widget> _specialTab() {
    final sd = g.sides[fromSide];
    if (picking) {
      final units = [
        for (final r in rowKeys)
          for (final cv in g.rowValues(fromSide, r))
            if (!cv.card.hero && cv.card.ability != 'decoy') cv,
      ];
      return [
        Text(t('decoyPick'), style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 12),
        if (units.isEmpty) Text(t('noUnits'), style: const TextStyle(color: G.muted)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final cv in units)
            ActionChip(
              avatar: rowGlyph(cv.card.row, size: 22),
              label: Text('${cv.card.name.isEmpty ? t('card') : cv.card.name} ${cv.value}'),
              onPressed: () => _table({'type': 'decoy', 'id': cv.card.id}),
            ),
        ]),
      ];
    }
    return [
      Label(t('onRow')),
      RowGrid(value: row, onChanged: (r) => setState(() => row = r)),
      const SizedBox(height: 12),
      _tile(
        icon: abilityGlyph('horn', size: 24, color: G.cardInk),
        title: '${t('ab.horn')} · ${t('row.$row')}',
        sub: t('sp.horn'),
        active: sd.horn[row]!,
        onTap: () => _special('horn'),
      ),
      _tile(icon: specialScorchGlyph(size: 24, color: G.cardInk), title: t('scorch'), sub: t('sp.scorch'), onTap: () => _table({'type': 'scorch'})),
      _tile(icon: abilityGlyph('decoy', size: 24, color: G.cardInk), title: t('ab.decoy'), sub: t('sp.decoy'), onTap: () => programming ? widget.program!({'type': 'decoy'}) : setState(() => picking = true)),
      _tile(
        icon: abilityGlyph('mardroeme', size: 24, color: G.cardInk),
        title: '${t('ab.mardroeme')} · ${t('row.$row')}',
        sub: t('sp.mardroeme'),
        active: sd.mardroeme[row]!,
        onTap: () => _special('mardroeme'),
      ),
    ];
  }

  List<Widget> _weatherTab() {
    final w = g.weather;
    final active = {
      'melee': w['melee']!,
      'ranged': w['ranged']!,
      'siege': w['siege']!,
      'storm': w['ranged']! && w['siege']!,
      'clear': false,
    };
    return [
      for (final k in active.keys)
        _tile(
          icon: weatherGlyph(k, size: 24, color: G.cardInk),
          title: t('wx.$k'),
          sub: t('wxd.$k'),
          active: active[k]!,
          onTap: () => _table({'type': 'weather', 'k': k}),
        ),
    ];
  }

  List<Widget> _summonFields() => [
        const SizedBox(height: 8),
        Label(t('summonPreset')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in _summonPresets.entries)
            ChoiceChip(
              label: Text(t(e.key)),
              selected: sumName.text == e.value['n'],
              showCheckmark: false,
              onSelected: (_) => setState(() {
                summon = {...e.value};
                sumName.text = e.value['n'] as String;
                sumStr.text = '${e.value['s']}';
              }),
            ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: TextField(controller: sumName, decoration: InputDecoration(hintText: t('sumName'), isDense: true))),
          const SizedBox(width: 8),
          SizedBox(
            width: 72,
            child: TextField(controller: sumStr, keyboardType: TextInputType.number, decoration: const InputDecoration(isDense: true)),
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final r in rowKeys) _chip(t('row.$r'), (sz, c) => rowGlyph(r, size: sz, color: c), summon['r'] == r, () => setState(() => summon['r'] = r)),
          FilterChip(
            avatar: heroGlyph(size: 22),
            label: Text(t('hero')),
            selected: summon['h'] == true,
            showCheckmark: false,
            onSelected: (v) => setState(() => summon['h'] = v),
          ),
        ]),
      ];

  List<Widget> _berserkFields() => [
        const SizedBox(height: 8),
        Label(t('berserkPreset')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in _berserkPresets.entries)
            ChoiceChip(
              label: Text(t(e.key)),
              selected: (toStr ?? (str <= 2 ? 8 : 14)) == e.value.$1,
              showCheckmark: false,
              onSelected: (_) => setState(() {
                toStr = e.value.$1;
                toAb = e.value.$2;
                if (e.key == 'berserkYoung' && str > 2) _setStr(2);
                if (e.key == 'berserkBig' && str <= 2) _setStr(4);
              }),
            ),
        ]),
      ];
}

// ---------------- Card actions ----------------

Future<void> showCardSheet(
  BuildContext context, {
  required GameSession session,
  required int side,
  required int cardId,
  required Submit submit,
}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CardSheet(session: session, cardId: cardId, submit: submit),
    );

class _CardSheet extends StatelessWidget {
  final GameSession session;
  final int cardId;
  final Submit submit;
  const _CardSheet({required this.session, required this.cardId, required this.submit});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final g = session.state;
        final f = findCard(g, cardId);
        if (f == null) return const SizedBox(height: 80);
        final (side, _, c) = f;
        final value = g.rowValues(side, c.row).firstWhere((x) => x.card.id == c.id).value;
        final mine = !session.isNet || c.owner == session.me;
        final mySideCard = session.canEdit(side);
        final actor = session.isNet ? session.me : c.owner;
        void act(Map<String, dynamic> a, {bool close = true}) {
          session.act(a, actor: actor);
          if (close) Navigator.of(context).pop();
        }

        final tag = cardTag(c);
        final sum = c.ability == 'summon' ? (c.summon?['n'] ?? '') as String : '';
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (c.hero) Padding(padding: const EdgeInsets.only(right: 6), child: heroGlyph(size: 24, color: G.gold)),
                if (c.ability != 'none')
                  Padding(padding: const EdgeInsets.only(right: 6), child: abilityGlyph(c.ability, color: G.gold)),
                Expanded(child: Text(cardLabel(c), style: G.display.copyWith(fontSize: 26))),
              ]),
              const SizedBox(height: 4),
              Text(
                [
                  t('baseNow', ['${c.str}', '$value']),
                  if (tag.isNotEmpty) tag,
                  t('row.${c.row}'),
                  if (sum.isNotEmpty) t('summonTo', [sum]),
                ].join(' · '),
                style: const TextStyle(color: G.muted),
              ),
              const SizedBox(height: 14),
              if (!mine)
                Text(t('readOnly'), style: const TextStyle(color: G.gold))
              else ...[
                Row(children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        showAddSheet(context, session: session, side: side, row: c.row, edit: c, submit: submit);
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
                      avatar: rowGlyph(r, size: 22),
                      label: Text(t('row.$r')),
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
              if (mySideCard && !c.hero && c.ability != 'decoy') ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  icon: abilityGlyph('decoy', size: 24),
                  onPressed: () {
                    session.act({'type': 'decoy', 'id': c.id}, actor: actorFor(session, side));
                    Navigator.of(context).pop();
                  },
                  label: Text(t('decoyBtn')),
                ),
              ],
              TextButton.icon(
                icon: abilityGlyph('scorch', size: 24),
                onPressed: () => act({'type': 'rowScorch', 'side': side, 'row': c.row}),
                label: Text(t('rowScorchBtn')),
              ),
            ]),
          ),
        );
      },
    );
  }
}

// ---------------- Graveyard ----------------

Future<void> showGraveSheet(BuildContext context, {required GameSession session, required int side}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final g = session.state;
          final sd = g.sides[side];
          final canRevive = session.canEdit(side);
          final actor = actorFor(session, side);
          final units = [for (var i = 0; i < sd.grave.length; i++) if (!sd.grave[i].hero) i];
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .75),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                children: [
                  Text(t('graveTitle', [g.sideName(side)]), style: G.display.copyWith(fontSize: 24)),
                  const SizedBox(height: 10),
                  if (canRevive && units.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: G.ink),
                        icon: const Icon(Icons.casino_outlined),
                        label: Text(t('reviveRandom')),
                        onPressed: () => session.act(
                            {'type': 'revive', 'side': side, 'i': units[Random().nextInt(units.length)]},
                            actor: actor),
                      ),
                    ),
                  if (sd.grave.isEmpty) Text(t('empty'), style: const TextStyle(color: G.muted)),
                  for (var i = 0; i < sd.grave.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: G.wood,
                        borderRadius: BorderRadius.circular(10),
                        child: ListTile(
                          leading: sd.grave[i].hero ? heroGlyph(size: 24, color: G.muted) : abilityGlyph(sd.grave[i].ability, size: 24, color: G.muted),
                          title: Text('${cardLabel(sd.grave[i])} · ${sd.grave[i].str}'),
                          subtitle: Text(
                            [t('row.${sd.grave[i].row}'), cardTag(sd.grave[i])].where((x) => x.isNotEmpty).join(' · '),
                            style: const TextStyle(color: G.muted),
                          ),
                          trailing: canRevive && !sd.grave[i].hero
                              ? TextButton(
                                  onPressed: () => session.act({'type': 'revive', 'side': side, 'i': i}, actor: actor),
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

// ---------------- Leader ----------------

Future<void> showLeaderSheet(BuildContext context, {required GameSession session, required int seat}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final g = session.state;
          final st = g.seats[seat];
          final ld = st.leaderDef;
          final blocked = g.leaderBlocked(seat);
          final mine = !session.isNet || seat == session.me;
          final usable = mine && ld != null && !ld.passive && !st.leaderUsed && !blocked;
          void use([Map<String, dynamic> extra = const {}]) {
            session.act({'type': 'leader', ...extra}, actor: seat);
            Navigator.of(context).pop();
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(st.leaderLabel.isEmpty ? t('customLeader') : st.leaderLabel, style: G.display.copyWith(fontSize: 24)),
                const SizedBox(height: 4),
                Text('${st.name} · ${t('f.${st.faction}')}', style: const TextStyle(color: G.muted)),
                const SizedBox(height: 12),
                if (ld != null) Text(t('ldd.${ld.id}'), style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 12),
                if (blocked)
                  Text(t('leaderBlockedTag'), style: const TextStyle(color: G.them))
                else if (ld?.passive == true)
                  Text(t('leaderPassiveTag'), style: const TextStyle(color: G.gold))
                else if (st.leaderUsed)
                  Text(t('leaderUsedTag'), style: const TextStyle(color: G.muted)),
                if (usable) ...[
                  const SizedBox(height: 8),
                  if (ld.kind == 'weather' && ld.arg == 'any') ...[
                    Label(t('pickWeather')),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final r in rowKeys) FilledButton(onPressed: () => use({'k': r}), child: Text(t('wx.$r'))),
                    ]),
                  ] else
                    FilledButton.icon(icon: const Icon(Icons.bolt), onPressed: use, label: Text(t('useLeader'))),
                ],
              ]),
            ),
          );
        },
      ),
    );

// ---------------- Tournament ----------------

/// Faction (and leader) pick between tournament games.
class TournamentPicker extends StatelessWidget {
  final GameSession session;
  const TournamentPicker({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    final g = session.state;
    final tour = g.tour!;
    final waiting = [for (var i = 0; i < 2; i++) if (tour.picks[i] == null) g.seats[i].name];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: G.row, borderRadius: BorderRadius.circular(10), border: Border.all(color: G.gold)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('pickTitle', ['${tour.game + 1}']), style: G.display.copyWith(fontSize: 22)),
        const SizedBox(height: 8),
        for (var seat = 0; seat < 2; seat++)
          if (tour.picks[seat] == null && (!session.isNet || seat == session.me)) ...[
            Text(t('pickFor', [g.seats[seat].name]), style: const TextStyle(fontWeight: FontWeight.w700)),
            if (tour.wonWith[seat].isNotEmpty)
              Text(t('pickLocked', [tour.wonWith[seat].map((f) => t('f.$f')).join(', ')]),
                  style: const TextStyle(color: G.muted, fontSize: 12)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in tour.allowed(seat, g.seats[seat].faction))
                FilledButton.tonal(
                  onPressed: () {
                    // Same deck, same leader: reuse the leader remembered for it.
                    final opp = !session.isNet && seat == 1;
                    session.act({
                      'type': 'pickFaction',
                      'f': f,
                      'ld': Prefs.leaderFor(f, opp: opp),
                      'ldn': Prefs.leaderNameFor(f, opp: opp),
                    }, actor: seat);
                  },
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    factionGlyph(f, size: 22),
                    const SizedBox(width: 8),
                    Text(t('f.$f')),
                  ]),
                ),
            ]),
            const SizedBox(height: 10),
          ],
        if (waiting.isNotEmpty) Text(t('waitPick', [waiting.join(', ')]), style: const TextStyle(color: G.muted)),
      ]),
    );
  }
}

// ---------------- Perks ----------------

/// Options as a grid of medallion tiles: the card icon with its name underneath.
class IconGrid extends StatelessWidget {
  final List<String> keys;
  final String value;
  final ValueChanged<String> onChanged;
  final Widget Function(String key, double size, Color color) icon;
  final String Function(String key) label;
  final int columns;
  const IconGrid({
    super.key,
    required this.keys,
    required this.value,
    required this.onChanged,
    required this.icon,
    required this.label,
    this.columns = 4,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 6.0;
        final w = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final k in keys)
            SizedBox(
              width: w,
              child: Material(
                color: k == value ? G.row : G.wood,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: k == value ? G.gold : Colors.transparent, width: 1.5),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onChanged(k),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                    child: Column(children: [
                      SizedBox(
                        height: 42,
                        child: Center(child: icon(k, 34, k == value ? G.gold : G.muted)),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label(k),
                          maxLines: 1,
                          style: TextStyle(fontSize: 12, fontWeight: k == value ? FontWeight.w700 : FontWeight.w500),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]);
      });
}

/// Abilities, four per row.
class PerkGrid extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const PerkGrid({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => IconGrid(
        keys: abilityKeys,
        value: value,
        onChanged: onChanged,
        icon: (k, sz, c) => abilityGlyph(k, size: sz, color: c),
        label: (k) => t('ab.$k'),
      );
}

/// The three rows side by side.
class RowGrid extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const RowGrid({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => IconGrid(
        keys: rowKeys,
        value: value,
        onChanged: onChanged,
        columns: 3,
        icon: (k, sz, c) => rowGlyph(k, size: sz, color: c),
        label: (k) => t('row.$k'),
      );
}

/// Hero is combined with any ability, so it is a switch of its own.
class _HeroToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const _HeroToggle({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Material(
        color: value ? G.row : G.wood,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: value ? G.gold : Colors.transparent, width: 1.5),
        ),
        child: SwitchListTile(
          value: value,
          onChanged: onChanged,
          secondary: heroGlyph(size: 30, color: value ? G.gold : G.muted),
          title: Text(t('hero'), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(t('heroHint'), style: const TextStyle(color: G.muted, fontSize: 12)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
}

// ---------------- Medic ----------------

/// After a Medic is played: lets the player revive a unit from [side]'s
/// graveyard, and keeps going while the revived unit is itself a Medic.
Future<void> runMedic(BuildContext context, GameSession s, int side) async {
  for (var guard = 0; guard < 10; guard++) {
    // A guest's own Add reaches the host first; give the state a moment.
    if (s.isNet) await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!context.mounted) return;
    final g = s.state;
    final grave = g.sides[side].grave;
    final units = [for (var i = 0; i < grave.length; i++) if (!grave[i].hero) i];
    if (units.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t('medicEmpty'))));
      return;
    }
    // Emhyr, Invader of the North: the revived unit is random.
    final random = g.leaderActive('nf_invader');
    final pick = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              abilityGlyph('medic', color: G.gold, size: 30),
              const SizedBox(width: 10),
              Expanded(child: Text(t('medicTitle'), style: G.display.copyWith(fontSize: 24))),
            ]),
            const SizedBox(height: 6),
            Text(t('medicHelp'), style: const TextStyle(color: G.muted)),
            const SizedBox(height: 14),
            if (random)
              FilledButton(onPressed: () => Navigator.pop(ctx, units.first), child: Text(t('reviveRandom')))
            else
              for (final i in units)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: G.wood,
                    borderRadius: BorderRadius.circular(12),
                    child: ListTile(
                      onTap: () => Navigator.pop(ctx, i),
                      leading: rowGlyph(grave[i].row, size: 30),
                      title: Text(grave[i].name.isEmpty ? t('row.${grave[i].row}') : grave[i].name,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(grave[i].ability == 'none' ? '' : t('ab.${grave[i].ability}'),
                          style: const TextStyle(color: G.muted)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (grave[i].ability != 'none') abilityGlyph(grave[i].ability, size: 26),
                        const SizedBox(width: 10),
                        Text('${grave[i].str}', style: G.digits(24)),
                      ]),
                    ),
                  ),
                ),
            const SizedBox(height: 4),
            OutlinedButton(onPressed: () => Navigator.pop(ctx), child: Text(t('medicSkip'))),
          ]),
        ),
      ),
    );
    if (pick == null) return;
    final chain = !random && grave[pick].ability == 'medic';
    s.act({'type': 'revive', 'side': side, 'i': pick}, actor: actorFor(s, side));
    if (!chain) return;
  }
}

// ---------------- Muster ----------------

/// "3× 4 close combat, 1× 5 siege"
String musterSummary(List<Map<String, dynamic>> cards) {
  final parts = <String>[];
  for (final r in rowKeys) {
    final byStr = <int, int>{};
    for (final c in cards.where((c) => c['r'] == r)) {
      byStr[c['s'] as int] = (byStr[c['s'] as int] ?? 0) + 1;
    }
    if (byStr.isEmpty) continue;
    parts.add('${byStr.entries.map((e) => '${e.value}× ${e.key}').join(', ')} · ${t('row.$r')}');
  }
  return parts.join('   ');
}

/// Dialog for the cards a Muster card pulls from the deck, row by row.
Future<List<Map<String, dynamic>>?> showMusterDialog(BuildContext context,
        {required List<Map<String, dynamic>> initial, required int defaultStr, required String row}) =>
    showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MusterSheet(initial: initial, defaultStr: defaultStr, row: row),
    );

class _MusterSheet extends StatefulWidget {
  final List<Map<String, dynamic>> initial;
  final int defaultStr;

  /// Row of the Muster card itself; its lane is listed first.
  final String row;
  const _MusterSheet({required this.initial, required this.defaultStr, required this.row});
  @override
  State<_MusterSheet> createState() => _MusterSheetState();
}

class _MusterSheetState extends State<_MusterSheet> {
  late final List<Map<String, dynamic>> cards = [for (final c in widget.initial) {...c}];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            abilityGlyph('muster', color: G.gold),
            const SizedBox(width: 10),
            Expanded(child: Text(t('musterTitle'), style: G.display.copyWith(fontSize: 26))),
          ]),
          const SizedBox(height: 6),
          Text(t('musterHelp'), style: const TextStyle(color: G.muted)),
          const SizedBox(height: 12),
          for (final r in [widget.row, ...rowKeys.where((r) => r != widget.row)]) _lane(r),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: G.ink),
                onPressed: cards.isEmpty ? null : () => setState(cards.clear),
                child: Text(t('clear')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(cards),
                child: Text(cards.isEmpty ? t('musterSkip') : t('musterAddAll', ['${cards.length + 1}'])),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _lane(String r) {
    final here = [for (var i = 0; i < cards.length; i++) if (cards[i]['r'] == r) i];
    final sum = here.fold<int>(0, (a, i) => a + (cards[i]['s'] as int));
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: G.wood, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          rowGlyph(r, size: 20, color: G.gold),
          const SizedBox(width: 8),
          Expanded(child: Text(t('row.$r'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          if (here.isNotEmpty) Text('${here.length} · Σ $sum', style: const TextStyle(color: G.gold)),
        ]),
        if (here.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final i in here)
              InputChip(
                label: Text('${cards[i]['s']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                backgroundColor: G.parchment,
                labelStyle: const TextStyle(color: G.cardInk),
                deleteIconColor: G.cardInk,
                onDeleted: () => setState(() => cards.removeAt(i)),
              ),
          ]),
        ],
        const SizedBox(height: 10),
        Row(children: [
          const Icon(Icons.add_circle_outline, size: 16, color: G.muted),
          const SizedBox(width: 6),
          Text(t('musterStr'), style: const TextStyle(color: G.muted, fontSize: 13)),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          // Plain "add one" buttons; a badge shows how many of that strength
          // are already in this row, so nothing looks pre-selected.
          for (final n in _strengths.where((n) => n > 0))
            Badge(
              isLabelVisible: here.any((i) => cards[i]['s'] == n),
              label: Text('${here.where((i) => cards[i]['s'] == n).length}'),
              backgroundColor: G.gold,
              textColor: G.cardInk,
              offset: const Offset(4, -4),
              child: SizedBox(
                width: 46,
                height: 40,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: G.ink,
                    side: const BorderSide(color: G.row),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => setState(() => cards.add({'s': n, 'r': r})),
                  child: Text('$n', style: G.digits(18)),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}
