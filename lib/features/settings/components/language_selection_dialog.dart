import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/language_provider.dart';
import '../../../core/ui/popups.dart';

/// Picks the app's language. On first launch it stays until Continue.
Future<void> showLanguageSheet(
  BuildContext context, {
  bool isFirstLaunch = false,
}) => showLedgerSheet<void>(
  context,
  (sheet) {
    final provider = Provider.of<LanguageProvider>(sheet);
    const languages = {
      'en': ('English', null),
      'hi': ('हिंदी', 'Hindi'),
      'hinglish': ('Hinglish', null),
    };
    return PopScaffold(
      title: popText(sheet, isFirstLaunch ? 'p_choose_language' : 'p_language'),
      closable: !isFirstLaunch,
      footer: isFirstLaunch
          ? PopButton(
              key: const ValueKey('language-continue'),
              label: popText(sheet, 'p_continue'),
              onTap: () => Navigator.pop(sheet),
            )
          : null,
      children: [
        for (final (i, entry) in languages.entries.indexed)
          PopPick(
            key: ValueKey('language-${entry.key}'),
            title: entry.value.$1,
            about: entry.value.$2,
            selected: provider.locale.languageCode == entry.key,
            divider: i > 0,
            onTap: () {
              provider.setLanguage(Locale(entry.key));
              if (!isFirstLaunch) Navigator.pop(sheet);
            },
          ),
      ],
    );
  },
  framed: true,
  dismissible: !isFirstLaunch,
);
