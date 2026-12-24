/// A full screen in the same design as the home and ledger screens: a back
/// button and title over rows with dividers.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'popups.dart';

/// Line icons of the settings screens, on a 24×24 grid.
class PageIcons {
  static const back = 'M15 5l-7 7 7 7';
  static const bell = 'M5 17h14l-2-3V10l-2-4-3-1-3 1-2 4v4zM10 20h4';
  static const go = 'M9 5l7 7-7 7';
  static const out = 'M8 16l9-9M9 7h8v8';
  static const language =
      'M3 6h10M8 4v2M11 6c-1 5-4 8-8 9M5 10c1 2 4 4 7 5M13 20l4-9 4 9M14.5 17h5';
  static const theme = 'M12 3a9 9 0 1 0 0 18zM12 3a9 9 0 0 1 0 18';
  static const reports = 'M5 20v-8M12 20V4M19 20v-5';
  static const card = 'M3 6h18v12H3zM3 10h18';
  static const cloud =
      'M7 18a4 4 0 0 1-.5-8A6 6 0 0 1 18 11a3.5 3.5 0 0 1-.5 7z';
  static const down = 'M12 4v11M7 11l5 5 5-5M5 20h14';
  static const up = 'M12 16V5M7 9l5-5 5 5M5 20h14';
  static const message = 'M4 5h16v11H9l-5 4z';
  static const trash = 'M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13';
  static const info = 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M12 11v5M12 8h.01';
  static const shield = 'M12 3l8 3v6c0 5-4 8-8 9-4-1-8-4-8-9V6z';
  static const help =
      'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.3-1 .9-1 1.7M12 17h.01';
  static const restore = 'M4 12a8 8 0 1 0 3-6L4 8M4 4v4h4M12 8v4l3 2';
}

class PageScaffold extends StatefulWidget {
  final String title;
  final List<Widget> children;

  /// Held at the foot of the screen while the rest is short.
  final Widget? foot;

  /// A button that floats over the bottom corner.
  final Widget? floating;

  const PageScaffold({
    super.key,
    required this.title,
    required this.children,
    this.foot,
    this.floating,
  });

  @override
  State<PageScaffold> createState() => _PageScaffoldState();
}

class _PageScaffoldState extends State<PageScaffold> {
  bool _scrolled = false;

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final inset = MediaQuery.viewPaddingOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final below =
        math.max(40.0, inset.bottom) + (widget.floating == null ? 0 : 66);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        floatingActionButton: widget.floating,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.fromLTRB(
                  12,
                  math.max(22, inset.top),
                  12,
                  8,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: _scrolled ? c.line : c.line.withValues(alpha: 0),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: popText(context, 'back'),
                      child: LedgerTap(
                        key: const ValueKey('page-back'),
                        radius: BorderRadius.circular(19),
                        onTap: () => Navigator.maybePop(context),
                        child: SizedBox(
                          width: 38,
                          height: 38,
                          child: Center(
                            child: HomeIcon(PageIcons.back, color: c.text),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: c.style(17, weight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    final scrolled = n.metrics.pixels > 4;
                    if (n.depth == 0 && scrolled != _scrolled) {
                      setState(() => _scrolled = scrolled);
                    }
                    return false;
                  },
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: CustomScrollView(
                      slivers: [
                        SliverList.list(children: widget.children),
                        // The space below goes with the foot, so that a short
                        // screen does not scroll to show it.
                        if (widget.foot != null)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: EdgeInsets.only(bottom: below),
                                child: widget.foot,
                              ),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: EdgeInsets.only(bottom: below),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A section heading with its rows.
class PageGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const PageGroup(this.title, this.children, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Text(
            title,
            style: c.style(12, weight: FontWeight.w600, color: c.mute),
          ),
        ),
        for (final (i, child) in children.indexed)
          if (i == 0)
            child
          else
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: child,
            ),
      ],
    );
  }
}

/// An icon, a title, and what it is set to or where it leads.
class PageRow extends StatelessWidget {
  final String icon;
  final String title;
  final String? about;
  final String? value;

  /// The mark at the end: [PageIcons.go], [PageIcons.out] or none.
  final String? mark;
  final bool danger;
  final VoidCallback? onTap;

  /// A circle drawn with [icon].
  final (double, double, double)? circle;

  const PageRow({
    super.key,
    required this.icon,
    this.circle,
    required this.title,
    this.about,
    this.value,
    this.mark = PageIcons.go,
    this.danger = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return LedgerTap(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            HomeIcon(icon, color: danger ? c.give : c.mute, circle: circle),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: c.style(
                      15,
                      weight: FontWeight.w500,
                      color: danger ? c.give : null,
                    ),
                  ),
                  if (about != null)
                    Text(about!, style: c.style(12, color: c.mute)),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 14),
              Text(value!, style: c.style(13, color: c.mute)),
            ],
            if (mark != null) ...[
              const SizedBox(width: 8),
              HomeIcon(mark!, color: c.mute, size: 16),
            ],
          ],
        ),
      ),
    );
  }
}
