"""Готовит кэш приложения для браузера: подставляет в sw.js список файлов и «отпечаток» сборки.

Запуск (из scripts/build_web.sh):  python3 scripts/make_sw.py app/build/web [префикс кэша]
Отпечаток считается по всем файлам приложения, КРОМЕ встроенной копии расписания: так, пока код приложения
не менялся, обновление расписания не заставляет всех заново скачивать 5 МБ.
"""
import hashlib
import json
import os
import sys

root = sys.argv[1]
prefix = sys.argv[2] if len(sys.argv) > 2 else "unigraf-app-"
SKIP_DIRS = ("canvaskit/",)  # движок кладётся отдельно (sw.js выбирает нужную версию)
SKIP_NAMES = {"sw.js", "flutter_service_worker.js", "drift_worker.dart", "NOTICES", "version.json"}
SKIP_SUFFIXES = (".map", ".deps", ".symbols")
# Само приложение лежит в двух сборках (обычная и WebAssembly), человеку нужна одна: её добавляет в кэш sw.js.
# В отпечаток входят обе.
ENGINE_PREFIX = "main.dart."

files = []
for folder, _, names in os.walk(root):
    for name in names:
        rel = os.path.relpath(os.path.join(folder, name), root).replace(os.sep, "/")
        if name.startswith(".") or name in SKIP_NAMES or rel.startswith(SKIP_DIRS) or rel.endswith(SKIP_SUFFIXES):
            continue
        files.append(rel)
files.sort()

digest = hashlib.sha1()
for rel in files:
    if "/schedule/" in rel:
        continue
    digest.update(rel.encode())
    digest.update(open(os.path.join(root, rel), "rb").read())
# Движок тоже влияет на работу приложения: его отпечаток лежит в flutter_bootstrap.js, так что он уже учтён.

# Страница открывается и по адресу «app/», а не только «app/index.html»
listed = ["./"] + [f for f in files if not f.startswith(ENGINE_PREFIX)]
path = os.path.join(root, "sw.js")
text = open(path, encoding="utf-8").read()
text = text.replace("__PREFIX__", prefix).replace("__BUILD__", digest.hexdigest()[:12]).replace("__FILES__", json.dumps(listed, ensure_ascii=False))
open(path, "w", encoding="utf-8").write(text)
print(f"sw.js: {len(listed)} файлов, сборка {digest.hexdigest()[:12]}")
