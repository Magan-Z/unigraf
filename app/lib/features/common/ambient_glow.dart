// Мягкий свет в верхней части «Сегодня» в цвете темы. Один и тот же для всех дней: при листании ничего не перекрашивается.
// Это обычный градиент без размытия, поэтому на скорость не влияет.

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

class AmbientGlow extends StatelessWidget {
  const AmbientGlow({super.key, required this.visible});

  /// Свет есть только на «Сегодня»; на других вкладках гаснет.
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.primaryContainer.withValues(alpha: scheme.brightness == Brightness.dark ? 0.55 : 0.65);
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: Motion.of(context, const Duration(milliseconds: 300)),
        curve: Curves.easeOut,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color, color.withValues(alpha: 0)]),
          ),
          child: const SizedBox(height: 260, width: double.infinity, child: SideFade()),
        ),
      ),
    );
  }
}

/// На компьютере приложение стоит колонкой посередине окна: у её краёв свечение сходит на нет, а не обрывается линией.
/// На телефоне ничего не рисует.
class SideFade extends StatelessWidget {
  const SideFade({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (MediaQuery.sizeOf(context).width <= box.maxWidth + 1) return const SizedBox.expand();
        final page = Theme.of(context).colorScheme.surface;
        final clear = page.withValues(alpha: 0);
        return DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(stops: const [0, 0.22, 0.78, 1], colors: [page, clear, clear, page])),
          child: const SizedBox.expand(),
        );
      });
}
