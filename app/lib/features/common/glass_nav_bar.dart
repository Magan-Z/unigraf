// Нижняя панель из «стекла»: парит над содержимым, а выбранную вкладку показывает линза. Линза переезжает пружиной:
// в пути вытягивается, на месте собирается обратно. Её можно взять пальцем и провести по вкладкам, как в iOS.

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import 'ambient_glow.dart' show SideFade;

/// Настоящее размытие под стеклом — только в приложении. В браузере оно пересчитывается на каждый кадр прокрутки:
/// на слабой графике было 31–36 кадров в секунду вместо 57–60. Там стекло чуть плотнее, а вид почти тот же.
const bool _kBlur = !kIsWeb;

/// Как значок отзывается, когда вкладку выбрали: один короткий жест по его смыслу.
enum NavMotion {
  none,
  page, // календарь: перелистнулся листок
  squeeze, // столбцы недели сжались и разошлись
  tilt, // планшет качнулся
  look, // лупа обвела круг
  turn; // шестерёнка провернулась

  /// Положение значка в момент [t] (0…1). В начале и в конце он ровно на своём месте.
  Matrix4 at(double t) {
    final calm = 1 - t; // размах затухает
    final wave = math.sin(t * math.pi * 2) * calm;
    return switch (this) {
      none => Matrix4.identity(),
      page => Matrix4.diagonal3Values(1, 1 - 0.34 * math.sin(t * math.pi) * calm, 1)..setTranslationRaw(0, -5 * math.sin(t * math.pi) * calm, 0),
      squeeze => Matrix4.diagonal3Values(1 - 0.42 * wave, 1 + 0.08 * wave, 1),
      tilt => Matrix4.rotationZ(-0.42 * wave),
      look => Matrix4.translationValues(-3.4 * math.sin(t * math.pi * 2) * calm, -3.4 * (1 - math.cos(t * math.pi * 2)) * 0.5, 0),
      turn => Matrix4.rotationZ(-math.pi / 3 * (1 - kEaseOutExpo.transform(t))),
    };
  }
}

class GlassNavItem {
  const GlassNavItem(this.icon, this.activeIcon, this.label, {this.motion = NavMotion.none});
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final NavMotion motion;
}

class GlassNavBar extends StatefulWidget {
  const GlassNavBar({super.key, required this.items, required this.index, required this.onSelect});

  final List<GlassNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  /// Высота самой панели без отступов.
  static const double height = 64;

  @override
  State<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<GlassNavBar> with TickerProviderStateMixin {
  /// Жест значка выбранной вкладки: играет один раз после выбора.
  late final AnimationController _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 520), value: 1);

  /// Где линза: 0 — первая вкладка, 1 — вторая, 1.5 — посередине между второй и третьей.
  late final AnimationController _pos = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  bool _dragging = false;
  int _under = 0; // над какой вкладкой палец

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void didUpdateWidget(GlassNavBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      if (!_dragging) _go(widget.index);
      if (!_still) _beat.forward(from: 0);
    }
  }

  void _go(int i) => _still ? _pos.value = i.toDouble() : springTo(_pos, i.toDouble());

  @override
  void dispose() {
    _pos.dispose();
    _beat.dispose();
    super.dispose();
  }

  void _drag(double x, double tabWidth) {
    final at = (x / tabWidth - 0.5).clamp(0.0, widget.items.length - 1.0);
    _still ? _pos.value = at : springTo(_pos, at, spring: kFollowSpring);
    final near = at.round();
    if (near != _under) {
      _under = near;
      HapticFeedback.selectionClick();
    }
  }

  void _drop() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    _go(_under);
    if (_under != widget.index) widget.onSelect(_under);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    const radius = BorderRadius.all(Radius.circular(GlassNavBar.height / 2));
    final bottom = math.max(media.viewPadding.bottom, Gap.md);

    final glass = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? [scheme.surfaceContainerHighest.withValues(alpha: _kBlur ? 0.78 : 0.94), scheme.surfaceContainer.withValues(alpha: _kBlur ? 0.70 : 0.88)]
              : [Colors.white.withValues(alpha: _kBlur ? 0.80 : 0.94), Colors.white.withValues(alpha: _kBlur ? 0.62 : 0.84)],
        ),
      ),
      child: CustomPaint(foregroundPainter: _RimPainter(dark: dark), child: const SizedBox.expand()),
    );

    return MediaQuery(
      // Подписи не растут выше 1.15×, иначе слова переносятся и панель разваливается; на узких экранах — только обычный размер
      data: media.copyWith(textScaler: media.textScaler.clamp(maxScaleFactor: media.size.width < 380 ? 1.0 : 1.15)),
      child: Stack(clipBehavior: Clip.none, children: [
        // Под стеклом содержимое растворяется в мягком свечении: панель читается на любом фоне
        Positioned(
          left: 0,
          right: 0,
          top: -28,
          bottom: 0,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.55, 1],
                  colors: [
                    scheme.surface.withValues(alpha: 0),
                    scheme.surface.withValues(alpha: 0.72),
                    Color.alphaBlend(scheme.primary.withValues(alpha: dark ? 0.16 : 0.13), scheme.surface),
                  ],
                ),
              ),
              child: const SideFade(),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(Gap.md, Gap.xs, Gap.md, bottom),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: [BoxShadow(color: (dark ? Colors.black : scheme.primary).withValues(alpha: dark ? 0.4 : 0.14), blurRadius: 24, offset: const Offset(0, 8))],
                ),
                child: SizedBox(
                  height: GlassNavBar.height,
                  child: Stack(children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: radius,
                        child: _kBlur ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: glass) : glass,
                      ),
                    ),
                    Positioned.fill(child: _tabs(scheme, dark)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _tabs(ColorScheme scheme, bool dark) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: LayoutBuilder(builder: (context, box) {
          final tab = box.maxWidth / widget.items.length;
          return GestureDetector(
            onHorizontalDragStart: (d) {
              _under = widget.index;
              setState(() => _dragging = true);
              _drag(d.localPosition.dx, tab);
            },
            onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, tab),
            onHorizontalDragEnd: (_) => _drop(),
            onHorizontalDragCancel: _drop,
            child: CustomPaint(
              painter: _LensPainter(position: _pos, count: widget.items.length, lifted: _dragging, dark: dark, tint: scheme.primary),
              child: Row(children: [
                for (final (i, item) in widget.items.indexed)
                  Expanded(
                    child: _Tab(item: item, index: i, selected: i == widget.index, position: _pos, beat: _beat, onTap: () => widget.onSelect(i)),
                  ),
              ]),
            ),
          );
        }),
      );
}

class _Tab extends StatelessWidget {
  const _Tab({required this.item, required this.index, required this.selected, required this.position, required this.beat, required this.onTap});
  final GlassNavItem item;
  final int index;
  final bool selected;
  final Animation<double> position;
  final Animation<double> beat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GlassNavBar.height / 2),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: scheme.primary.withValues(alpha: 0.05),
        // Цвет и размер значка зависят от того, насколько близко линза: они меняются вместе с её движением
        child: AnimatedBuilder(
          animation: position,
          builder: (context, _) {
            final near = (1 - (position.value - index).abs()).clamp(0.0, 1.0);
            final color = Color.lerp(scheme.onSurfaceVariant, scheme.primary, near)!;
            return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Transform.scale(
                scale: 1 + 0.1 * near,
                child: _gesture(SizedBox(
                  width: 24,
                  height: 24,
                  child: Stack(children: [
                    if (near < 1) Icon(item.icon, size: 24, color: color.withValues(alpha: 1 - near)),
                    if (near > 0) Icon(item.activeIcon, size: 24, color: color.withValues(alpha: near)),
                  ]),
                )),
              ),
              const SizedBox(height: 2),
              // На узком экране длинная подпись («Настройки») чуть уменьшается, а не вылезает за свою вкладку
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(item.label, maxLines: 1, softWrap: false, style: theme.textTheme.labelSmall?.copyWith(color: color, letterSpacing: 0)),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _gesture(Widget icon) => !selected || item.motion == NavMotion.none
      ? icon
      : AnimatedBuilder(
          animation: beat,
          child: icon,
          builder: (context, child) => beat.value >= 1 ? child! : Transform(alignment: Alignment.center, transform: item.motion.at(beat.value), child: child),
        );
}

/// Линза под выбранной вкладкой: светлая капля с бликом по краю. Чем быстрее едет, тем сильнее вытянута.
class _LensPainter extends CustomPainter {
  _LensPainter({required this.position, required this.count, required this.lifted, required this.dark, required this.tint}) : super(repaint: position);

  final AnimationController position;
  final int count;
  final bool lifted; // держат пальцем: линза чуть крупнее
  final bool dark;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final tab = size.width / count;
    final stretch = (position.velocity.abs() * 0.028).clamp(0.0, 0.34);
    final grow = lifted ? 1.06 : 1.0;
    final width = tab * (1 + stretch) * grow;
    final height = (size.height - 10) * (1 - stretch * 0.28) * grow;
    final x = ((position.value + 0.5) * tab).clamp(width / 2 - 3, size.width - width / 2 + 3);
    final rect = Rect.fromCenter(center: Offset(x, size.height / 2), width: width, height: height);
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(height / 2));

    if (!dark) {
      canvas.drawRRect(shape.shift(const Offset(0, 3)), Paint()
        ..color = tint.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
    }
    canvas.drawRRect(shape, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? [tint.withValues(alpha: 0.30), tint.withValues(alpha: 0.14)]
            : [Colors.white, Color.alphaBlend(tint.withValues(alpha: 0.10), Colors.white)],
      ).createShader(rect));
    canvas.drawRRect(shape.deflate(0.6), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white.withValues(alpha: dark ? 0.55 : 1), Colors.white.withValues(alpha: 0.05), tint.withValues(alpha: dark ? 0.45 : 0.22)],
      ).createShader(rect));
  }

  @override
  bool shouldRepaint(_LensPainter old) => old.lifted != lifted || old.dark != dark || old.tint != tint || old.count != count || old.position != position;
}

/// Блик по краю стекла: яркий сверху слева, почти пропадает посередине и снова виден снизу справа.
class _RimPainter extends CustomPainter {
  const _RimPainter({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(0.6), Radius.circular(size.height / 2)), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? [Colors.white.withValues(alpha: 0.38), Colors.white.withValues(alpha: 0.06), Colors.white.withValues(alpha: 0.20)]
            : [Colors.white, Colors.white.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0.9)],
      ).createShader(rect));
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.dark != dark;
}
