// Карточка нового вида: белая (в тёмной теме чуть светлее фона) с мягкой тенью. Цвет предмета живёт не в фоне карточки,
// а в табличке аудитории, типе занятия и точке на дорожке: глаз сразу видит главное, а экран остаётся спокойным.

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Фон карточек: белый на светлой теме, приподнятый серый на тёмной.
Color cardColor(ColorScheme s) => s.brightness == Brightness.light ? s.surfaceContainerLowest : s.surfaceContainerHigh;

/// Мягкая тень под карточкой. В тёмной теме теней не видно, поэтому их нет.
List<BoxShadow> cardShadow(ColorScheme s, {Color? tint, bool lifted = false}) => s.brightness == Brightness.dark
    ? const []
    : [
        BoxShadow(
          color: (tint ?? s.primary).withValues(alpha: lifted ? 0.16 : 0.06),
          blurRadius: lifted ? 22 : 12,
          offset: Offset(0, lifted ? 8 : 3),
        ),
      ];

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({super.key, required this.child, this.radius = Radii.lg + 2, this.color, this.border, this.tint, this.lifted = false});

  final Widget child;
  final double radius;
  final Color? color;
  final Color? border;

  /// Оттенок тени (цвет предмета у идущей пары).
  final Color? tint;
  final bool lifted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), boxShadow: cardShadow(scheme, tint: tint, lifted: lifted)),
      child: Material(
        color: color ?? cardColor(scheme),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: border == null ? BorderSide.none : BorderSide(color: border!, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
