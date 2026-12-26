import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Colours, type and icons of the ledger design.
class LedgerColors {
  final Color bg, text, mute, line, soft, get, give, warn, accent;

  const LedgerColors._({
    required this.bg,
    required this.text,
    required this.mute,
    required this.line,
    required this.soft,
    required this.get,
    required this.give,
    required this.warn,
    required this.accent,
  });

  static const light = LedgerColors._(
    bg: Color(0xFFFFFFFF),
    text: Color(0xFF111827),
    mute: Color(0xFF8A93A3),
    line: Color(0xFFEEF0F4),
    soft: Color(0xFFF5F6F9),
    get: Color(0xFF059669),
    give: Color(0xFFDC2626),
    warn: Color(0xFFB45309),
    accent: Color(0xFF4F46E5),
  );

  static const dark = LedgerColors._(
    bg: Color(0xFF0E1420),
    text: Color(0xFFF3F4F6),
    mute: Color(0xFF8590A5),
    line: Color(0xFF1D2535),
    soft: Color(0xFF171F2E),
    get: Color(0xFF34D399),
    give: Color(0xFFF87171),
    warn: Color(0xFFFBBF24),
    accent: Color(0xFFA5B4FC),
  );

  /// The phone's own bars at the top and bottom, in the screen's colour.
  /// Without this Android tints the top one grey.
  SystemUiOverlayStyle get systemBars {
    final icons = this == dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarIconBrightness: icons,
      // iOS names the bar's own brightness, not the icons'.
      statusBarBrightness: this == dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: bg,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarDividerColor: bg,
    );
  }

  static LedgerColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  Color amount(String type) => type == 'GAVE' ? give : get;

  TextStyle style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
    double height = 1.4,
    double spacing = 0,
    bool figures = false,
    TextDecoration? decoration,
  }) => TextStyle(
    inherit: false,
    // The system font, which is what the design uses on Apple devices.
    fontFamily: defaultTargetPlatform == TargetPlatform.iOS
        ? (size >= 20 ? 'CupertinoSystemDisplay' : 'CupertinoSystemText')
        : 'Roboto',
    fontSize: size,
    fontWeight: weight,
    color: color ?? text,
    height: height,
    letterSpacing: spacing,
    leadingDistribution: TextLeadingDistribution.even,
    textBaseline: TextBaseline.alphabetic,
    fontFeatures: figures ? const [FontFeature.tabularFigures()] : null,
    decoration: decoration ?? TextDecoration.none,
    decorationColor: color ?? text,
  );
}

enum LedgerIcon { back, remind, export, chevron, receipt, down, history }

/// The design's line icons, drawn on a 24×24 grid.
class LedgerIconView extends StatelessWidget {
  final LedgerIcon icon;
  final Color color;
  final double size;
  final double stroke;

  const LedgerIconView(
    this.icon, {
    super.key,
    required this.color,
    this.size = 20,
    this.stroke = 1.8,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _IconPainter(icon, color, stroke),
  );
}

class _IconPainter extends CustomPainter {
  final LedgerIcon icon;
  final Color color;
  final double stroke;

  _IconPainter(this.icon, this.color, this.stroke);

  Path _path() {
    final p = Path();
    switch (icon) {
      case LedgerIcon.back:
        p
          ..moveTo(15, 5)
          ..relativeLineTo(-7, 7)
          ..relativeLineTo(7, 7);
      case LedgerIcon.remind:
        p
          ..moveTo(21, 11.5)
          ..arcToPoint(
            const Offset(8.4, 18.9),
            radius: const Radius.circular(8.5),
          )
          ..lineTo(3, 20)
          ..relativeLineTo(1.2, -5)
          ..arcToPoint(
            const Offset(21, 11.5),
            radius: const Radius.circular(8.5),
            largeArc: true,
          )
          ..close();
      case LedgerIcon.export:
        p
          ..moveTo(12, 15)
          ..lineTo(12, 4)
          ..moveTo(8, 8)
          ..relativeLineTo(4, -4)
          ..relativeLineTo(4, 4)
          ..moveTo(5, 14)
          ..relativeLineTo(0, 5)
          ..relativeLineTo(14, 0)
          ..relativeLineTo(0, -5);
      case LedgerIcon.chevron:
        p
          ..moveTo(6, 9)
          ..relativeLineTo(6, 6)
          ..relativeLineTo(6, -6);
      case LedgerIcon.receipt:
        p
          ..moveTo(6, 3)
          ..relativeLineTo(12, 0)
          ..relativeLineTo(0, 18)
          ..relativeLineTo(-3, -2)
          ..relativeLineTo(-3, 2)
          ..relativeLineTo(-3, -2)
          ..relativeLineTo(-3, 2)
          ..close()
          ..moveTo(9, 8)
          ..relativeLineTo(6, 0)
          ..moveTo(9, 12)
          ..relativeLineTo(6, 0);
      case LedgerIcon.history:
        p
          ..moveTo(3.5, 12)
          ..arcToPoint(
            const Offset(6.1, 5.9),
            radius: const Radius.circular(8.5),
            largeArc: true,
            clockwise: false,
          )
          ..lineTo(3.5, 8.4)
          ..moveTo(3.5, 4)
          ..lineTo(3.5, 8.4)
          ..lineTo(7.9, 8.4)
          ..moveTo(12, 7.5)
          ..lineTo(12, 12)
          ..lineTo(15, 14);
      case LedgerIcon.down:
        p
          ..moveTo(12, 4)
          ..relativeLineTo(0, 15)
          ..moveTo(6, 13)
          ..relativeLineTo(6, 6)
          ..relativeLineTo(6, -6);
    }
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawPath(
      _path(),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.icon != icon || old.color != color || old.stroke != stroke;
}

/// A tappable area that tints like the design's rows, without a ripple.
class LedgerTap extends StatelessWidget {
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? radius;
  final Color? color;
  final Widget child;

  const LedgerTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Material(
      color: color ?? Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: radius,
        splashFactory: NoSplash.splashFactory,
        highlightColor: color == null ? c.soft : c.line,
        hoverColor: color == null ? c.soft : c.line,
        child: child,
      ),
    );
  }
}

/// Section heading: a month, "Pending" or "Paid history".
class LedgerHeading extends StatelessWidget {
  final String text;
  final Color? color;

  const LedgerHeading(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Text(
        text,
        style: c.style(12, weight: FontWeight.w600, color: color ?? c.mute),
      ),
    );
  }
}

/// One line of the list or of a sheet. [divider] separates it from a row
/// directly above.
class LedgerLine extends StatelessWidget {
  final Widget? leading;
  final Widget middle;
  final Widget? end;
  final bool divider;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const LedgerLine({
    super.key,
    this.leading,
    required this.middle,
    this.end,
    this.divider = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return LedgerTap(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: divider
            ? BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              )
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(child: middle),
            if (end != null) ...[const SizedBox(width: 14), end!],
          ],
        ),
      ),
    );
  }
}
