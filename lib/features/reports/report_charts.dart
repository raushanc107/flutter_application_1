/// The charts of the Reports screen. Each is drawn on a grid 350 wide and
/// scaled to the screen, as in the approved design.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../core/ui/popups.dart';

const _width = 350.0;

/// The series colours, checked for colour blindness in both themes.
class ChartColors {
  final Color s1, s2, s3, s4, rest, gave, got, line, due;

  const ChartColors._(
    this.s1,
    this.s2,
    this.s3,
    this.s4,
    this.rest,
    this.gave,
    this.got,
    this.line,
    this.due,
  );

  static const light = ChartColors._(
    Color(0xFF257DE0),
    Color(0xFFF47230),
    Color(0xFF00B894),
    Color(0xFFF2A600),
    Color(0xFFC3C8D2),
    Color(0xFFDC2626),
    Color(0xFF059669),
    Color(0xFF4F46E5),
    Color(0xFFD97706),
  );

  static const dark = ChartColors._(
    Color(0xFF338CED),
    Color(0xFFE76624),
    Color(0xFF00A888),
    Color(0xFFD28E05),
    Color(0xFF4A5368),
    Color(0xFFE5484D),
    Color(0xFF0EA5A0),
    Color(0xFF7C74EE),
    Color(0xFFD97706),
  );

  static ChartColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  List<Color> get slices => [s1, s2, s3, s4];
}

final _whole = NumberFormat('#,##,##0', 'en_IN');
final _paise = NumberFormat('#,##,##0.00', 'en_IN');

/// Rupees with Indian grouping; paise only when there are some.
String rupees(num amount) {
  final value = amount.abs();
  final whole = (value - value.roundToDouble()).abs() < 0.005;
  return '₹${(whole ? _whole : _paise).format(value)}';
}

/// A short form for the scale of a chart, such as ₹1.5k or ₹2.83L.
String shortRupees(num amount) {
  String trim(double v, int places) {
    final text = v.toStringAsFixed(places);
    return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
  }

  final sign = amount < 0 ? '-' : '';
  final n = amount.abs().toDouble();
  if (n >= 100000) return '$sign₹${trim(n / 100000, 2)}L';
  if (n >= 1000) return '$sign₹${trim(n / 1000, 1)}k';
  return '$sign₹${n.round()}';
}

/// Scales the design grid to the space given and reports taps along it.
class _Chart extends StatelessWidget {
  final double height;
  final CustomPainter painter;

  /// Called with the horizontal position on the design grid.
  final ValueChanged<double> onTap;

  const _Chart({
    required this.height,
    required this.painter,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: LayoutBuilder(
      builder: (context, box) {
        final scale = box.maxWidth / _width;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => onTap(d.localPosition.dx / scale),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(box.maxWidth, height * scale),
              painter: painter,
            ),
          ),
        );
      },
    ),
  );
}

/// Text with its baseline at [at], starting, centred or ending there.
void _label(
  Canvas canvas,
  LedgerColors c,
  String text,
  Offset at, {
  TextAlign align = TextAlign.center,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: c.style(10, color: c.mute, height: 1),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final dx = switch (align) {
    TextAlign.right => at.dx - painter.width,
    TextAlign.left => at.dx,
    _ => at.dx - painter.width / 2,
  };
  final baseline = painter.computeDistanceToActualBaseline(
    TextBaseline.alphabetic,
  );
  painter.paint(canvas, Offset(dx, at.dy - baseline));
  painter.dispose();
}

void _grid(Canvas canvas, LedgerColors c, double y) => canvas.drawLine(
  Offset(0, y),
  Offset(_width - 40, y),
  Paint()
    ..color = c.line
    ..strokeWidth = 1,
);

/// The balance over the period. [values] starts with the opening balance.
class LineChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final String startLabel;
  final int selected;
  final ValueChanged<int> onSelect;

  const LineChart({
    super.key,
    required this.values,
    required this.labels,
    required this.startLabel,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final step = (_width - 48) / math.max(1, values.length - 1);
    return _Chart(
      height: 136,
      onTap: (x) =>
          onSelect(((x - 4) / step).round().clamp(0, values.length - 1)),
      painter: _LinePainter(
        values,
        labels,
        startLabel,
        selected,
        LedgerColors.of(context),
        ChartColors.of(context),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  final String startLabel;
  final int selected;
  final LedgerColors c;
  final ChartColors colors;

  _LinePainter(
    this.values,
    this.labels,
    this.startLabel,
    this.selected,
    this.c,
    this.colors,
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _width);
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    var pad = (high - low) * .15;
    if (pad == 0) pad = math.max(high.abs() * .05, 1);
    // Money does not go below zero on the scale unless it really does.
    final lo = low >= 0 ? math.max(0.0, low - pad) : low - pad;
    final hi = high + pad;
    final step = (_width - 48) / math.max(1, values.length - 1);
    double x(int i) => 4 + i * step;
    double y(double v) => 8 + (1 - (v - lo) / (hi - lo)) * 104;

    for (final v in {high, low}) {
      _grid(canvas, c, y(v));
      _label(
        canvas,
        c,
        shortRupees(v),
        Offset(_width, y(v) + 3),
        align: TextAlign.right,
      );
    }
    final line = Path()..moveTo(x(0), y(values[0]));
    for (var i = 1; i < values.length; i++) {
      line.lineTo(x(i), y(values[i]));
    }
    canvas.drawPath(
      Path.from(line)
        ..lineTo(x(values.length - 1), 112)
        ..lineTo(x(0), 112)
        ..close(),
      Paint()..color = colors.line.withValues(alpha: .09),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = colors.line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final at = Offset(x(selected), y(values[selected]));
    final dash = Paint()
      ..color = c.mute
      ..strokeWidth = 1;
    for (var top = 4.0; top < 112; top += 6) {
      canvas.drawLine(
        Offset(at.dx, top),
        Offset(at.dx, math.min(112, top + 3)),
        dash,
      );
    }
    canvas.drawCircle(at, 5.5, Paint()..color = c.bg);
    canvas.drawCircle(at, 3.5, Paint()..color = colors.line);

    // With many steps the start would run into the first label.
    if (labels.length <= 8) {
      _label(canvas, c, startLabel, Offset(x(0), 130), align: TextAlign.left);
    }
    final every = (labels.length / 12).ceil();
    for (var i = 0; i < labels.length; i++) {
      if ((labels.length - 1 - i) % every != 0) continue;
      _label(canvas, c, labels[i], Offset(x(i + 1), 130));
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.selected != selected || old.c != c;
}

/// What was given and got in each step, side by side.
class BarChart extends StatelessWidget {
  final List<double> gave, got;
  final List<String> labels;

  /// -1 when no step is picked.
  final int selected;
  final ValueChanged<int> onSelect;

  const BarChart({
    super.key,
    required this.gave,
    required this.got,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final slot = (_width - 40) / labels.length;
    return _Chart(
      height: 136,
      onTap: (x) {
        final i = (x / slot).floor();
        if (i >= 0 && i < labels.length) onSelect(i == selected ? -1 : i);
      },
      painter: _BarPainter(
        gave,
        got,
        labels,
        selected,
        LedgerColors.of(context),
        ChartColors.of(context),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  final List<double> gave, got;
  final List<String> labels;
  final int selected;
  final LedgerColors c;
  final ChartColors colors;

  _BarPainter(
    this.gave,
    this.got,
    this.labels,
    this.selected,
    this.c,
    this.colors,
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _width);
    final high = [...gave, ...got].fold(0.0, math.max);
    final slot = (_width - 40) / labels.length;
    final wide = math.max(1.0, math.min(18.0, (slot - 6) / 2));
    for (final f in [1.0, .5]) {
      _grid(canvas, c, 112 - 100 * f);
      _label(
        canvas,
        c,
        shortRupees(high * f),
        Offset(_width, 115 - 100 * f),
        align: TextAlign.right,
      );
    }
    _grid(canvas, c, 112);

    void bar(double value, double left, Color color, int i) {
      if (value <= 0 || high <= 0) return;
      final height = math.max(3.0, value / high * 100);
      final radius = Radius.circular([4.0, wide / 2, height].reduce(math.min));
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, 112 - height, wide, height),
          topLeft: radius,
          topRight: radius,
        ),
        Paint()
          ..color = color.withValues(
            alpha: selected < 0 || selected == i ? 1 : .35,
          ),
      );
    }

    final every = (labels.length / 12).ceil();
    for (var i = 0; i < labels.length; i++) {
      final mid = slot * i + slot / 2;
      bar(gave[i], mid - wide - 1, colors.gave, i);
      bar(got[i], mid + 1, colors.got, i);
      if ((labels.length - 1 - i) % every == 0) {
        _label(canvas, c, labels[i], Offset(mid, 130));
      }
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.gave != gave ||
      old.got != got ||
      old.selected != selected ||
      old.c != c;
}

/// Interest and recurring by month: received and pending above the line, what
/// was paid out below it.
class IncomeChart extends StatelessWidget {
  final List<double> received, pending, paid;
  final List<bool> inPeriod;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  const IncomeChart({
    super.key,
    required this.received,
    required this.pending,
    required this.paid,
    required this.inPeriod,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  double get _high => [
    for (var i = 0; i < 12; i++) received[i] + pending[i],
  ].fold(0.0, math.max);

  @override
  Widget build(BuildContext context) {
    final high = _high;
    final low = paid.fold(0.0, math.max);
    final most = math.max(high, low);
    // Both sides share a scale.
    final scale = most > 0 ? 72 / most : 0.0;
    const slot = (_width - 40) / 12;
    return _Chart(
      height: 82 + low * scale + 24,
      onTap: (x) {
        final i = (x / slot).floor();
        if (i >= 0 && i < 12) onSelect(i == selected ? -1 : i);
      },
      painter: _IncomePainter(
        this,
        most,
        scale,
        LedgerColors.of(context),
        ChartColors.of(context),
      ),
    );
  }
}

class _IncomePainter extends CustomPainter {
  final IncomeChart data;
  final double most, scale;
  final LedgerColors c;
  final ChartColors colors;

  _IncomePainter(this.data, this.most, this.scale, this.c, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _width);
    const zero = 82.0;
    const slot = (_width - 40) / 12;
    final height = size.height / (size.width / _width);
    if (most > 0) {
      for (final v in [most, most / 2]) {
        _grid(canvas, c, zero - v * scale);
        _label(
          canvas,
          c,
          shortRupees(v),
          Offset(_width, zero - v * scale + 3),
          align: TextAlign.right,
        );
      }
    }
    _grid(canvas, c, zero);

    for (var i = 0; i < 12; i++) {
      final lit = data.selected < 0 ? data.inPeriod[i] : data.selected == i;
      final left = slot * i + slot / 2 - 7;
      void bar(double top, double tall, Color color) {
        if (tall <= 0) return;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, top, 14, tall),
            const Radius.circular(3),
          ),
          Paint()..color = color.withValues(alpha: lit ? 1 : .3),
        );
      }

      final got = data.received[i] * scale;
      final due = data.pending[i] * scale;
      bar(zero - got, got, colors.got);
      bar(zero - got - due, due, colors.due);
      bar(zero + 2, data.paid[i] * scale, colors.gave);
      _label(canvas, c, data.labels[i], Offset(left + 7, height - 4));
    }
  }

  @override
  bool shouldRepaint(_IncomePainter old) =>
      old.data.received != data.received ||
      old.data.pending != data.pending ||
      old.data.paid != data.paid ||
      old.data.selected != data.selected ||
      old.c != c;
}

/// Shares of a total. Tapping a slice picks it.
class DonutChart extends StatelessWidget {
  final List<double> values;
  final List<Color> colors;
  final String value, caption;
  final int selected;
  final ValueChanged<int> onSelect;

  const DonutChart({
    super.key,
    required this.values,
    required this.colors,
    required this.value,
    required this.caption,
    required this.selected,
    required this.onSelect,
  });

  static const _size = 184.0;

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final total = values.fold(0.0, (a, b) => a + b);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: GestureDetector(
          onTapUp: (d) {
            final p = d.localPosition - const Offset(_size / 2, _size / 2);
            final radius = p.distance * 40 / _size;
            if (radius < 13 || radius > 21) return onSelect(-1);
            // Clockwise from twelve o'clock.
            final turn =
                (math.atan2(p.dx, -p.dy) / (2 * math.pi) + 1) % 1 * total;
            var at = 0.0;
            for (var i = 0; i < values.length; i++) {
              at += values[i];
              if (turn <= at) return onSelect(i == selected ? -1 : i);
            }
          },
          child: SizedBox(
            width: _size,
            height: _size,
            child: CustomPaint(
              painter: _DonutPainter(values, colors, selected),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    value,
                    style: c.style(21, weight: FontWeight.w700, figures: true),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: c.style(12, color: c.mute),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final int selected;

  _DonutPainter(this.values, this.colors, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40);
    const radius = 17.0;
    const around = 2 * math.pi * radius;
    final total = values.fold(0.0, (a, b) => a + b);
    var at = 0.0;
    for (var i = 0; i < values.length; i++) {
      final length = values[i] / total * around;
      // A thin gap separates neighbouring slices.
      final drawn = math.max(.15, length - (values.length > 1 ? .35 : 0));
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(20, 20), radius: radius),
        -math.pi / 2 + at / radius,
        drawn / radius,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected == i ? 6.2 : 5
          ..color = colors[i].withValues(
            alpha: selected < 0 || selected == i ? 1 : .3,
          ),
      );
      at += length;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.values != values || old.colors != colors || old.selected != selected;
}
