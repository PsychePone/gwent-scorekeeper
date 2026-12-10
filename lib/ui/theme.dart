// Tavern-table look: dark wood, brass, parchment cards.
import 'package:flutter/material.dart';

import 'card_icons.dart';

class G {
  static const bg = Color(0xFF17120D);
  static const wood = Color(0xFF241B13);
  static const row = Color(0xFF2E2319);
  static const ink = Color(0xFFEFE3C8);
  static const muted = Color(0xFFA8957A);
  static const gold = Color(0xFFD4AB52);
  static const parchment = Color(0xFFE9DCC0);
  static const cardInk = Color(0xFF241A10);
  static const up = Color(0xFF2F7A3A);
  static const down = Color(0xFFB02A1E);
  static const frost = Color(0xFF1F3445);
  static const me = Color(0xFF5FB3B0);
  static const them = Color(0xFFD0614F);

  /// Titles: the bundled card font (assets/fonts/) if there is one, else serif.
  static TextStyle get display =>
      TextStyle(fontFamily: CardFont.family ?? 'serif', fontWeight: FontWeight.w700, color: ink, height: 1.05);
  /// Strengths and scores.
  static TextStyle digits(double size, {Color? color}) => CardFont.family == null
      ? display.copyWith(fontSize: size, color: color)
      // The card font is narrow; set it a bit larger to keep the same weight.
      : display.copyWith(fontSize: size * 1.25, height: .9, color: color);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: gold,
        onPrimary: Color(0xFF1A1209),
        secondary: me,
        surface: wood,
        onSurface: ink,
        error: them,
      ),
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      appBarTheme: const AppBarTheme(backgroundColor: bg, foregroundColor: ink, elevation: 0),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: bg, showDragHandle: true),
      dialogTheme: const DialogThemeData(backgroundColor: wood),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: bg, fontSize: 15),
        behavior: SnackBarBehavior.floating,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: row,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: wood,
        selectedColor: row,
        side: const BorderSide(color: Colors.transparent),
        labelStyle: const TextStyle(color: ink, fontSize: 14),
        // Room for the card-icon medallions next to chip labels.
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        labelPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        avatarBoxConstraints: const BoxConstraints(maxWidth: 32, maxHeight: 32),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }
}

/// Section label used on setup and in sheets.
class Label extends StatelessWidget {
  final String text;
  const Label(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 4),
        child: Text(text, style: const TextStyle(color: G.muted, fontSize: 13)),
      );
}

/// Single-choice chip row.
class Choice<T> extends StatelessWidget {
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final Widget Function(T key)? avatar;
  const Choice({super.key, required this.options, required this.value, required this.onChanged, this.avatar});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final e in options.entries)
            ChoiceChip(
              avatar: avatar?.call(e.key),
              label: Text(e.value),
              selected: e.key == value,
              showCheckmark: false,
              side: BorderSide(color: e.key == value ? G.gold : Colors.transparent),
              onSelected: (_) => onChanged(e.key),
            ),
        ],
      );
}

/// Icons standing in for the symbols printed on the cards.
IconData rowIcon(String row) => switch (row) {
      'melee' => Icons.shield_outlined,
      'ranged' => Icons.gps_fixed,
      _ => Icons.fort_outlined,
    };

IconData abilityIcon(String ability) => switch (ability) {
      'bond' => Icons.handshake_outlined,
      'morale' => Icons.add_box_outlined,
      'horn' => Icons.campaign_outlined,
      'spy' => Icons.visibility_outlined,
      'medic' => Icons.healing_outlined,
      'muster' => Icons.groups_outlined,
      'agile' => Icons.sync,
      'scorch' => Icons.local_fire_department_outlined,
      'berserker' => Icons.pets,
      'mardroeme' => Icons.spa_outlined,
      'summon' => Icons.change_circle_outlined,
      'decoy' => Icons.accessibility_new,
      _ => Icons.block,
    };

const heroIcon = Icons.star_rounded;

IconData weatherIcon(String k) => switch (k) {
      'melee' => Icons.ac_unit,
      'ranged' => Icons.foggy,
      'siege' => Icons.water_drop_outlined,
      'storm' => Icons.thunderstorm_outlined,
      _ => Icons.wb_sunny_outlined,
    };
