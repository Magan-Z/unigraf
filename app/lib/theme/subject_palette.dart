// Цвета предметов. У каждого предмета свой постоянный цвет (по названию): глаз быстро находит
// «свою» пару в списке. Палитра подобрана вручную из 10 разнесённых оттенков, одинаково
// аккуратно выглядящих в светлой и тёмной теме. Цвет никогда не единственный признак: рядом всегда название.

import 'package:flutter/material.dart';

class SubjectTone {
  const SubjectTone({required this.accent, required this.container, required this.onContainer, required this.strong});

  /// Насыщенный цвет: полоска слева, рамка таблички с аудиторией, прогресс.
  final Color accent;

  /// Мягкий фон карточки.
  final Color container;

  /// Цвет текста и значков поверх мягкого фона (контраст ≥ 4.5:1).
  final Color onContainer;

  /// Цветной текст: номер аудитории и тип занятия. Насыщеннее, чем [onContainer], но читается и на белой карточке,
  /// и на мягком фоне [container] (контраст ≥ 4.5:1).
  final Color strong;
}

// (акцент светлой темы, фон светлой, акцент тёмной, фон тёмной)
const _palette = <(Color, Color, Color, Color)>[
  (Color(0xFF0E8F86), Color(0xFFD6F0EC), Color(0xFF5CD6C9), Color(0xFF12403D)), // бирюза
  (Color(0xFF4F5BD5), Color(0xFFE2E5FB), Color(0xFFA5ADFF), Color(0xFF262C5E)), // индиго
  (Color(0xFFC23B67), Color(0xFFFBE0E9), Color(0xFFFF9DBD), Color(0xFF5A1C32)), // роза
  (Color(0xFFB8740A), Color(0xFFFBEBCB), Color(0xFFF7C873), Color(0xFF46371C)), // янтарь
  (Color(0xFF3F8F3A), Color(0xFFDDF0D8), Color(0xFF8FD987), Color(0xFF1F4119)), // зелень
  (Color(0xFF8A4FC7), Color(0xFFEBDDF8), Color(0xFFCBA3F0), Color(0xFF3F2260)), // фиалка
  (Color(0xFFD2552F), Color(0xFFFCE0D6), Color(0xFFFFA586), Color(0xFF5C2413)), // коралл
  (Color(0xFF1B7FC0), Color(0xFFD9ECF9), Color(0xFF86C6F2), Color(0xFF12395A)), // небо
  (Color(0xFF7A8A12), Color(0xFFEBF0C6), Color(0xFFCFE07A), Color(0xFF35401F)), // олива
  (Color(0xFF566676), Color(0xFFE1E6EB), Color(0xFFA9B7C4), Color(0xFF28313A)), // сланец
];

/// Устойчивый хеш строки (FNV-1a): один и тот же предмет всегда получает один и тот же цвет,
/// на любом телефоне, в браузере и после обновления приложения.
/// Умножение разбито на две половины: в браузере числа точны только до 2^53, и прямое умножение там
/// теряло младшие знаки, из-за чего цвета в веб-версии отличались от APK.
int stableHash(String text) {
  const prime = 0x01000193;
  var hash = 0x811C9DC5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    final high = ((hash >>> 16) * prime) & 0xFFFF;
    hash = ((hash & 0xFFFF) * prime + high * 0x10000) & 0xFFFFFFFF;
  }
  return hash;
}

SubjectTone subjectTone(String subject, Brightness brightness) => subjectToneByIndex(stableHash(subject), brightness);

/// Раздаёт предметам одной группы разные цвета. Сначала каждый получает «свой» цвет по названию; если он уже занят,
/// берётся наименее занятый. Порядок по алфавиту, поэтому на всех устройствах с одним расписанием цвета одинаковы.
Map<String, int> distinctColors(Iterable<String> subjects) {
  final names = subjects.toSet().toList()..sort();
  final used = List.filled(_palette.length, 0);
  final result = <String, int>{};
  for (final name in names) {
    final own = stableHash(name) % _palette.length;
    if (used[own] == 0) {
      result[name] = own;
      used[own]++;
    }
  }
  for (final name in names) {
    if (result.containsKey(name)) continue;
    final own = stableHash(name) % _palette.length;
    var best = own;
    for (var i = 1; i < _palette.length; i++) {
      final color = (own + i) % _palette.length;
      if (used[color] < used[best]) best = color;
    }
    result[name] = best;
    used[best]++;
  }
  return result;
}

/// Цвета по номеру из палитры (номер берётся по модулю — подойдёт и хеш).
SubjectTone subjectToneByIndex(int index, Brightness brightness) =>
    (brightness == Brightness.dark ? _darkTones : _lightTones)[index % _palette.length];

// Считаются один раз: цвета нужны каждой карточке при каждой перерисовке
final _darkTones = [
  for (final (_, _, accent, container) in _palette)
    SubjectTone(accent: accent, container: container, onContainer: _tint(accent, 0.88), strong: accent),
];
final _lightTones = [
  for (final (accent, container, _, _) in _palette)
    SubjectTone(accent: accent, container: container, onContainer: _tint(accent, 0.17), strong: _readable(accent, container)),
];

/// Затемняет цвет ровно настолько, чтобы он читался на фоне [on].
Color _readable(Color color, Color on) {
  var hsl = HSLColor.fromColor(color);
  while (_contrast(hsl.toColor(), on) < 4.7) {
    hsl = hsl.withLightness(hsl.lightness - 0.01);
  }
  return hsl.toColor();
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

/// Тот же оттенок, но заданной светлоты — для читаемого текста на мягком фоне.
Color _tint(Color color, double lightness) => HSLColor.fromColor(color).withLightness(lightness).withSaturation(0.55).toColor();

/// Названия цветов палитры — для выбора в настройках предметов и для озвучки (TalkBack).
const subjectColorNames = ['Бирюзовый', 'Индиго', 'Розовый', 'Янтарный', 'Зелёный', 'Фиолетовый', 'Коралловый', 'Голубой', 'Оливковый', 'Сланцевый'];

/// Для проверок: размер палитры.
int get subjectPaletteSize => _palette.length;
