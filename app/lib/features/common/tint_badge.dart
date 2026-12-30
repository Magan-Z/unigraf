// Плашка со значком: мягкий фон и насыщенный значок одного из цветов палитры предметов. Один и тот же вид у строк
// настроек и действий с парой: строку проще найти по цвету, а смысл всё равно несёт подпись.

import 'package:flutter/material.dart';

import '../../theme/subject_palette.dart';

/// Цвета плашек по смыслу (номера в палитре предметов).
abstract final class Hue {
  static const teal = 0, indigo = 1, rose = 2, amber = 3, green = 4, violet = 5, coral = 6, sky = 7, slate = 9;
}

class TintBadge extends StatelessWidget {
  const TintBadge(this.icon, {super.key, required this.tone, this.size = 40});

  /// Плашка цвета [hue] из [Hue].
  TintBadge.hue(this.icon, int hue, Brightness brightness, {super.key, this.size = 40}) : tone = subjectToneByIndex(hue, brightness);

  final IconData icon;
  final SubjectTone tone;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: tone.container, borderRadius: BorderRadius.circular(size * 0.32)),
          child: Icon(icon, size: size * 0.55, color: tone.strong),
        ),
      );
}
