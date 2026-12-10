// Optional card icon images.
//
// The app ships with generic Material icons. If image files are present in
// assets/card_icons/ (PNG or WebP), they replace the matching icon. Files
// are matched by keywords in their names, so a set like
// "Tw3_gwent_close_combat.webp" works as-is, and so does "melee.png".
// Missing files simply fall back to the built-in icon.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

class CardIcons {
  static final Map<String, String> _paths = {};

  /// Keywords per icon key, checked in order against lower-case file names.
  static const _keywords = <String, List<String>>{
    // rows
    'row.melee': ['close_combat', 'melee'],
    'row.ranged': ['ranged_combat', 'ranged'],
    'row.siege': ['siege'],
    // abilities
    'ab.agile': ['agile', 'close-ranged'],
    'ab.berserker': ['berserker'],
    'ab.bond': ['tight_bond', 'bond'],
    'ab.horn': ['horn'],
    'ab.mardroeme': ['mardroeme'],
    'ab.medic': ['medic'],
    'ab.morale': ['morale'],
    'ab.muster': ['muster'],
    // Unit ability (horned skull) vs. the Scorch special card (plain skull).
    'ab.scorch': ['scorch_unit', 'scorch_row', 'row_scorch', 'scorch_close', 'scorch_ranged', 'scorch_siege', 'scorch'],
    'sp.scorch': ['scorch_special', 'scorch_card', 'scorch'],
    'ab.spy': ['spy'],
    'ab.summon': ['summon', 'avenger'],
    'ab.decoy': ['decoy', 'training_dummy', 'dummy'],
    'hero': ['hero'],
    // weather
    'wx.melee': ['biting_frost', 'frost'],
    'wx.ranged': ['impenetrable_fog', 'fog'],
    'wx.siege': ['torrential_rain'],
    'wx.storm': ['skellige_rain', 'skellige_storm', 'storm'],
    'wx.clear': ['clear_weather', 'clear'],
    // factions
    'f.nr': ['northern_realms', 'northern'],
    'f.nf': ['nilfgaard'],
    'f.st': ['scoiatael', "scoia'tael", 'scoia'],
    'f.mo': ['monsters'],
    'f.sk': ['skellige'],
  };

  /// Reads the bundled asset list once at startup.
  static Future<void> init() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final files = manifest
          .listAssets()
          .where((p) => p.startsWith('assets/card_icons/'))
          .where((p) => RegExp(r'\.(png|webp|jpg|jpeg)$', caseSensitive: false).hasMatch(p))
          .toList();
      for (final e in _keywords.entries) {
        for (final kw in e.value) {
          final hit = files.where((f) {
            final name = f.split('/').last.toLowerCase();
            // "siege" must not match "skellige_rain"; "rain" etc. are full keywords.
            if (e.key == 'wx.siege' || e.key == 'row.siege') return name.contains(kw) && !name.contains('skellige');
            if (e.key == 'f.sk') return name.contains('deck_skellige') || (name.contains(kw) && name.contains('deck'));
            if (e.key == 'row.ranged') return name.contains(kw) && !name.contains('close-ranged');
            if (e.key == 'sp.scorch' && kw == 'scorch') return name.contains(kw) && !_unitScorch.any(name.contains);
            return name.contains(kw);
          }).firstOrNull;
          if (hit != null) {
            _paths[e.key] = hit;
            break;
          }
        }
      }
    } catch (_) {}
  }

  static const _unitScorch = ['scorch_unit', 'scorch_row', 'row_scorch', 'scorch_close', 'scorch_ranged', 'scorch_siege'];

  static String? path(String key) => _paths[key];

  /// All matched files, for the browser guest.
  static Map<String, String> get all => Map.unmodifiable(_paths);
}

/// Optional number font: the first .ttf/.otf in assets/fonts/ is used for
/// card strengths and scores. Without one the serif display font stays.
class CardFont {
  static String? path;
  static String? family;

  static Future<void> init() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      path = manifest
          .listAssets()
          .where((p) => p.startsWith('assets/fonts/'))
          .where((p) => RegExp(r'\.(ttf|otf)$', caseSensitive: false).hasMatch(p))
          .firstOrNull;
      if (path == null) return;
      final loader = FontLoader('CardDigits')..addFont(rootBundle.load(path!));
      await loader.load();
      family = 'CardDigits';
    } catch (_) {
      family = null;
    }
  }
}

Widget _glyph(String key, IconData fallback, double size, Color? color) {
  final p = CardIcons.path(key);
  if (p == null) return Icon(fallback, size: size, color: color);
  return Image.asset(p, width: size * 1.25, height: size * 1.25, filterQuality: FilterQuality.medium);
}

Widget rowGlyph(String row, {double size = 18, Color? color}) => _glyph('row.$row', rowIcon(row), size, color);
Widget abilityGlyph(String ability, {double size = 18, Color? color}) =>
    _glyph('ab.$ability', abilityIcon(ability), size, color);
Widget weatherGlyph(String k, {double size = 18, Color? color}) => _glyph('wx.$k', weatherIcon(k), size, color);
/// The Scorch special card; falls back to the unit Scorch icon.
Widget specialScorchGlyph({double size = 18, Color? color}) => CardIcons.path('sp.scorch') != null
    ? _glyph('sp.scorch', Icons.dangerous_outlined, size, color)
    : _glyph('ab.scorch', Icons.dangerous_outlined, size, color);

Widget heroGlyph({double size = 18, Color? color}) => _glyph('hero', heroIcon, size, color);

/// Faction (deck) emblem; falls back to a shield icon.
Widget factionGlyph(String f, {double size = 18, Color? color}) {
  final p = CardIcons.path('f.$f');
  if (p == null) return Icon(Icons.shield_outlined, size: size, color: color);
  return Image.asset(p, width: size, height: size, filterQuality: FilterQuality.medium);
}

/// Faction emblems followed by a muted label, for subtitles.
Widget factionLine(List<String> factions, String text, {TextStyle? style, double size = 18}) => Row(children: [
      for (final f in factions) Padding(padding: const EdgeInsets.only(right: 4), child: factionGlyph(f, size: size)),
      const SizedBox(width: 2),
      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
    ]);
