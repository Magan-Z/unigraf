{{flutter_js}}
{{flutter_build_config}}

// Свой кэш приложения лежит в sw.js и включается из index.html. Встроенный в Flutter кэш выключен (его убирают из Flutter),
// поэтому настройки serviceWorkerSettings здесь не передаём — иначе он заменил бы наш.
//
// canvasKitForceMultiSurfaceRasterizer: рисовать сразу на видимый холст. Без этого Flutter в Chrome рисует каждый кадр
// на невидимом холсте и копирует его целиком на экран; на слабой графике это стоило четверти кадров при прокрутке.
// Свежие Chrome и Edge берут сборку WebAssembly, остальные браузеры — обычную.
// Ограничение Chrome на Android в 60 кадров обходит flutter_shim.js (подключён в index.html).
//
// Проверочные адреса для сравнения на телефоне: ?engine=js — обычная сборка, ?engine=old — как было до версии 0.7.
var engine = (/[?&]engine=(js|old)\b/.exec(location.search) || [])[1];
_flutter.loader.load({
  config: Object.assign(
    { canvasKitForceMultiSurfaceRasterizer: engine !== 'old', suppressMultithreadingWarning: true },
    engine ? { renderer: 'canvaskit' } : {}
  ),
});
