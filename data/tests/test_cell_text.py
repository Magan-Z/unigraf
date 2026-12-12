"""Разбор текста ячейки (таблица cell_text из §11 АРХИТЕКТУРА.md)."""

import pytest

from schedule_parser.cell_text import parse

CASES = [
    # вход, предмет, преподаватель, аудитория
    ("Аккаунтинг и аудит Батаева П.С.2-05", "Аккаунтинг и аудит", "Батаева П.С.", "2-05"),
    (
        "Администрирование в инфокоммуникационных системах Базаев А.А",
        "Администрирование в инфокоммуникационных системах", "Базаев А.А", None,
    ),
    (
        "Проектирование программного обеспечения Аюбов. С-М. 3-08",
        "Проектирование программного обеспечения", "Аюбов. С-М.", "3-08",
    ),
    (
        "Программирование на Python Умархаджиев М-Х.Р. 3-08",
        "Программирование на Python", "Умархаджиев М-Х.Р.", "3-08",
    ),
    ("Правоведение Азиева П.З. читальный зал (1 этаж)", "Правоведение", "Азиева П.З.", "читальный зал (1 этаж)"),
    (
        "Физическая культура и спорт (юноши) Навурбиев А.В. 3 корпус",
        "Физическая культура и спорт", "Навурбиев А.В.", "3 корпус",
    ),
    # Дополнительные случаи из реального файла
    ("Введение в специальность Мальсагов Б.С 2-23", "Введение в специальность", "Мальсагов Б.С", "2-23"),
    ("Информатика Абубакаров М. 3-12", "Информатика", "Абубакаров М.", "3-12"),
    ("Теория связи Аюбов С-М. 2-21", "Теория связи", "Аюбов С-М.", "2-21"),
    ("Технологическое предпринимательство Халиев М.С-У. 2-05", "Технологическое предпринимательство", "Халиев М.С-У.", "2-05"),
]


@pytest.mark.parametrize("raw, subject, teacher, room", CASES)
def test_parse(raw: str, subject: str, teacher: str | None, room: str | None) -> None:
    parsed = parse(raw)
    assert parsed.subject == subject
    assert parsed.teacher == teacher
    assert parsed.room == room


def test_pe_tags() -> None:
    assert parse("Физическая культура и спорт (юноши) Навурбиев А.В. 3 корпус").tags == ["male"]
    assert parse("Физическая культура и спорт (девушки) Магомадова Я.Г. 3 корпус").tags == ["female"]
    assert parse("Философия Кутаев А.Х. 3-01").tags == []


def test_subject_fixes() -> None:
    fixes = {"Аккаутинг": "Аккаунтинг"}
    parsed = parse("Аккаутинг и аудит Батаева П.С. 2-13", fixes)
    assert parsed.subject == "Аккаунтинг и аудит"


def test_unrecognized_text_keeps_raw_as_subject() -> None:
    parsed = parse("Батаева П.С.")
    assert parsed.teacher == "Батаева П.С."
    assert parsed.subject == "Батаева П.С."  # предмет пустой → берём исходный текст


def test_teacher_typo_fix_from_config() -> None:
    """Опечатка в инициалах из config.json (subjectFixes) исправляется и в фамилии преподавателя."""
    fixes = {"Батукаева А.С.": "Батукаева А.Р."}
    parsed = parse("Правоведение Батукаева А.С. 3-08", fixes)
    assert parsed.teacher == "Батукаева А.Р."
    assert parsed.room == "3-08"
    # другой преподаватель не затрагивается
    assert parse("Правоведение Азиева П.З. 3-08", fixes).teacher == "Азиева П.З."



def test_teacher_typo_fixes_from_config() -> None:
    import json
    from pathlib import Path

    fixes = json.loads((Path(__file__).parent.parent / "config.json").read_text(encoding="utf-8"))["subjectFixes"]
    assert parse("Биометрия Иноркаев В.А-Р. 2-05", fixes).teacher == "Инаркаев В.А-Р."
    assert parse("Информатика Абубакаров М. С-С. 3-12", fixes).teacher == "Абубакаров М.С-С."


def test_second_file_teacher_typo_fixes_from_config() -> None:
    import json
    from pathlib import Path

    fixes = json.loads((Path(__file__).parent.parent / "config.json").read_text(encoding="utf-8"))["subjectFixes"]
    assert parse("Экономика Абубакаров А.В. 4-04", fixes).teacher == "Абубакаров М.В."
    assert parse("Радиоэлектроника Мустафаев Т.А. 3-31", fixes).teacher == "Мустафаев Г.А."
    assert parse("Иностранный язык Токаева А.А. 3-12", fixes).teacher == "Токаева А.С."
    cell = parse("Нелинейные дифференциальные уравнения Константину Р. 4-16", fixes)
    assert (cell.teacher, cell.room) == ("Константину-Ризос С.Г.", "4-16")
    cell = parse("Математические методы в профессиональной деятельности Хасанова З. 4-39", fixes)
    assert (cell.teacher, cell.room) == ("Хасанова З.А.", "4-39")
    # полные инициалы другого человека не затрагиваются
    assert parse("Философия Хасанова З.С. 3-08", fixes).teacher == "Хасанова З.С."

