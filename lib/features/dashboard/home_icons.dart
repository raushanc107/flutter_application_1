import 'package:flutter/material.dart';

/// The home design's icons: SVG path data on a 24×24 grid, as in the design.
class HomeIcons {
  static const logo = 'M5 4h11v16H5zM8 13l3-3 2 2 5-5';
  static const settings =
      'M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-2.7 1.1V21a2 2 0 1 1-4 0v-.1a1.6 1.6 0 0 0-2.7-1.1l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.6 1.6 0 0 0-1.1-2.7H3a2 2 0 1 1 0-4h.1a1.6 1.6 0 0 0 1.1-2.7l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.6 1.6 0 0 0 2.7-1.1V3a2 2 0 1 1 4 0v.1a1.6 1.6 0 0 0 2.7 1.1l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0 1.1 2.7h.1a2 2 0 1 1 0 4h-.1a1.6 1.6 0 0 0-1.5 1z';
  static const search = 'M20 20l-4-4';
  static const filter = 'M4 7h16M7 12h10M10 17h4';
  static const addUser = 'M2 21c0-4 3-6 7-6s7 2 7 6M19 8v6M16 11h6';
  static const next = 'M9 6l6 6-6 6';
  static const down = 'M12 4v15M6 13l6 6 6-6';
}

class HomeIcon extends StatelessWidget {
  final String path;
  final Color color;
  final double size;
  final double stroke;

  /// A circle drawn with the path, as (x, y, radius).
  final (double, double, double)? circle;

  const HomeIcon(
    this.path, {
    super.key,
    required this.color,
    this.size = 20,
    this.stroke = 1.8,
    this.circle,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _Painter(path, color, stroke, circle),
  );
}

class _Painter extends CustomPainter {
  final String data;
  final Color color;
  final double stroke;
  final (double, double, double)? circle;

  _Painter(this.data, this.color, this.stroke, this.circle);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final path = svgPath(data);
    if (circle case (final x, final y, final r)) {
      path.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Painter old) =>
      old.data != data || old.color != color || old.stroke != stroke;
}

/// Reads the SVG path commands the icons use: M, L, H, V, C, S, A and Z.
Path svgPath(String data) {
  final tokens = RegExp(
    r'[A-Za-z]|-?(?:\d*\.\d+|\d+)',
  ).allMatches(data).map((m) => m[0]!).toList();
  final path = Path();
  var i = 0;
  var command = '';
  var at = Offset.zero;
  var start = Offset.zero;
  Offset? control;
  double next() => double.parse(tokens[i++]);

  while (i < tokens.length) {
    if (RegExp('[A-Za-z]').hasMatch(tokens[i])) command = tokens[i++];
    final base = command == command.toLowerCase() ? at : Offset.zero;
    Offset point() => base + Offset(next(), next());
    Offset? curveControl;

    switch (command.toUpperCase()) {
      case 'M':
        at = start = point();
        path.moveTo(at.dx, at.dy);
        // Further pairs after a move are lines.
        command = command == 'm' ? 'l' : 'L';
      case 'L':
        at = point();
        path.lineTo(at.dx, at.dy);
      case 'H':
        at = Offset(base.dx + next(), at.dy);
        path.lineTo(at.dx, at.dy);
      case 'V':
        at = Offset(at.dx, base.dy + next());
        path.lineTo(at.dx, at.dy);
      case 'C' || 'S':
        final first = command.toUpperCase() == 'C'
            ? point()
            : at * 2 - (control ?? at);
        final second = point();
        final end = point();
        path.cubicTo(first.dx, first.dy, second.dx, second.dy, end.dx, end.dy);
        curveControl = second;
        at = end;
      case 'A':
        final radius = Radius.elliptical(next(), next());
        final rotation = next();
        final large = next() != 0;
        final sweep = next() != 0;
        at = point();
        path.arcToPoint(
          at,
          radius: radius,
          rotation: rotation,
          largeArc: large,
          clockwise: sweep,
        );
      case 'Z':
        path.close();
        at = start;
      default:
        throw FormatException('Unsupported path command $command', data);
    }
    control = curveControl;
  }
  return path;
}
