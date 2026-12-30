// Смена темы: новые цвета расходятся кругом от места, которого коснулись, а не мигают по всему экрану сразу.
// Прежний вид держится снимком поверх приложения, и в нём растёт круглое отверстие. Если тема сменилась сама (в телефоне
// наступил вечер), снимок просто растворяется. Снимок живёт полсекунды, в остальное время здесь ничего не происходит.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/next_design.dart';
import 'page_color.dart';

class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});
  final Widget child;

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _open = AnimationController(vsync: this)..addStatusListener(_status);
  final _app = GlobalKey();
  final _sinceTouch = Stopwatch();
  Offset _touch = Offset.zero;
  ColorScheme? _scheme;
  ui.Image? _before;
  Offset? _center; // null — без круга, просто растворить

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scheme = Theme.of(context).colorScheme;
    final old = _scheme;
    _scheme = scheme;
    if (old != scheme) setPageColor(scheme.surface);
    if (old == null || old == scheme || MediaQuery.disableAnimationsOf(context)) return;
    final image = _snapshot();
    if (image == null) return;
    _before?.dispose();
    _before = image;
    _center = _sinceTouch.isRunning && _sinceTouch.elapsedMilliseconds < 1500 ? _touch : null;
    _open
      ..duration = Duration(milliseconds: _center == null ? 300 : 560)
      ..forward(from: 0);
  }

  /// На экране ещё прежний кадр: новые цвета появятся только в следующем.
  ui.Image? _snapshot() {
    try {
      final box = _app.currentContext?.findRenderObject();
      return box is RenderRepaintBoundary ? box.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context)) : null;
    } catch (_) {
      return null; // тема сменится сразу, без перехода
    }
  }

  void _status(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    setState(() {
      _before?.dispose();
      _before = null;
    });
  }

  @override
  void dispose() {
    _open.dispose();
    _before?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          _touch = e.localPosition;
          _sinceTouch
            ..reset()
            ..start();
        },
        child: Stack(fit: StackFit.passthrough, textDirection: TextDirection.ltr, children: [
          RepaintBoundary(key: _app, child: widget.child),
          if (_before != null)
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _BeforePainter(image: _before!, center: _center, open: _open)))),
        ]),
      );
}

class _BeforePainter extends CustomPainter {
  _BeforePainter({required this.image, required this.center, required this.open}) : super(repaint: open);
  final ui.Image image;
  final Offset? center;
  final Animation<double> open;

  @override
  void paint(Canvas canvas, Size size) {
    if (open.value >= 1) return;
    final area = Offset.zero & size;
    final paint = Paint();
    final center = this.center;
    if (center == null) {
      paint.color = Color.fromRGBO(0, 0, 0, 1 - Curves.easeOut.transform(open.value));
    } else {
      final far = Offset(math.max(center.dx, size.width - center.dx), math.max(center.dy, size.height - center.dy)).distance;
      canvas.clipPath(Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(area)
        ..addOval(Rect.fromCircle(center: center, radius: far * kSheetCurve.transform(open.value))));
    }
    canvas.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), area, paint);
  }

  @override
  bool shouldRepaint(_BeforePainter old) => old.image != image || old.center != center;
}
