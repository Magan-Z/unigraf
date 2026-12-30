// Текст, у которого слова не рвутся посреди слова. Обычный Text при нехватке места переносит длинное слово
// по буквам («Технологическое пр / едпринимательство»). Здесь шрифт слегка уменьшается так, чтобы самое
// длинное слово поместилось в строку целиком; сами строки при этом переносятся как обычно.

import 'package:flutter/material.dart';

class WordFitText extends StatelessWidget {
  const WordFitText(
    this.text, {
    super.key,
    this.style,
    this.trailing,
    this.minScale = 0.6,
  });

  final String text;
  final TextStyle? style;

  /// Что поставить после текста в той же строке (например, значок «есть ДЗ»).
  final InlineSpan? trailing;

  /// Насколько можно уменьшать шрифт (0.6 = до 60%). Дальше слово всё же перенесётся.
  final double minScale;

  /// Измерять текст дорого, а слова в расписании одни и те же, поэтому измеренную ширину помним.
  /// Цвет на ширину не влияет, поэтому в ключ не входит.
  static final Map<Object, double> _widths = {};

  static double _wordWidth(String word, TextStyle style, TextScaler scaler, TextDirection direction) {
    final key = (word, style.fontFamily, style.fontSize, style.fontWeight, style.letterSpacing, scaler);
    final known = _widths[key];
    if (known != null) return known;
    if (_widths.length > 2000) _widths.clear();
    final painter = TextPainter(text: TextSpan(text: word, style: style), textDirection: direction, textScaler: scaler)..layout();
    final width = painter.width;
    painter.dispose();
    return _widths[key] = width;
  }

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        var factor = 1.0;
        final maxWidth = constraints.maxWidth;
        if (maxWidth.isFinite) {
          for (final word in text.split(RegExp(r'\s+'))) {
            if (word.length < 6) continue; // короткие слова и так помещаются
            final width = _wordWidth(word, base, scaler, Directionality.of(context));
            if (width > maxWidth) {
              final need = maxWidth / width * 0.98;
              if (need < factor) factor = need;
            }
          }
        }
        factor = factor.clamp(minScale, 1.0);
        final fitted = factor < 1.0
            ? base.copyWith(fontSize: (base.fontSize ?? 14) * factor)
            : base;
        return Text.rich(
          TextSpan(text: text, children: [if (trailing != null) trailing!]),
          style: fitted,
        );
      },
    );
  }
}
