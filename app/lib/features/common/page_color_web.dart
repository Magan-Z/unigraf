import 'dart:ui';

import 'package:web/web.dart' as web;

/// Меняем обе метки theme-color из index.html (для светлой и тёмной темы телефона): тему могли выбрать в самом приложении,
/// и она не обязана совпадать с темой телефона. Свою метку Flutter добавляет ниже, а браузер берёт первую подходящую.
void setPageColor(Color color) {
  final css = '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  final metas = web.document.querySelectorAll('meta[name="theme-color"][media]');
  for (var i = 0; i < metas.length; i++) {
    (metas.item(i) as web.HTMLMetaElement).content = css;
  }
  (web.document.documentElement as web.HTMLElement?)?.style.backgroundColor = css;
  web.document.body?.style.backgroundColor = css;
}
