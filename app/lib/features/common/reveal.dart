// Мягкое появление элементов списка: каждый следующий чуть позже предыдущего (волной сверху вниз).
// Если в системе выключены анимации, всё показывается сразу. Элемент, который появился посреди прокрутки, тоже
// показывается сразу: он и так въезжает вместе со списком, а проявление каждой строки тормозило бы прокрутку.

import 'package:flutter/material.dart';

import '../../theme/next_design.dart';
import '../../theme/tokens.dart';

class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.index, required this.child});

  /// Порядковый номер в списке: чем он больше, тем позже появится элемент (после 8-го задержка не растёт).
  final int index;
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> {
  bool? _instant; // решается один раз, при появлении

  int get index => widget.index;
  Widget get child => widget.child;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _instant ??= Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, Motion.slow);
    if (duration == Duration.zero || _instant!) return child;
    if (kNextDesign) return _next(context);
    final delay = Duration(milliseconds: 45 * index.clamp(0, 8));
    final total = duration + delay;
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Motion.enter),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
      ),
      child: child,
    );
  }

  /// Новый вид: короткая волна (не дольше 6 карточек), лёгкий подъём и едва заметное увеличение.
  /// Быстрее старого: ждать, пока всё «приедет», не нужно.
  Widget _next(BuildContext context) {
    final delay = Duration(milliseconds: 40 * index.clamp(0, 6));
    const duration = Duration(milliseconds: 360);
    final total = duration + delay;
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: kEaseOutExpo),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: Transform.scale(scale: 0.985 + 0.015 * t, alignment: Alignment.topCenter, child: child),
        ),
      ),
      child: child,
    );
  }
}
