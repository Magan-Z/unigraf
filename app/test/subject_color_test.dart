// Цвет предмета одинаковый везде. Проверить и в браузере: flutter test --platform chrome test/subject_color_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/theme/subject_palette.dart';

void main() {
  test('хеш названия одинаковый в приложении и в браузере', () {
    // значения посчитаны отдельно, на Python
    expect(stableHash('Философия'), 1201386948);
    expect(stableHash('Графический дизайн'), 3167672991);
    expect(stableHash('Управление проектами'), 1503890311);
  });
}
