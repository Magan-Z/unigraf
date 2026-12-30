// Мягкий свет в верхней части «Сегодня»: оттенок ближайшей пары. Листаете дни, и свет плавно меняет цвет.
// Это обычный градиент без размытия, поэтому на скорость не влияет.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_state.dart';
import '../../theme/tokens.dart';

/// Предмет, цветом которого светится верх экрана (null — цвет темы).
final ambientSubjectProvider = Provider((ref) {
  final subject = ValueNotifier<String?>(null);
  ref.onDispose(subject.dispose);
  return subject;
});

class AmbientGlow extends ConsumerWidget {
  const AmbientGlow({super.key, required this.visible});

  /// Свет есть только на «Сегодня»; на других вкладках гаснет.
  final bool visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final styles = ref.watch(subjectStylesProvider);
    final dark = theme.brightness == Brightness.dark;
    return IgnorePointer(
      child: ValueListenableBuilder<String?>(
        valueListenable: ref.watch(ambientSubjectProvider),
        builder: (context, subject, _) {
          final base = subject == null ? scheme.primaryContainer : styles.tone(subject, theme.brightness).container;
          return TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: base.withValues(alpha: visible ? (dark ? 0.55 : 0.85) : 0)),
            duration: Motion.of(context, const Duration(milliseconds: 500)),
            curve: Curves.easeOut,
            builder: (context, color, _) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color!, color.withValues(alpha: 0)]),
              ),
              child: const SizedBox(height: 260, width: double.infinity, child: SideFade()),
            ),
          );
        },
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
