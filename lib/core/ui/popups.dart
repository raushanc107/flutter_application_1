/// The app's pop-ups: forms, menus, questions, pickers and message bars, in
/// the same design as the home and ledger screens.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../features/dashboard/home_icons.dart';
import '../../features/ledger/ledger_sheets.dart';
import '../../features/ledger/ledger_style.dart';
import '../localization/translations.dart';
import '../providers/language_provider.dart';

export '../../features/dashboard/home_icons.dart' show HomeIcon, HomeIcons;
export '../../features/ledger/ledger_sheets.dart' show showLedgerSheet;
export '../../features/ledger/ledger_style.dart';

const popBrand = Color(0xFF4F46E5);

/// The translated text for [key], with `{name}` style placeholders filled.
String popText(
  BuildContext context,
  String key, [
  Map<String, String> values = const {},
]) {
  var text = AppTranslations.get(
    Provider.of<LanguageProvider>(context, listen: false).locale.languageCode,
    key,
  );
  for (final entry in values.entries) {
    text = text.replaceAll('{${entry.key}}', entry.value);
  }
  return text;
}

/// SVG path data for the pop-up icons, on a 24×24 grid.
class PopIcons {
  static const close = 'M6 6l12 12M18 6L6 18';
  static const date = 'M4 6h16v14H4zM4 10h16M8 3v5M16 3v5';
  static const copy = 'M9 9h11v11H9zM5 15H4V4h11v1';
  static const time = 'M12 8v4l3 2';
  static const timeFace = (12.0, 12.0, 9.0);
  static const edit = 'M4 20h4L19 9l-4-4L4 16zM13 7l4 4';
  static const check = 'M5 12l5 5 9-10';
  static const hide =
      'M3 3l18 18M10 6a10 10 0 0 1 11 6 12 12 0 0 1-3 4M6 8a12 12 0 0 0-3 4c2 4 5 6 9 6a9 9 0 0 0 3-.5';
  static const show = 'M2 12c3-8 17-8 20 0-3 8-17 8-20 0';
  static const stop = 'M9 9h6v6H9z';
  static const play = 'M10 8l6 4-6 4z';
  static const trash = 'M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13';
  static const person = 'M4 21c0-4 4-6 8-6s8 2 8 6';
  static const star =
      'M12 4l2.5 5 5.5.8-4 3.9 1 5.5-5-2.6-5 2.6 1-5.5-4-3.9 5.5-.8z';
  static const file = 'M7 3h7l4 4v14H7zM14 3v4h4';
  static const left = 'M15 5l-7 7 7 7';
  static const right = 'M9 5l7 7-7 7';
}

/// Grab handle aside: a title with a close button, a scrolling body and a
/// footer that stays put. Show with `framed: true`.
class PopScaffold extends StatelessWidget {
  final String title;
  final Color? titleColor;
  final String? about;
  final List<Widget> children;
  final Widget? footer;
  final bool closable;

  const PopScaffold({
    super.key,
    required this.title,
    this.titleColor,
    this.about,
    required this.children,
    this.footer,
    this.closable = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final bottom = math.max(26.0, MediaQuery.viewPaddingOf(context).bottom);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 20, right: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: c.style(
                    18,
                    weight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
              if (closable)
                Semantics(
                  button: true,
                  label: popText(context, 'p_cancel'),
                  child: LedgerTap(
                    key: const ValueKey('pop-close'),
                    radius: BorderRadius.circular(19),
                    onTap: () => Navigator.pop(context),
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: Center(
                        child: HomeIcon(PopIcons.close, color: c.mute),
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(height: 38),
            ],
          ),
        ),
        if (about != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
            child: Text(about!, style: c.style(13, color: c.mute)),
          ),
        Flexible(
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, bottom),
            child: footer,
          )
        else
          SizedBox(height: bottom),
      ],
    );
  }
}

/// The wide button at the foot of a pop-up. Null [onTap] greys it out.
class PopButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;

  const PopButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color = popBrand,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: c.style(15, weight: FontWeight.w600, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

/// A filled text field.
class PopField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? icon;
  final (double, double, double)? circle;
  final Widget? trailing;
  final String? suffix;
  final TextInputType? keyboard;
  final TextInputAction? action;
  final TextCapitalization capitalization;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;
  final int? maxLength;
  final int lines;
  final bool autofocus;
  final bool private;

  const PopField({
    super.key,
    required this.controller,
    required this.hint,
    this.icon,
    this.circle,
    this.trailing,
    this.suffix,
    this.keyboard,
    this.action,
    this.capitalization = TextCapitalization.none,
    this.formatters,
    this.onChanged,
    this.focusNode,
    this.maxLength,
    this.lines = 1,
    this.autofocus = false,
    this.private = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Container(
      constraints: BoxConstraints(minHeight: lines > 1 ? 110 : 46),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: lines > 1 ? Alignment.topLeft : Alignment.center,
      decoration: BoxDecoration(
        color: c.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            HomeIcon(icon!, color: c.mute, circle: circle),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              keyboardType: keyboard,
              textInputAction: action,
              textCapitalization: capitalization,
              inputFormatters: formatters,
              onChanged: onChanged,
              maxLength: maxLength,
              minLines: lines,
              maxLines: lines > 1 ? lines + 3 : 1,
              autocorrect: !private,
              enableSuggestions: !private,
              enableIMEPersonalizedLearning: !private,
              style: c.style(15),
              cursorColor: c.accent,
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                counterText: '',
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: hint,
                hintStyle: c.style(15, color: c.mute),
              ),
            ),
          ),
          if (suffix != null) Text(suffix!, style: c.style(15, color: c.mute)),
          ?trailing,
        ],
      ),
    );
  }
}

/// The small red line under a field that needs fixing.
class PopError extends StatelessWidget {
  final String? text;

  const PopError(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 20),
      child: Text(
        text ?? '',
        textAlign: TextAlign.center,
        style: c.style(12, color: c.give),
      ),
    );
  }
}

/// A button that looks like a field, for dates and times.
class PopChip extends StatelessWidget {
  final String icon;
  final (double, double, double)? circle;
  final String label;
  final bool filled;
  final VoidCallback onTap;

  const PopChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.circle,
    this.filled = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return LedgerTap(
      onTap: onTap,
      color: c.soft,
      radius: BorderRadius.circular(14),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            HomeIcon(icon, color: c.mute, circle: circle),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: c.style(15, color: filled ? c.text : c.mute),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A title, a line about it and a switch.
class PopSwitch extends StatelessWidget {
  final String title;
  final String about;
  final bool value;
  final bool divider;

  /// Null shows the switch without letting it change.
  final ValueChanged<bool>? onChanged;

  const PopSwitch({
    super.key,
    required this.title,
    required this.about,
    required this.value,
    required this.onChanged,
    this.divider = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: LedgerLine(
        divider: divider,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        middle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: c.style(15, weight: FontWeight.w500)),
            Text(about, style: c.style(12, color: c.mute)),
          ],
        ),
        end: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 44,
          height: 26,
          padding: const EdgeInsets.all(3),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: value ? popBrand : c.soft,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: value ? popBrand : c.line,
              strokeAlign: BorderSide.strokeAlignInside,
              width: 0.01,
            ),
          ),
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: value ? Colors.white : c.mute,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice out of a few, side by side.
class PopSegments<T> extends StatelessWidget {
  final Map<T, String> values;
  final T selected;
  final ValueChanged<T> onChanged;

  const PopSegments({
    super.key,
    required this.values,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final (i, entry) in values.entries.indexed) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: GestureDetector(
                key: ValueKey('segment-${entry.key}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(entry.key),
                child: Container(
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: entry.key == selected ? c.bg : null,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    entry.value,
                    style: c.style(
                      13,
                      weight: FontWeight.w600,
                      color: entry.key == selected ? c.text : c.mute,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One choice out of a few, as pills.
class PopTags<T> extends StatelessWidget {
  final Map<T, String> values;
  final T selected;
  final ValueChanged<T> onChanged;

  const PopTags({
    super.key,
    required this.values,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in values.entries)
          LedgerTap(
            onTap: () => onChanged(entry.key),
            color: entry.key == selected ? popBrand : c.soft,
            radius: BorderRadius.circular(99),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                entry.value,
                style: c.style(
                  13,
                  weight: FontWeight.w600,
                  color: entry.key == selected ? Colors.white : c.mute,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A row of a list to pick one thing from; ticked when [selected].
class PopPick extends StatelessWidget {
  final String title;
  final String? about;
  final bool selected;
  final bool divider;
  final VoidCallback onTap;

  const PopPick({
    super.key,
    required this.title,
    required this.onTap,
    this.about,
    this.selected = false,
    this.divider = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return LedgerLine(
      divider: divider,
      onTap: onTap,
      middle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: c.style(15, weight: FontWeight.w500)),
          if (about != null) Text(about!, style: c.style(12, color: c.mute)),
        ],
      ),
      end: Text(
        selected ? '✓' : '',
        style: c.style(15, weight: FontWeight.w700, color: c.accent),
      ),
    );
  }
}

/// A picker list in its own sheet; answers the value tapped.
Future<T?> pickFromList<T>(
  BuildContext context, {
  required String title,
  required Map<T, (String, String?)> options,
  required T? selected,
}) => showLedgerSheet<T>(
  context,
  (sheet) => PopScaffold(
    title: title,
    children: [
      for (final (i, entry) in options.entries.indexed)
        PopPick(
          key: ValueKey('pick-${entry.key}'),
          title: entry.value.$1,
          about: entry.value.$2,
          selected: entry.key == selected,
          divider: i > 0,
          onTap: () => Navigator.pop(sheet, entry.key),
        ),
    ],
  ),
  framed: true,
);

/// How a button of a question looks.
enum AskStyle { main, soft, danger, plain }

typedef AskChoice<T> = ({T? value, String label, AskStyle style});

/// A question with its answers stacked; answers null when dismissed.
Future<T?> askSheet<T>(
  BuildContext context, {
  required String title,
  required String text,
  (String, String)? value,
  required List<AskChoice<T>> choices,
}) {
  return showLedgerSheet<T>(context, (sheet) {
    final c = LedgerColors.of(sheet);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Text(title, style: c.style(18, weight: FontWeight.w700)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(text, style: c.style(14, color: c.mute)),
        ),
        if (value != null)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              border: Border.symmetric(horizontal: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(value.$1, style: c.style(15, color: c.mute)),
                ),
                const SizedBox(width: 12),
                Text(value.$2, style: c.style(15, weight: FontWeight.w700)),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, choice) in choices.indexed) ...[
                if (i > 0) const SizedBox(height: 8),
                LedgerTap(
                  key: ValueKey('ask-${choice.value ?? 'cancel'}'),
                  onTap: () => Navigator.pop(sheet, choice.value),
                  color: switch (choice.style) {
                    AskStyle.main => popBrand,
                    AskStyle.plain => null,
                    _ => c.soft,
                  },
                  radius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      choice.label,
                      textAlign: TextAlign.center,
                      style: c.style(
                        15,
                        weight: FontWeight.w600,
                        color: switch (choice.style) {
                          AskStyle.main => Colors.white,
                          AskStyle.soft => c.text,
                          AskStyle.danger => c.give,
                          AskStyle.plain => c.mute,
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  });
}

typedef MenuChoice = ({
  String key,
  String icon,
  (double, double, double)? circle,
  String label,
  bool danger,
  VoidCallback onTap,
});

/// What holding an item offers to do with it.
Future<void> showMenuSheet(
  BuildContext context, {
  required String title,
  required String about,
  required List<MenuChoice> choices,
}) {
  return showLedgerSheet<void>(context, (sheet) {
    final c = LedgerColors.of(sheet);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: c.style(18, weight: FontWeight.w700),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: Text(about, style: c.style(13, color: c.mute)),
        ),
        for (final (i, choice) in choices.indexed)
          LedgerLine(
            key: ValueKey('menu-${choice.key}'),
            divider: i > 0,
            onTap: () {
              Navigator.pop(sheet);
              choice.onTap();
            },
            leading: HomeIcon(
              choice.icon,
              circle: choice.circle,
              color: choice.danger ? c.give : c.mute,
            ),
            middle: Text(
              choice.label,
              style: c.style(
                15,
                weight: FontWeight.w500,
                color: choice.danger ? c.give : null,
              ),
            ),
          ),
      ],
    );
  });
}

/// A spinner and what is being waited for.
class PopBusy extends StatelessWidget {
  final String title;
  final String text;

  const PopBusy({super.key, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: c.accent,
              backgroundColor: c.soft,
            ),
          ),
          const SizedBox(height: 16),
          Text(title, style: c.style(15, weight: FontWeight.w700)),
          Text(text, style: c.style(13, color: c.mute)),
        ],
      ),
    );
  }
}

/// Covers the screen with [PopBusy] until the returned callback is called.
VoidCallback showBusy(BuildContext context, String title, String text) {
  final navigator = Navigator.of(context, rootNavigator: true);
  Route<void>? route;
  showLedgerSheet<void>(context, (sheet) {
    route = ModalRoute.of(sheet) as Route<void>?;
    return PopBusy(title: title, text: text);
  }, dismissible: false);
  return () {
    // Removes this sheet even if something else opened above it.
    if (route?.isActive ?? false) navigator.removeRoute(route!);
  };
}

enum ToastKind { success, error, info }

OverlayEntry? _toast;

/// A short message at the bottom of the screen. It sits above everything, so
/// it shows over an open pop-up and stays when the screen behind closes.
void showToast(
  BuildContext context,
  String message, [
  ToastKind kind = ToastKind.success,
]) {
  final overlay = Overlay.of(context, rootOverlay: true);
  _toast?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _Toast(
      message: message,
      kind: kind,
      onDone: () {
        if (_toast == entry) _toast = null;
        entry.remove();
      },
    ),
  );
  _toast = entry;
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  final String message;
  final ToastKind kind;
  final VoidCallback onDone;

  const _Toast({
    required this.message,
    required this.kind,
    required this.onDone,
  });

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..forward();
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 3), () async {
      await _animation.reverse().orCancel.catchError((_) {});
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Positioned(
      left: 16,
      right: 16,
      bottom: keyboard > 0 ? keyboard + 16 : 92,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: _animation,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.25),
              end: Offset.zero,
            ).animate(_animation),
            child: Material(
              color: c.text,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: switch (widget.kind) {
                          ToastKind.success => const Color(0xFF10B981),
                          ToastKind.error => const Color(0xFFEF4444),
                          ToastKind.info => const Color(0xFF818CF8),
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.message,
                        style: c.style(
                          14,
                          weight: FontWeight.w500,
                          color: c.bg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The calendar sheet.
Future<DateTime?> pickDate(
  BuildContext context, {
  required DateTime initial,
  DateTime? first,
  DateTime? last,
}) {
  FocusScope.of(context).unfocus();
  return showLedgerSheet<DateTime>(
    context,
    (_) => _Calendar(
      initial: initial,
      first: first ?? DateTime(2000),
      last: last ?? DateTime(2101),
    ),
    framed: true,
  );
}

class _Calendar extends StatefulWidget {
  final DateTime initial, first, last;

  const _Calendar({
    required this.initial,
    required this.first,
    required this.last,
  });

  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  late DateTime _selected = widget.initial;
  late DateTime _month = DateTime(widget.initial.year, widget.initial.month);
  bool _choosingYear = false;

  Widget _arrow(String icon, String label, int by) {
    final c = LedgerColors.of(context);
    return Semantics(
      button: true,
      label: label,
      child: LedgerTap(
        radius: BorderRadius.circular(19),
        onTap: () =>
            setState(() => _month = DateTime(_month.year, _month.month + by)),
        child: SizedBox(
          width: 38,
          height: 38,
          child: Center(child: HomeIcon(icon, color: c.mute)),
        ),
      ),
    );
  }

  Widget _day(DateTime day) {
    final c = LedgerColors.of(context);
    final chosen = DateUtils.isSameDay(day, _selected);
    final allowed =
        !day.isBefore(DateUtils.dateOnly(widget.first)) &&
        !day.isAfter(widget.last);
    return Center(
      child: LedgerTap(
        key: ValueKey('day-${day.day}'),
        radius: BorderRadius.circular(19),
        color: chosen ? popBrand : null,
        onTap: allowed ? () => setState(() => _selected = day) : null,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Center(
            child: Text(
              '${day.day}',
              style: c.style(
                14,
                weight: chosen ? FontWeight.w600 : FontWeight.w400,
                color: chosen
                    ? Colors.white
                    : allowed
                    ? c.text
                    : c.line,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid() {
    final c = LedgerColors.of(context);
    final blanks = _month.weekday % 7;
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 2,
        childAspectRatio: 1.25,
        padding: EdgeInsets.zero,
        children: [
          for (final d in const ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
            Center(
              child: Text(d, style: c.style(11, color: c.mute)),
            ),
          for (var i = 0; i < blanks; i++) const SizedBox(),
          for (var d = 1; d <= days; d++)
            _day(DateTime(_month.year, _month.month, d)),
        ],
      ),
    );
  }

  Widget _years() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: SizedBox(
      height: 240,
      child: SingleChildScrollView(
        child: PopTags<int>(
          values: {
            for (var y = widget.last.year; y >= widget.first.year; y--) y: '$y',
          },
          selected: _month.year,
          onChanged: (year) => setState(() {
            _month = DateTime(year, _month.month);
            _choosingYear = false;
          }),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return PopScaffold(
      title: popText(context, 'p_date'),
      footer: PopButton(
        key: const ValueKey('date-done'),
        label: popText(context, 'p_done'),
        onTap: () => Navigator.pop(context, _selected),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              _arrow(PopIcons.left, 'Previous month', -1),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _choosingYear = !_choosingYear),
                  child: Text(
                    DateFormat('MMMM yyyy').format(_month),
                    textAlign: TextAlign.center,
                    style: c.style(15, weight: FontWeight.w600),
                  ),
                ),
              ),
              _arrow(PopIcons.right, 'Next month', 1),
            ],
          ),
        ),
        _choosingYear ? _years() : _grid(),
      ],
    );
  }
}

/// The time sheet: hour, minute and AM or PM.
Future<TimeOfDay?> pickTime(
  BuildContext context, {
  required TimeOfDay initial,
}) {
  FocusScope.of(context).unfocus();
  return showLedgerSheet<TimeOfDay>(
    context,
    (_) => _Clock(initial),
    framed: true,
  );
}

class _Clock extends StatefulWidget {
  final TimeOfDay initial;

  const _Clock(this.initial);

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late int _hour = widget.initial.hour % 12;
  late int _minute = widget.initial.minute;
  late int _period = widget.initial.hour >= 12 ? 1 : 0;

  late final _hours = FixedExtentScrollController(initialItem: _hour);
  late final _minutes = FixedExtentScrollController(initialItem: _minute);
  late final _periods = FixedExtentScrollController(initialItem: _period);

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    _periods.dispose();
    super.dispose();
  }

  Widget _wheel(
    FixedExtentScrollController controller,
    List<String> values,
    int selected,
    ValueChanged<int> onChanged,
  ) {
    final c = LedgerColors.of(context);
    return SizedBox(
      width: 76,
      height: 126,
      child: ListWheelScrollView(
        controller: controller,
        itemExtent: 42,
        diameterRatio: 100,
        physics: const FixedExtentScrollPhysics(),
        onSelectedItemChanged: (i) => setState(() => onChanged(i)),
        children: [
          for (final (i, value) in values.indexed)
            GestureDetector(
              onTap: () => controller.animateToItem(
                i,
                duration: const Duration(milliseconds: 200),
                curve: Curves.ease,
              ),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == selected ? c.soft : null,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  value,
                  style: c.style(
                    20,
                    weight: i == selected ? FontWeight.w700 : FontWeight.w400,
                    color: i == selected ? c.text : c.mute,
                    figures: true,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    return PopScaffold(
      title: popText(context, 'p_time'),
      footer: PopButton(
        key: const ValueKey('time-done'),
        label: popText(context, 'p_done'),
        onTap: () => Navigator.pop(
          context,
          TimeOfDay(hour: _hour + _period * 12, minute: _minute),
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _wheel(
                _hours,
                [for (var h = 0; h < 12; h++) two(h == 0 ? 12 : h)],
                _hour,
                (i) => _hour = i,
              ),
              const SizedBox(width: 10),
              _wheel(
                _minutes,
                [for (var m = 0; m < 60; m++) two(m)],
                _minute,
                (i) => _minute = i,
              ),
              const SizedBox(width: 10),
              _wheel(_periods, const ['AM', 'PM'], _period, (i) => _period = i),
            ],
          ),
        ),
      ],
    );
  }
}
