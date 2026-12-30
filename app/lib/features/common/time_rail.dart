// Тонкая дорожка времени слева от карточек: точка у каждой пары, пройденная часть дня закрашена, а бусинка показывает,
// где вы сейчас. Раз в минуту, когда время сдвигается, от бусинки расходится колечко: экран живой, но батарею не тратит.

import 'package:flutter/material.dart';

import '../../theme/next_design.dart';
import '../../theme/tokens.dart';

enum RailNode { none, past, current, future }

class TimeRailRow extends StatelessWidget {
  const TimeRailRow({
    super.key,
    required this.child,
    this.node = RailNode.none,
    this.accent,
    this.fill = 0,
    this.reached = false,
    this.bead = false,
    this.tick = 0,
    this.first = false,
    this.last = false,
    this.order = 0,
    this.gap = Gap.md,
  });

  final Widget child;
  final RailNode node;
  final Color? accent;

  /// Какая часть отрезка от точки до низа строки уже пройдена (0…1).
  final double fill;

  /// Время дошло до этой пары: отрезок над точкой закрашен.
  final bool reached;

  /// Бусинка «сейчас» на конце закрашенной части.
  final bool bead;

  /// Меняется раз в минуту: от бусинки расходится колечко.
  final int tick;
  final bool first;
  final bool last;

  /// Место в списке: дорожка закрашивается сверху вниз, строка за строкой.
  final int order;
  final double gap;

  static const double width = 20;

  /// Высота точки: на уровне строки со временем в карточке.
  static const double nodeY = 24;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(children: [
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: width,
        child: _Rail(
          look: (
            node: node,
            accent: accent ?? scheme.primary,
            base: scheme.outlineVariant,
            done: scheme.primary,
            page: scheme.surface,
            reached: reached,
            bead: bead,
            first: first,
            last: last,
            gap: gap,
          ),
          fill: fill,
          tick: tick,
          order: order,
        ),
      ),
      Padding(padding: EdgeInsets.only(left: width, bottom: gap), child: child),
    ]);
  }
}

typedef _Look = ({RailNode node, Color accent, Color base, Color done, Color page, bool reached, bool bead, bool first, bool last, double gap});

class _Rail extends StatefulWidget {
  const _Rail({required this.look, required this.fill, required this.tick, required this.order});
  final _Look look;
  final double fill;
  final int tick;
  final int order;

  @override
  State<_Rail> createState() => _RailState();
}

class _RailState extends State<_Rail> with TickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(vsync: this);
  late final AnimationController _ping = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500), value: 1);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context) || widget.fill == 0) {
      _fill.value = widget.fill;
      return;
    }
    // Закраска стекает сверху вниз: каждая следующая строка начинает чуть позже
    final delay = 90 * widget.order.clamp(0, 6);
    final total = 420 + delay;
    _fill.animateTo(widget.fill, duration: Duration(milliseconds: total), curve: Interval(delay / total, 1, curve: Curves.easeOutCubic)).then((_) {
      if (mounted && widget.look.bead) _ping.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(_Rail old) {
    super.didUpdateWidget(old);
    final still = MediaQuery.disableAnimationsOf(context);
    if (old.fill != widget.fill) {
      still ? _fill.value = widget.fill : _fill.animateTo(widget.fill, duration: const Duration(milliseconds: 600), curve: Curves.easeInOutCubic);
    }
    if (old.tick != widget.tick && widget.look.bead && !still) _ping.forward(from: 0);
  }

  @override
  void dispose() {
    _fill.dispose();
    _ping.dispose();
    super.dispose();
  }

  @override
  // Отдельный слой: пока дорожка закрашивается, карточка рядом не перерисовывается
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _RailPainter(widget.look, _fill, _ping), child: const SizedBox.expand()));
}

class _RailPainter extends CustomPainter {
  _RailPainter(this.look, this.fill, this.ping) : super(repaint: Listenable.merge([fill, ping]));
  final _Look look;
  final Animation<double> fill;
  final Animation<double> ping;

  static const _x = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final hasNode = look.node != RailNode.none;
    final from = hasNode ? TimeRailRow.nodeY : 0.0;
    // Последняя пара: дорожка кончается вместе с карточкой, а не висит под ней
    final to = look.last ? size.height - look.gap - 14 : size.height;
    final line = Paint()
      ..strokeWidth = 2
      ..strokeCap = look.last ? StrokeCap.round : StrokeCap.butt;

    if (hasNode && !look.first) canvas.drawLine(const Offset(_x, 0), Offset(_x, from), line..color = look.reached ? look.done : look.base);
    canvas.drawLine(Offset(_x, from), Offset(_x, to), line..color = look.base);
    final y = from + (to - from) * fill.value;
    if (fill.value > 0) canvas.drawLine(Offset(_x, from), Offset(_x, y), line..color = look.done);

    final center = Offset(_x, from);
    switch (look.node) {
      case RailNode.none:
        break;
      case RailNode.past:
        canvas.drawCircle(center, 4, Paint()..color = look.done);
      case RailNode.current:
        canvas.drawCircle(center, 8, Paint()..color = look.accent.withValues(alpha: 0.22));
        canvas.drawCircle(center, 5, Paint()..color = look.accent);
      case RailNode.future:
        canvas.drawCircle(center, 5, Paint()..color = look.page);
        canvas.drawCircle(center, 4, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = look.accent);
    }

    if (look.bead && fill.value > 0) {
      final at = Offset(_x, y);
      if (ping.value < 1) {
        final t = kEaseOutExpo.transform(ping.value);
        canvas.drawCircle(at, 4 + 9 * t, Paint()..color = look.done.withValues(alpha: 0.35 * (1 - ping.value)));
      }
      canvas.drawCircle(at, 5, Paint()..color = look.page);
      canvas.drawCircle(at, 3.5, Paint()..color = look.done);
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) => old.look != look;
}
