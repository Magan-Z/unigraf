// Переключатель из нескольких равных частей с «ползунком»: выбранная часть подсвечена плашкой,
// а плашка плавно переезжает на новое место. Используется в «Поиске», «ДЗ» и «Неделе» — везде одинаково.
// Все части всегда в одну строку: длинное слово чуть уменьшается, если не влезает.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import 'press_scale.dart';
import 'surface_card.dart';

class Segment<T> {
  const Segment(this.value, this.label, {this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

class SlidingSegments<T> extends StatelessWidget {
  const SlidingSegments({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.proportional = false,
  });

  final List<Segment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Ширина частей пропорциональна длине подписи (для разной длины подписей: «Мои (0)» и «Преподаватели (1)»);
  /// по умолчанию части равны.
  final bool proportional;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = segments.length;
    final index = segments
        .indexWhere((s) => s.value == selected)
        .clamp(0, n - 1);
    final duration = Motion.of(context, const Duration(milliseconds: 380));
    // когда частей три и больше, шрифт чуть мельче у всех сразу: так длинное слово почти не ужимается и подписи выглядят одинаково
    final labelStyle = Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: n >= 3 ? 13 : null);

    // «вес» каждой части: у равных частей одинаковый
    final weights = [
      for (final s in segments)
        proportional ? (s.label.runes.length + (s.icon != null ? 3 : 0)).clamp(8, 40) : 1,
    ];
    final totalWeight = weights.fold<int>(0, (a, b) => a + b);

    // Material, а не Container: иначе всплеск от нажатия прячется под фоном
    return Material(
      color: Color.alphaBlend(scheme.primaryContainer.withValues(alpha: 0.6), cardColor(scheme)),
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            // ползунок: стоит под подписями и переезжает к выбранной части
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, box) {
                  final before = weights.take(index).fold<int>(0, (a, b) => a + b);
                  return Stack(children: [
                    AnimatedPositioned(
                      duration: duration,
                      curve: kEaseOutExpo,
                      left: box.maxWidth * before / totalWeight,
                      width: box.maxWidth * weights[index] / totalWeight,
                      top: 0,
                      bottom: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.22), blurRadius: 8, offset: const Offset(0, 2))],
                        ),
                      ),
                    ),
                  ]);
                },
              ),
            ),
            Row(
              children: [
                for (var i = 0; i < n; i++)
                  Expanded(
                    flex: weights[i],
                    child: Semantics(
                      button: true,
                      selected: i == index,
                      child: PressScale(
                        scale: 0.96,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            if (i == index) return;
                            HapticFeedback.selectionClick();
                            onChanged(segments[i].value);
                          },
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: minTouch - 8,
                            ),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                  vertical: Gap.sm,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: AnimatedDefaultTextStyle(
                                    duration: duration == Duration.zero
                                        ? Duration.zero
                                        : const Duration(milliseconds: 220),
                                    style: labelStyle.copyWith(
                                      color: i == index
                                          ? scheme.onPrimary
                                          : scheme.onSurfaceVariant,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (segments[i].icon != null) ...[
                                          Icon(
                                            segments[i].icon,
                                            size: 18,
                                            color: i == index
                                                ? scheme.onPrimary
                                                : scheme.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        Text(segments[i].label),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
