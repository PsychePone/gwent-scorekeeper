import 'package:flutter/material.dart';

import 'i18n.dart';
import 'prefs.dart';
import 'ui/card_icons.dart';
import 'ui/menu.dart';
import 'ui/theme.dart';
import 'updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.init();
  await Updater.init();
  await CardIcons.init();
  await CardFont.init();
  runApp(const GwentApp());
}

class GwentApp extends StatelessWidget {
  const GwentApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: t('appTitle'),
        debugShowCheckedModeBanner: false,
        theme: G.theme(),
        home: const MenuScreen(),
      );
}
