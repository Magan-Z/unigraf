// Цвет предмета одинаковый везде. Проверить и в браузере: flutter test --platform chrome test/subject_color_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/features/common/surface_card.dart';
import 'package:unigraf/theme/brand_colors.dart';
import 'package:unigraf/theme/subject_palette.dart';
import 'package:flutter/material.dart';

void main() {
  test('хеш названия одинаковый в приложении и в браузере', () {
    // значения посчитаны отдельно, на Python
    expect(stableHash('Философия'), 1201386948);
    expect(stableHash('Графический дизайн'), 3167672991);
    expect(stableHash('Управление проектами'), 1503890311);
  });

  test('у предметов одной группы разные цвета, пока хватает палитры; порядок в расписании не важен', () {
    final subjects = ['Физическая культура', 'Управление проектами', 'Философия', 'Иностранный язык', 'Аккаунтинг и аудит', 'ЧТК и этика', 'Базы данных', 'Экономика', 'Статистика', 'Право'];
    final colors = distinctColors(subjects);
    expect(colors.values.toSet().length, subjects.length);
    expect(distinctColors(subjects.reversed), colors);
    // предметов больше, чем цветов: повторы распределены поровну
    final many = distinctColors([for (var i = 0; i < 25; i++) 'Предмет $i']);
    final times = [for (var c = 0; c < subjectPaletteSize; c++) many.values.where((v) => v == c).length];
    expect(times.every((t) => t == 2 || t == 3), isTrue);
  });

  test('цветной текст читается и на белой карточке, и на своём мягком фоне', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
      return x > y ? x / y : y / x;
    }

    for (final dark in [false, true]) {
      final scheme = BrandColors.scheme(AppPalette.ocean, dark ? Brightness.dark : Brightness.light);
      for (var i = 0; i < subjectPaletteSize; i++) {
        final tone = subjectToneByIndex(i, scheme.brightness);
        for (final bg in [tone.container, cardColor(scheme)]) {
          expect(contrast(tone.strong, bg), greaterThanOrEqualTo(4.5), reason: '${subjectColorNames[i]}, тёмная: $dark');
        }
      }
    }
  });
}
