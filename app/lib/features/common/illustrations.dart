// Небольшие векторные иллюстрации для пустых экранов и приветствия. Рисуются в цветах текущей темы,
// поэтому сами подстраиваются под светлую/тёмную тему и выбранную цветовую тему. Никаких картинок-файлов.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/brand_colors.dart';

enum IllustrationKind {
  freeDay, // чашка чая: пар нет
  holiday, // солнце: праздник
  noHomework, // планшет с галочкой: ДЗ нет
  welcome, // стопка карточек и звонок: первый запуск
  nothingFound, // лупа: ничего не найдено
  searchTeacher, // визитка с человечком и лупа: поиск преподавателя
  searchRoom, // дверь с табличкой: поиск аудитории
  groupHomework, // облачко с заданиями: ДЗ от старосты
}

class Illustration extends StatelessWidget {
  const Illustration(this.kind, {super.key, this.width = 184});

  final IllustrationKind kind;
  final double width;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: width,
          child: AspectRatio(
            aspectRatio: 168 / 128,
            child: CustomPaint(painter: _IllustrationPainter(kind, Theme.of(context).colorScheme)),
          ),
        ),
      ),
    );
  }
}

/// Рисунок как стопка плотной бумаги. Свет сверху слева, узкая кромка снизу.
/// Все переходы цвета внутри самих фигур, без размытия.
class _IllustrationPainter extends CustomPainter {
  _IllustrationPainter(this.kind, this.scheme);
  final IllustrationKind kind;
  final ColorScheme scheme;

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
  bool get _dark => scheme.brightness == Brightness.dark;
  late final _ink = _dark ? _mix(scheme.primaryContainer, scheme.primary, 0.18) : scheme.primary;
  late final _sky = _dark ? scheme.primary : _mix(scheme.primaryContainer, scheme.primary, 0.36);
  late final _paper = _dark ? _mix(scheme.onPrimaryContainer, scheme.primary, 0.3) : Colors.white;
  late final _page = (_paper, _mix(_paper, _sky, 0.32));
  late final _blue = (_mix(_sky, _ink, 0.48), _ink);
  late final _pale = (_mix(_sky, _paper, 0.55), _sky);
  static const _gold = (Color(0xFFFFDF88), BrandColors.bellAmber);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 168, size.height / 128);
    canvas.save();
    canvas.translate(84, 116);
    canvas.scale(1, 0.14);
    final shade = (_dark ? scheme.primary : _ink).withValues(alpha: 0.19);
    canvas.drawCircle(
      Offset.zero,
      58,
      Paint()
        ..shader = RadialGradient(colors: [shade, shade.withValues(alpha: 0)])
            .createShader(const Rect.fromLTWH(-58, -58, 116, 116)),
    );
    canvas.restore();
    switch (kind) {
      case IllustrationKind.freeDay:
        _cup(canvas);
      case IllustrationKind.holiday:
        _sun(canvas);
      case IllustrationKind.noHomework:
        _clipboard(canvas);
      case IllustrationKind.welcome:
        _welcome(canvas);
      case IllustrationKind.nothingFound:
        _search(canvas, teacher: false);
      case IllustrationKind.searchTeacher:
        _search(canvas, teacher: true);
      case IllustrationKind.searchRoom:
        _door(canvas);
      case IllustrationKind.groupHomework:
        _messages(canvas);
    }
    canvas.restore();
  }

  Path _box(double x, double y, double w, double h, double r) =>
      Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)));
  Path _circle(double x, double y, double r) => Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

  void _layer(Canvas c, Path shape, (Color, Color) colors) {
    final (light, base) = colors;
    final rect = shape.getBounds();
    c.drawPath(shape.shift(const Offset(0, 3)), Paint()..color = _ink.withValues(alpha: 0.14));
    c.drawPath(shape.shift(const Offset(0, 1.6)), Paint()..color = _mix(base, Colors.black, 0.16));
    c.drawPath(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, base],
        ).createShader(rect),
    );
    c.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white70, Colors.white10],
        ).createShader(rect),
    );
  }

  void _stroke(Canvas c, Path path, Color color, double width) => c.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round,
  );

  void _tilt(Canvas c, double radians) {
    c.save();
    c.translate(84, 64);
    c.rotate(radians);
    c.translate(-84, -64);
  }

  void _cup(Canvas c) {
    _layer(c, Path()..addOval(const Rect.fromLTWH(25, 82, 112, 26)), _page);
    _stroke(c, Path()..addOval(const Rect.fromLTWH(98, 52, 36, 31)), _blue.$1, 10);
    _layer(
      c,
      Path()
        ..moveTo(41, 45)
        ..cubicTo(41, 86, 57, 98, 79, 98)
        ..cubicTo(101, 98, 117, 86, 117, 45)
        ..close(),
      (_sky, _ink),
    );
    _layer(c, Path()..addOval(const Rect.fromLTWH(41, 34, 76, 21)), _page);
    c.drawOval(const Rect.fromLTWH(47, 39, 64, 14), Paint()..color = _ink);
    for (final x in [71.0, 86.0]) {
      _stroke(
        c,
        Path()
          ..moveTo(x, 29)
          ..cubicTo(x - 9, 19, x + 9, 17, x + 2, 7),
        _sky,
        4,
      );
    }
    _stroke(
      c,
      Path()
        ..moveTo(95, 48)
        ..lineTo(95, 66),
      _paper,
      1.8,
    );
    _layer(c, _box(88, 63, 14, 16, 4), _gold);
  }

  void _sun(Canvas c) {
    for (var i = -2; i <= 2; i++) {
      c.save();
      c.translate(88, 63);
      c.rotate(i * math.pi / 5);
      _layer(c, _box(-3, -55, 6, 14, 3), _gold);
      c.restore();
    }
    _layer(c, _circle(88, 63, 32), _gold);
    _layer(
      c,
      Path()
        ..moveTo(103, 92)
        ..cubicTo(88, 92, 87, 68, 103, 67)
        ..cubicTo(107, 46, 133, 48, 135, 68)
        ..cubicTo(151, 68, 151, 92, 135, 92)
        ..close(),
      _pale,
    );
    _layer(
      c,
      Path()
        ..moveTo(39, 106)
        ..cubicTo(13, 106, 13, 71, 36, 71)
        ..cubicTo(41, 41, 81, 39, 90, 68)
        ..cubicTo(104, 61, 119, 70, 119, 82)
        ..cubicTo(136, 82, 136, 106, 119, 106)
        ..close(),
      _page,
    );
  }

  void _tick(Canvas c, double x, double y, double scale) {
    c.save();
    c.translate(x, y);
    c.scale(scale);
    _stroke(
      c,
      Path()
        ..moveTo(-9, 0)
        ..lineTo(-3, 6)
        ..lineTo(9, -7),
      Colors.white,
      5,
    );
    c.restore();
  }

  void _tasks(Canvas c, double x, double y, int count) {
    for (var i = 0; i < count; i++) {
      final top = y + 19 * i;
      if (i == 0) {
        c.drawPath(_box(x, top, 13, 13, 4), Paint()..color = _blue.$1);
        _tick(c, x + 6.5, top + 6.5, 0.44);
      } else {
        _stroke(c, _box(x + 1.5, top + 1.5, 10, 10, 2.5), _sky, 2.5);
      }
      c.drawPath(_box(x + 19, top + 4, i == count - 1 ? 20 : 30, 5, 3), Paint()..color = _sky);
    }
  }

  void _clipboard(Canvas c) {
    _tilt(c, 0.13);
    _layer(c, _box(42, 16, 78, 91, 12), _blue);
    _layer(c, _box(49, 24, 64, 75, 8), _page);
    _tasks(c, 57, 39, 3);
    _layer(c, _box(61, 13, 40, 15, 5)..addOval(const Rect.fromLTWH(72, 6, 18, 18)), _pale);
    c.drawCircle(const Offset(81, 14), 3, Paint()..color = _ink);
    c.restore();
    _layer(c, _circle(115, 91, 20), _gold);
    _tick(c, 115, 91, 1);
  }

  void _welcome(Canvas c) {
    for (final (angle, colors) in [(-0.38, _blue), (-0.24, _pale)]) {
      _tilt(c, angle);
      _layer(c, _box(32, 29, 100, 68, 12), colors);
      c.restore();
    }
    _tilt(c, -0.1);
    _layer(c, _box(38, 23, 98, 68, 12), _page);
    c.drawPath(_box(38, 23, 98, 20, 12)..addRect(const Rect.fromLTWH(38, 33, 98, 10)), Paint()..color = _ink);
    for (final x in [58.0, 116.0]) {
      _layer(c, _box(x - 4, 16, 8, 17, 4), _pale);
    }
    for (var i = 0; i < 6; i++) {
      c.drawPath(_box(49 + 27.0 * (i % 3), 50 + 17.0 * (i ~/ 3), 22, 12, 3), Paint()..color = i == 1 ? _blue.$1 : _sky);
    }
    c.restore();
    c.save();
    c.translate(130, 87);
    c.rotate(0.28);
    _layer(c, _circle(0, 15, 6), _gold);
    _layer(
      c,
      Path()
        ..moveTo(-17, 11)
        ..cubicTo(-9, 2, -19, -16, 0, -16)
        ..cubicTo(19, -16, 9, 2, 17, 11)
        ..close(),
      _gold,
    );
    _layer(c, _box(-19, 8, 38, 6, 3), _gold);
    _stroke(
      c,
      Path()
        ..moveTo(10, -21)
        ..lineTo(12, -27)
        ..moveTo(16, -17)
        ..lineTo(21, -22),
      _gold.$2,
      4,
    );
    c.restore();
  }

  void _search(Canvas c, {required bool teacher}) {
    _tilt(c, -0.14);
    _layer(c, _box(25, 25, 108, 74, 13), _page);
    if (teacher) {
      c.drawPath(_box(25, 25, 108, 18, 10)..addRect(const Rect.fromLTWH(25, 34, 108, 9)), Paint()..color = _ink);
      _layer(c, _box(68, 13, 22, 22, 7), _pale);
      c.drawCircle(const Offset(79, 20), 3, Paint()..color = _ink);
      c.drawPath(_box(35, 51, 36, 38, 6), Paint()..color = _pale.$1);
      c.drawCircle(const Offset(53, 63), 8, Paint()..color = _blue.$1);
      c.drawPath(
        Path()
          ..moveTo(39, 89)
          ..cubicTo(39, 67, 67, 67, 67, 89)
          ..close(),
        Paint()..color = _ink,
      );
      c.drawPath(_box(79, 53, 40, 6, 3)..addPath(_box(79, 66, 21, 6, 3), Offset.zero), Paint()..color = _sky);
    } else {
      for (var i = 0; i < 4; i++) {
        c.drawPath(_box(39 + 15.0 * i, 68, 10, 4, 2), Paint()..color = _sky);
      }
    }
    c.restore();
    c.save();
    c.translate(teacher ? 112 : 102, teacher ? 78 : 60);
    if (!teacher) c.scale(1.38);
    _stroke(
      c,
      Path()
        ..moveTo(13, 15)
        ..lineTo(27, 30),
      _ink,
      8,
    );
    c.save();
    c.rotate(-0.72);
    _layer(c, _box(-5, 24, 10, 20, 5), _gold);
    c.restore();
    _layer(c, _circle(0, 0, 23), _blue);
    c.drawCircle(
      Offset.zero,
      17,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_sky, _paper],
        ).createShader(const Rect.fromLTWH(-17, -17, 34, 34)),
    );
    _stroke(
      c,
      Path()
        ..moveTo(-12, -2)
        ..quadraticBezierTo(-11, -9, -4, -12),
      Colors.white,
      3,
    );
    c.restore();
  }

  void _door(Canvas c) {
    _layer(c, _box(43, 9, 82, 101, 10), _pale);
    _layer(c, _box(51, 17, 66, 93, 6), _blue);
    _stroke(c, _box(58, 24, 52, 79, 3), _sky.withValues(alpha: 0.38), 1.5);
    for (final y in [34.0, 83.0]) {
      _layer(c, _box(50, y, 4, 12, 2), _pale);
    }
    _layer(c, _box(57, 33, 54, 22, 6), _page);
    final plate = TextPainter(
      text: TextSpan(
        text: '2-05',
        style: roomTextStyle(15, color: _dark ? scheme.onPrimary : _ink),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    plate.paint(c, Offset(84 - plate.width / 2, 44 - plate.height / 2));
    plate.dispose();
    _layer(c, _circle(107, 74, 6), _gold);
    _layer(c, _box(90, 71, 19, 5, 3), _gold);
  }

  void _messages(Canvas c) {
    _tilt(c, 0.09);
    final back = Path()
      ..moveTo(85, 43)
      ..lineTo(129, 43)
      ..quadraticBezierTo(145, 43, 145, 59)
      ..lineTo(145, 77)
      ..quadraticBezierTo(145, 90, 134, 93)
      ..lineTo(134, 101)
      ..quadraticBezierTo(134, 107, 128, 103)
      ..lineTo(114, 93)
      ..lineTo(85, 93)
      ..quadraticBezierTo(69, 93, 69, 77)
      ..lineTo(69, 59)
      ..quadraticBezierTo(69, 43, 85, 43)
      ..close();
    _layer(c, back, _pale);
    for (final y in [61.0, 72.0]) {
      c.drawPath(_box(105, y, 30, 5, 3), Paint()..color = _blue.$1);
    }
    c.restore();
    _tilt(c, -0.10);
    final front = Path()
      ..moveTo(41, 20)
      ..lineTo(89, 20)
      ..quadraticBezierTo(107, 20, 107, 38)
      ..lineTo(107, 61)
      ..quadraticBezierTo(107, 79, 89, 79)
      ..lineTo(58, 79)
      ..lineTo(44, 91)
      ..quadraticBezierTo(38, 96, 38, 90)
      ..lineTo(38, 79)
      ..quadraticBezierTo(23, 77, 23, 61)
      ..lineTo(23, 38)
      ..quadraticBezierTo(23, 20, 41, 20)
      ..close();
    _layer(c, front, _page);
    _tasks(c, 40, 33, 2);
    c.restore();
    _stroke(
      c,
      Path()
        ..moveTo(114, 24)
        ..lineTo(117, 16)
        ..moveTo(121, 30)
        ..lineTo(128, 25),
      _gold.$2,
      5,
    );
  }

  @override
  bool shouldRepaint(_IllustrationPainter old) => old.kind != kind || old.scheme != scheme;
}
