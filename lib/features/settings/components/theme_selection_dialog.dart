import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/theme_provider.dart';
import '../../../core/ui/popups.dart';

Future<void> showThemeSheet(BuildContext context) async {
  final provider = Provider.of<ThemeProvider>(context, listen: false);
  final mode = await pickFromList<ThemeMode>(
    context,
    title: popText(context, 'p_theme'),
    selected: provider.themeMode,
    options: {
      ThemeMode.light: (popText(context, 'theme_light'), null),
      ThemeMode.dark: (popText(context, 'theme_dark'), null),
      ThemeMode.system: (
        popText(context, 'theme_system'),
        popText(context, 'p_follows_phone'),
      ),
    },
  );
  if (mode != null) provider.setTheme(mode);
}
