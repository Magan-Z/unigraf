"""Разбор текста ячейки: «Предмет Фамилия И.О. Аудитория» → отдельные поля."""

import re
from dataclasses import dataclass


@dataclass
class ParsedCell:
    subject: str
    teacher: str | None
    room: str | None
    tags: list[str]


# Пометки физ-ры: «(юноши)» → male, «(девушки)» → female
TAG_PATTERNS = {
    "male": re.compile(r"\(\s*юноши\s*\)", re.IGNORECASE),
    "female": re.compile(r"\(\s*девушки\s*\)", re.IGNORECASE),
}

# Аудитория в самом конце строки. Пробел перед ней не обязателен («Батаева П.С.2-05»).
#   2-05, 3-120, 4-02а  |  3 корпус  |  читальный зал (1 этаж)  |  РТПЦ (радиотелецентр)
ROOM = r"(?<!\d)\d-\d{2,3}[а-я]?|\d\s*корпус|читальный зал(?:\s*\(.*?\))?|РТПЦ"
ROOM_RE = re.compile(rf"\s*({ROOM})\s*$", re.IGNORECASE)

# Преподаватель в конце строки: Фамилия (можно двойную и с лишней точкой) + инициалы.
# Инициалы бывают такие: «А.», «А.Х.», «М.С-У.», «М-Х.Р.», «А.А», «С-М.».
SURNAME = r"[А-ЯЁ][а-яё]+(?:-[А-ЯЁ][а-яё]+)?\.?"
INITIAL = r"[А-ЯЁ](?:-[А-ЯЁ])?"
INITIALS = rf"{INITIAL}\.(?:\s?{INITIAL}\.?)?"
TEACHER_RE = re.compile(rf"(?:^|\s)({SURNAME}\s+{INITIALS})\s*$")

# «Преподаватель кабинет» внутри строки — для клеток, где двое ведут одновременно
PAIR_RE = re.compile(rf"(?<!\S)({SURNAME}\s+{INITIALS})\s*[,;]?\s*({ROOM})")


def has_letters(text: str) -> bool:
    """Есть ли в клетке буквы: «.» или «-» — не занятие."""
    return any(ch.isalpha() for ch in text)


def split_parallel(text: str) -> list[str]:
    """«Иностранный язык Токаева А.С. 3-10 Джукаева М.А. 3-14» → по строке на каждого преподавателя.

    Делим только если после предмета идут подряд пары «преподаватель кабинет» и больше ничего;
    иначе возвращаем клетку как есть.
    """
    matches = list(PAIR_RE.finditer(text))
    if len(matches) < 2:
        return [text]
    subject = text[: matches[0].start()].strip(" ,;/")
    between = [text[a.end() : b.start()] for a, b in zip(matches, matches[1:])]
    if not subject or any(gap.strip(" ,;/.") for gap in between + [text[matches[-1].end() :]]):
        return [text]
    return [f"{subject} {m.group(1).rstrip('.')}. {m.group(2)}" for m in matches]


def apply_fixes(text: str, fixes: dict[str, str]) -> str:
    """Исправляет опечатки по словарю из config.json (subjectFixes)."""
    for wrong, right in fixes.items():
        text = text.replace(wrong, right)
    return text


def parse(raw: str, fixes: dict[str, str] | None = None) -> ParsedCell:
    """Разбирает текст ячейки (уже без лишних пробелов) на предмет, преподавателя, аудиторию и теги."""
    rest = apply_fixes(raw, fixes or {})

    # Теги физ-ры
    tags = []
    for tag, pattern in TAG_PATTERNS.items():
        if pattern.search(rest):
            tags.append(tag)
            rest = pattern.sub(" ", rest)
    rest = " ".join(rest.split()).rstrip(" /")  # «… 4-28/» — лишняя черта в конце клетки

    # Аудитория — с конца строки
    room = None
    match = ROOM_RE.search(rest)
    if match:
        room = " ".join(match.group(1).split())
        rest = rest[: match.start()].strip()

    # Преподаватель — с конца того, что осталось
    teacher = None
    match = TEACHER_RE.search(rest)
    if match:
        teacher = match.group(1)
        rest = rest[: match.start()].strip()

    subject = rest.strip(" ,;") or raw
    return ParsedCell(subject=subject, teacher=teacher, room=room, tags=tags)
