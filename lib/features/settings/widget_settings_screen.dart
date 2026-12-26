import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/widgets/widget_settings.dart';
import '../../core/ui/page.dart';
import '../../core/ui/popups.dart';

class WidgetSettingsScreen extends StatelessWidget {
  const WidgetSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final widgets = Provider.of<WidgetSettings>(context);
    String t(String key) => popText(context, key);

    return PageScaffold(
      title: t('w_title'),
      children: [
        PageGroup(t('w_group'), [
          PopSwitch(
            key: const ValueKey('settings-hide-amounts'),
            title: t('w_hide'),
            about: t('w_hide_about'),
            value: widgets.hidden,
            onChanged: widgets.setHidden,
          ),
        ]),
      ],
    );
  }
}
