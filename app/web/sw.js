'use strict';
// Кэш приложения для браузера. После первого запуска всё открывается сразу и работает без интернета.
// Файл при сборке дополняется скриптом scripts/make_sw.py: в две строки ниже он подставляет «отпечаток» сборки
// и список файлов приложения. Новая сборка = новый отпечаток = новый кэш (старый удаляется).

const BUILD = '__BUILD__';
const FILES = __FILES__;
// Префикс разный у обычной и тестовой версии, иначе они стирали бы кэш друг друга
const PREFIX = '__PREFIX__';
const CACHE = PREFIX + BUILD;

// Приложение и рисовальный движок бывают в нескольких вариантах (WebAssembly для свежих Chrome/Edge, обычный для остальных).
// Какой нужен, решает загрузчик Flutter, поэтому страница сама присылает список файлов, которые она загрузила
// (см. index.html), а при обновлении берём те же файлы, что лежали в прошлом кэше.
const ENGINE = /^(main\.dart\.|canvaskit\/)/;
const WASM = ['main.dart.wasm', 'main.dart.mjs', 'canvaskit/skwasm.js', 'canvaskit/skwasm.wasm'];

async function engineFiles() {
  const names = new Set();
  const scope = self.registration.scope;
  for (const key of await caches.keys()) {
    if (!key.startsWith(PREFIX)) continue;
    for (const request of await (await caches.open(key)).keys()) {
      const name = request.url.startsWith(scope) ? request.url.slice(scope.length).split('?')[0] : '';
      if (ENGINE.test(name)) names.add(name);
    }
  }
  // Переход с версии, где была только обычная сборка: следующий запуск в Chrome возьмёт уже WebAssembly,
  // и он должен открыться даже без интернета
  if (names.has('main.dart.js') && !names.has('main.dart.wasm') && typeof Intl.v8BreakIterator !== 'undefined'
      && WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 95, 1, 120, 0]))) {
    WASM.forEach((name) => names.add(name));
  }
  return [...names];
}

// Встроенная копия расписания меняется чаще самого приложения: отдаём из кэша сразу, но тихо обновляем
const SCHEDULE = /\/assets\/assets\/schedule\//;

self.addEventListener('install', (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    // 'no-cache' = спросить у сайта «изменился ли файл?»; если нет, скачивать заново не нужно
    await Promise.all([...FILES, ...await engineFiles()].map((name) =>
      cache.add(new Request(name, { cache: 'no-cache' })).catch(() => {})));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith(PREFIX) && key !== CACHE) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});

// Страница сообщает, какие файлы приложения и движка ей понадобились: докладываем в кэш недостающие
self.addEventListener('message', (event) => {
  const list = event.data && event.data.engine;
  if (!Array.isArray(list)) return;
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    for (const name of list) {
      if (typeof name !== 'string' || !ENGINE.test(name)) continue;
      if (!(await cache.match(name))) await cache.add(new Request(name, { cache: 'no-cache' })).catch(() => {});
    }
    // Работает сборка WebAssembly: обычная, оставшаяся от прошлой версии, больше не нужна и только занимает место
    if (list.includes('main.dart.wasm')) {
      for (const name of ['main.dart.js', 'canvaskit/chromium/canvaskit.js', 'canvaskit/chromium/canvaskit.wasm']) await cache.delete(name);
    }
  })());
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  // Только файлы самого приложения; сервер группы и расписание из интернета идут мимо кэша
  if (url.origin !== self.location.origin || !url.pathname.startsWith(new URL(self.registration.scope).pathname)) return;
  event.respondWith(answer(request, url));
});

async function answer(request, url) {
  const cache = await caches.open(CACHE);
  // ignoreSearch: адрес «app/?что-то» и «app/» — одна и та же страница
  const saved = await cache.match(request, { ignoreSearch: true });
  if (saved) {
    if (SCHEDULE.test(url.pathname)) refresh(cache, request);
    return saved;
  }
  try {
    const fresh = await fetch(request);
    if (fresh.ok && fresh.status === 200) cache.put(request, fresh.clone());
    return fresh;
  } catch (error) {
    // Нет интернета и файла нет в кэше: для страницы отдаём главную, для остального — обычная ошибка
    if (request.mode === 'navigate') {
      const home = await cache.match('index.html', { ignoreSearch: true });
      if (home) return home;
    }
    throw error;
  }
}

function refresh(cache, request) {
  fetch(request, { cache: 'no-cache' })
    .then((fresh) => { if (fresh.ok && fresh.status === 200) cache.put(request, fresh); })
    .catch(() => {});
}
