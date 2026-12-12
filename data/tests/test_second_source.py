"""Второй файл расписания (математика, ПМИ, физика, радиофизика) и всё, что из-за него пришлось добавить."""

import copy

import openpyxl
import pytest

from schedule_parser.cell_text import parse, split_parallel
from schedule_parser.extract import extract_sources
from schedule_parser.layout import LayoutError, find_layout
from schedule_parser.models import Group
from schedule_parser.publish import group_documents
from schedule_parser.sheet import MergedSheet
from schedule_parser.validate import validate

from conftest import DATA_DIR


@pytest.fixture(scope="module")
def all_groups(all_sheets: dict[str, list[Group]]) -> dict[str, Group]:
    return {g.id: g for gs in all_sheets.values() for g in gs}


def test_groups_are_added_to_the_same_forms(all_sheets, sheets) -> None:
    assert list(all_sheets) == list(sheets)  # новых форм обучения не появилось
    assert all(len(all_sheets[name]) > len(sheets[name]) for name in sheets)
    assert validate(all_sheets, None) == []


def test_old_groups_do_not_change(all_groups, groups) -> None:
    """Иначе у старост слетят правки: они привязаны к отпечатку расписания группы."""
    for group_id, group in groups.items():
        assert all_groups[group_id].info_dict() == group.info_dict()
        assert [l.to_dict() for l in all_groups[group_id].lessons] == [l.to_dict() for l in group.lessons]


def test_space_before_dash_does_not_lose_a_group(all_groups) -> None:
    # В файле написано «ОЗФО-РФ -26 (14)»
    for year in ("26", "25", "24"):
        assert all_groups[f"ozfo-ozfo-rf-{year}"].title == f"ОЗФО-РФ-{year}"
        assert all_groups[f"ozfo-ozfo-rf-{year}"].lessons


def test_extra_magistracy_sheet(all_groups) -> None:
    group = all_groups["mag-ozfo-m-m-26"]
    assert (group.form, group.course) == ("mag", 1)


def test_two_teachers_in_one_cell_become_two_lessons() -> None:
    # Без привязки к нынешнему файлу: публикация гоняет тесты, и новое расписание не должно на них падать
    parts = split_parallel("Иностранный язык Токаева А.С, 3-11 Амирхажиев Н.У. 4-07")
    cells = [parse(p) for p in parts]
    assert [(c.subject, c.teacher, c.room) for c in cells] == [
        ("Иностранный язык", "Токаева А.С.", "3-11"),
        ("Иностранный язык", "Амирхажиев Н.У.", "4-07"),
    ]


@pytest.mark.parametrize("cell", [
    "Философия Кутаев А.Х. 3-01",
    "Иностранный язык Идразова Э.С-А. 2-16",
    "Физическая культура и спорт Навурбиев А.В. 3 корпус",
    "Сети Алиев И.М. 3-31 (только вторая неделя)",
])
def test_ordinary_cells_are_not_split(cell) -> None:
    assert split_parallel(cell) == [cell]


def test_junk_cells_and_special_rooms(all_groups) -> None:
    lessons = [l for g in all_groups.values() for l in g.lessons]
    assert all(any(c.isalpha() for c in l.subject) for l in lessons)
    radio = parse("Радиоприемные и радиопередающие устройства Еременко С.Е. РТПЦ")
    assert (radio.teacher, radio.room) == ("Еременко С.Е.", "РТПЦ")
    trailing = parse("Моделирование Гишларкаев В.И. 4-28/")
    assert (trailing.subject, trailing.teacher, trailing.room) == ("Моделирование", "Гишларкаев В.И.", "4-28")


def test_new_groups_do_not_look_like_a_broken_file(all_sheets, sheets) -> None:
    """Пар стало почти вдвое больше, но старые группы на месте — публиковать можно."""
    previous = {"index": {"version": "old"}, "groups": group_documents(sheets, "old")}
    assert validate(all_sheets, previous) == []

    # А если у прежних групп пропали пары — по-прежнему остановка, сколько бы новых ни добавили
    broken = copy.deepcopy(all_sheets)
    for group in broken["ОФО"][:29]:
        group.lessons = group.lessons[:2]
    for group in broken["ОЗФО"][:17]:
        group.lessons = group.lessons[:2]
    assert any("Число занятий" in e for e in validate(broken, previous))


def test_losing_the_second_file_stops_publication(all_sheets, sheets) -> None:
    previous = {"index": {"version": "old"}, "groups": group_documents(all_sheets, "old")}
    assert any("Групп стало" in e for e in validate(sheets, previous))


def test_unknown_header_is_an_error_not_a_silent_loss() -> None:
    workbook = openpyxl.load_workbook(DATA_DIR / "sources" / "raspisanie-matfiz.xlsx", data_only=True)
    sheet = workbook["ОФО"]
    sheet["C6"].value = "Математики первого курса"
    with pytest.raises(LayoutError, match="не похоже на название группы"):
        find_layout(MergedSheet(sheet))


def test_missing_second_file_fails(config) -> None:
    broken = {**config, "extraSources": [{**config["extraSources"][0], "source": "sources/нет.xlsx"}]}
    with pytest.raises(OSError):
        extract_sources(broken, DATA_DIR)
