// Проверка приложения целиком (без телефона): первый запуск, экран «Сегодня», «Неделя».
// Расписание берётся из встроенной копии assets/schedule, база — в памяти.


import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:unigraf/data/remote/shared_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/domain/homework.dart';
import 'package:unigraf/domain/homework_due.dart';
import 'package:unigraf/domain/models.dart';
import 'package:unigraf/domain/notification_plan.dart';
import 'package:unigraf/features/common/homework_badge.dart';
import 'package:unigraf/app_state.dart';
import 'package:unigraf/core/clock.dart';
import 'package:unigraf/data/attachments/attachment_store.dart';
import 'package:unigraf/data/local/database.dart';
import 'package:unigraf/data/repositories/schedule_repository.dart';
import 'package:unigraf/main.dart';
import 'package:unigraf/theme/brand_colors.dart';
import 'package:unigraf/update_check.dart';
import 'package:unigraf/features/week/week_screen.dart' show weekRangeText;
import 'package:unigraf/features/common/day_strip.dart';
import 'package:unigraf/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

Future<void> _start(WidgetTester tester, {Map<String, Object> prefs = const {}, DateTime? now, FakeGateway? gateway, List extraOverrides = const [], SharedApi? sharedApi, AssetBundle? assets, Size screen = const Size(900, 2600)}) async {
  // Высокий «экран», чтобы весь список строился сразу (ListView строит только видимое)
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final db = AppDatabase(NativeDatabase.memory());
  // Базу открываем заранее и в реальном времени: внутри «поддельных» часов теста drift зависает
  await tester.runAsync(() => db.customSelect('select 1').get());
  addTearDown(() => tester.runAsync(db.close));

  await tester.pumpWidget(ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      databaseProvider.overrideWithValue(db),
      repositoryProvider.overrideWithValue(ScheduleRepository(db: db, assets: assets ?? DiskAssets())),
      notificationGatewayProvider.overrideWithValue(gateway ?? (FakeGateway()..granted = true)),
      clockProvider.overrideWithValue(FixedClock(now ?? DateTime.utc(2026, 10, 7, 10, 30))), // 13:30 по Москве
      sharedApiProvider.overrideWithValue(sharedApi), // по умолчанию общий сервер выключен; тесты старосты подставляют свой
      ...extraOverrides,
    ],
    child: const UniGrafApp(),
  ));
  await _settle(tester);
}

/// Даёт загрузкам (ассеты, база) завершиться: несколько раз ждём реальное время и обновляем экран.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Встроенная копия, где у 1 БИ-25 пару в среду в 13:00 ведут сразу двое в разных кабинетах.
class _TwoTeachersAssets extends DiskAssets {
  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final text = await super.loadString(key);
    if (!key.endsWith('ofo-1-bi-25.json')) return text;
    final doc = jsonDecode(text) as Map<String, dynamic>;
    final lessons = doc['lessons'] as List;
    final now = lessons.cast<Map<String, dynamic>>().firstWhere((l) => l['weekday'] == 3 && l['pair'] == 3);
    lessons.add({...now, 'teacher': 'Второй П.П.', 'room': '4-07'});
    return jsonEncode(doc);
  }
}

/// «Настройки» → вложенная страница.
Future<void> _openSettings(WidgetTester tester, [String? page]) async {
  await tester.tap(find.text('Настройки').last);
  await _settle(tester);
  if (page != null) await _tapSetting(tester, page);
}

/// Строка может быть ниже края экрана: сначала прокручиваем к ней.
Future<void> _tapSetting(WidgetTester tester, String title) async {
  final list = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(find.text(title), 200, scrollable: list);
  await tester.drag(list, const Offset(0, -120)); // из-под нижней панели
  await _settle(tester);
  await tester.tap(find.text(title));
  await _settle(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.pageBack();
  await _settle(tester);
}

void main() {
  const profile = {'form': 'ofo', 'groupId': 'ofo-1-bi-25', 'subgroup': 1, 'pe': 'male'};

  testWidgets('Два преподавателя в одной паре: две карточки, отсчёт один, пар столько же', (tester) async {
    await _start(tester, prefs: profile);
    final summary = tester.widgetList<Text>(find.textContaining(RegExp(r'^\d пар'))).map((t) => t.data).toList();
    expect(summary, isNotEmpty);

    await _start(tester, prefs: profile, assets: _TwoTeachersAssets());
    expect(find.text('2-05'), findsOneWidget);
    expect(find.text('4-07'), findsOneWidget); // вторая карточка в списке
    expect(find.text('Идёт сейчас'), findsOneWidget);
    expect(find.textContaining('Второй П.П.'), findsOneWidget);
    expect(tester.widgetList<Text>(find.textContaining(RegExp(r'^\d пар'))).map((t) => t.data).toList(), summary);

    // Нажали на одну из двух карточек — действия идут над парой целиком, с обоими преподавателями
    await tester.tap(find.text('4-07'));
    await _settle(tester);
    expect(find.textContaining('Второй П.П.'), findsNWidgets(2)); // вторая карточка и строка меню
    expect(find.text('2-05, 4-07'), findsNWidgets(1));
  });

  testWidgets('Первый запуск: выбор группы 1 БИ-25 → подгруппа → физ-ра → экран «Сегодня»', (tester) async {
    await _start(tester);
    expect(find.text('ФОРМА ОБУЧЕНИЯ'), findsOneWidget);

    await tester.tap(find.text('Очная'));
    await tester.pump();
    await tester.tap(find.text('2 курс'));
    await tester.pump();
    await tester.tap(find.text('1 БИ-25'));
    await tester.pump();
    expect(find.text('ПОДГРУППА'), findsOneWidget);

    await tester.tap(find.text('БИ-25-1'));
    await tester.pump();
    expect(find.text('ФИЗКУЛЬТУРА'), findsOneWidget);

    await tester.tap(find.text('Юноши'));
    await _settle(tester);
    expect(find.text('Сегодня'), findsWidgets); // нижняя панель
    expect(find.text('ФОРМА ОБУЧЕНИЯ'), findsNothing);
  });

  testWidgets('«Сегодня» 07.10.2026 13:30: идёт ТП в 2-05, дальше ЧТК практика 2-15', (tester) async {
    await _start(tester, prefs: profile);
    expect(find.text('2 неделя'), findsOneWidget);
    expect(find.text('Идёт сейчас'), findsOneWidget);
    expect(find.text('Технологическое предпринимательство'), findsWidgets);
    expect(find.text('2-05'), findsWidgets);
    expect(find.text('ЧТК и этика'), findsOneWidget);
    expect(find.text('2-15'), findsOneWidget);
    expect(find.text('Кураторский час'), findsNothing); // он только на 1 неделе
  });

  testWidgets('Идущая пара показана один раз: отметка и отсчёт прямо в её карточке, прошедшие пары без отметок', (tester) async {
    await _start(tester, prefs: profile);
    expect(find.text('Технологическое предпринимательство'), findsOneWidget);
    expect(find.text('до конца 1 ч'), findsOneWidget); // 13:30, пара до 14:30
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('Нажали на далёкий день: дни между ними не строятся, открывается нужный', (tester) async {
    await _start(tester, prefs: profile); // среда 7 октября
    await tester.tap(find.bySemanticsLabel(RegExp('^Суббота, 10 октября')));
    await _settle(tester);
    expect(find.textContaining('Суббота, 10 октября'), findsOneWidget);
    await tester.tap(find.byTooltip('Предыдущий день'));
    await _settle(tester);
    expect(find.textContaining('Пятница, 9 октября'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Сегодня'));
    await _settle(tester);
    expect(find.textContaining('Среда, 7 октября'), findsOneWidget);
    expect(find.text('Идёт сейчас'), findsOneWidget);
  });

  testWidgets('Перелёт к дню прервали: плашка, дата и пары показывают один и тот же день', (tester) async {
    await _start(tester, prefs: profile);
    String day() => tester.widget<Text>(find.textContaining(RegExp(r', \d+ октября$')).first).data!;

    // Быстро передумали: сначала воскресенье, сразу за ним суббота
    await tester.tap(find.bySemanticsLabel(RegExp('^Воскресенье, 11 октября')));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.bySemanticsLabel(RegExp('^Суббота, 10 октября')));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Идёт сейчас'), findsNothing); // пар среды на экране нет
    await _settle(tester);
    expect(day(), startsWith('Суббота'));

    // Расписание обновилось посреди перелёта: ошибки нет, день открыт
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    await tester.tap(find.bySemanticsLabel(RegExp('^Среда, 7 октября')));
    await tester.pump(const Duration(milliseconds: 48));
    container.invalidate(groupSharedProvider);
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(day(), startsWith('Среда'));
    expect(find.text('Идёт сейчас'), findsOneWidget);
  });

  testWidgets('Маленький экран: день открывается на текущей паре, а не выше неё', (tester) async {
    await _start(tester, prefs: profile, now: DateTime.utc(2026, 10, 5, 12, 30), screen: const Size(320, 640)); // понедельник, 15:30
    final card = tester.getRect(find.text('Идёт сейчас'));
    expect(card.top, greaterThan(150));
    expect(card.bottom, lessThan(560)); // выше нижней панели
  });

  testWidgets('Настройки: включено только вечернее напоминание — так и написано', (tester) async {
    await _start(tester, prefs: {...profile, 'notifyBeforeMin': 0, 'eveningHomeworkReminder': true});
    await _openSettings(tester);
    expect(find.text('только о ДЗ'), findsOneWidget);
  });

  testWidgets('«Неделя»: 1 неделя содержит кураторский час, 2 неделя — нет', (tester) async {
    await _start(tester, prefs: profile);
    await tester.tap(find.text('Неделя').last);
    await _settle(tester);
    expect(find.text('Кураторский час'), findsNothing); // сейчас 2 неделя

    await tester.tap(find.textContaining('1 неделя'));
    await _settle(tester);
    expect(find.text('Кураторский час'), findsOneWidget);
  });

  testWidgets('После последней пары открывается следующий учебный день', (tester) async {
    // 07.10.2026 18:30 по Москве — пары кончились → показывается четверг 08.10
    await _start(tester, prefs: profile, now: DateTime.utc(2026, 10, 7, 15, 30));
    expect(find.textContaining('Четверг, 8 октября'), findsOneWidget);
  });

  testWidgets('Воскресенье → открывается понедельник', (tester) async {
    await _start(tester, prefs: profile, now: DateTime.utc(2026, 10, 11, 9, 0));
    expect(find.textContaining('Понедельник, 12 октября'), findsOneWidget);
  });

  testWidgets('ДЗ: долгое нажатие на пару → срок сам = следующее занятие → появляется в списке ДЗ', (tester) async {
    await _start(tester, prefs: profile);

    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    await tester.tap(find.text('Добавить ДЗ'));
    await _settle(tester);
    expect(find.text('Новое ДЗ'), findsOneWidget);
    // ЧТК в среду есть каждую неделю (1 нед — лекция, 2 нед — практика) → следующее занятие 14 октября
    expect(find.textContaining('Среда, 14 октября'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Прочитать главу 3');
    await tester.pump();
    await tester.tap(find.text('Добавить'));
    await _settle(tester);
    expect(find.text('Новое ДЗ'), findsNothing);

    await tester.tap(find.text('ДЗ').last);
    await _settle(tester);
    expect(find.text('Прочитать главу 3'), findsOneWidget);
    expect(find.text('Позже'), findsOneWidget); // 14 октября — уже следующая неделя
  });

  testWidgets('ДЗ: прикрепить файл → он виден на карточке задания и открывается', (tester) async {
    final dir = Directory.systemTemp.createTempSync('hw_files');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/Задачи.pdf')..writeAsBytesSync(List.filled(2048, 1));
    final store = FakeAttachmentStore();
    addTearDown(() => store.dir.deleteSync(recursive: true));

    await _start(tester, prefs: profile, extraOverrides: [
      attachmentStoreProvider.overrideWithValue(store),
      attachmentPickerProvider.overrideWithValue(FakeAttachmentPicker([PickedFileInfo(name: 'Задачи.pdf', path: source.path, sizeBytes: 2048)])),
    ]);

    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    await tester.tap(find.text('Добавить ДЗ'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Решить задачи');
    await tester.pump();

    await tester.tap(find.text('Прикрепить'));
    await _settle(tester);
    await tester.tap(find.text('Файл'));
    await _settle(tester);
    expect(find.text('Задачи.pdf'), findsOneWidget); // плитка в окне добавления
    expect(find.text('2 КБ'), findsOneWidget);

    await tester.tap(find.text('Добавить'));
    await _settle(tester);

    await tester.tap(find.text('ДЗ').last);
    await _settle(tester);
    expect(find.text('Решить задачи'), findsOneWidget);
    await tester.tap(find.text('Задачи.pdf'));
    await _settle(tester);
    expect(store.opened, ['Задачи.pdf']);
  });

  testWidgets('ДЗ: закрыли окно без сохранения — скопированные файлы удаляются', (tester) async {
    final dir = Directory.systemTemp.createTempSync('hw_files');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/Фото.jpg')..writeAsBytesSync([1, 2, 3]);
    final store = FakeAttachmentStore();
    addTearDown(() => store.dir.deleteSync(recursive: true));

    await _start(tester, prefs: profile, extraOverrides: [
      attachmentStoreProvider.overrideWithValue(store),
      attachmentPickerProvider.overrideWithValue(FakeAttachmentPicker([PickedFileInfo(name: 'Фото.jpg', path: source.path, sizeBytes: 3)])),
    ]);
    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    await tester.tap(find.text('Добавить ДЗ'));
    await _settle(tester);
    await tester.tap(find.text('Прикрепить'));
    await _settle(tester);
    await tester.tap(find.text('Файл'));
    await _settle(tester);
    expect(find.text('Фото.jpg'), findsOneWidget);

    await tester.tapAt(const Offset(10, 10)); // закрыть окно
    await _settle(tester);
    expect(store.deleted, ['Фото.jpg']);
  });

  testWidgets('Сегодня: при листании дней дата одного размера, полоса дней стоит на месте (узкий экран и крупный шрифт)', (tester) async {
    await (FontLoader('Onest')..addFont(rootBundle.load('assets/fonts/Onest.ttf'))).load();
    for (final (width, scale) in const [(363.0, 1.0), (320.0, 1.0), (363.0, 1.6)]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 760);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _start(tester, prefs: profile);
      final tops = <double>{}, sizes = <double?>{};
      for (var i = 0; i < 7; i++) {
        tops.add(tester.getTopLeft(find.byType(DayStrip)).dy);
        sizes.add(tester.widget<Text>(find.textContaining(RegExp('^(Понедельник|Вторник|Среда|Четверг|Пятница|Суббота|Воскресенье), '))).style?.fontSize);
        await tester.tap(find.byTooltip('Следующий день'));
        await _settle(tester);
      }
      expect(tops, hasLength(1), reason: 'ширина $width, шрифт $scale');
      expect(sizes, hasLength(1), reason: 'ширина $width, шрифт $scale');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Настройки: выбор цветовой темы меняет цвета и запоминается; «Чёрный фон» работает в тёмной теме', (tester) async {
    await _start(tester, prefs: {...profile, 'theme': 'light'});
    await tester.tap(find.text('Настройки').last);
    await _settle(tester);

    Color primary() => Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.primary;
    // по умолчанию — «Океан» (цвета логотипа)
    expect(primary(), BrandColors.scheme(AppPalette.ocean, Brightness.light).primary);

    await tester.tap(find.text('Петроль'));
    await _settle(tester);
    expect(primary(), BrandColors.scheme(AppPalette.petrol, Brightness.light).primary);
    expect((await SharedPreferences.getInstance()).getString('palette'), 'petrol');

    // Тёмная тема + чёрный фон
    await tester.tap(find.text('Тёмная'));
    await _settle(tester);
    await tester.tap(find.text('Чёрный фон'));
    await _settle(tester);
    final surface = Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.surface;
    expect(surface, Colors.black);
  });

  testWidgets('Предметы: своё название и цвет через меню пары; выключатель в настройках возвращает названия из расписания', (tester) async {
    final gateway = FakeGateway()..granted = true;
    await _start(tester, prefs: profile, gateway: gateway);
    expect(find.text('ЧТК и этика'), findsWidgets);

    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    await tester.tap(find.text('Название и цвет'));
    await _settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Своё короткое название'), 'Этика');
    await tester.tap(find.byTooltip('Коралловый'));
    await tester.pump();
    await tester.tap(find.text('Сохранить'));
    await _settle(tester);

    // На экране — своё название; настоящее исчезло; в уведомлениях тоже своё
    expect(find.text('Этика'), findsWidgets);
    expect(find.text('ЧТК и этика'), findsNothing);
    expect(gateway.lastPlan.map((n) => n.title), contains('Этика → 2-15'));

    // Выключаем в настройках — возвращается название из расписания
    await _openSettings(tester, 'Предметы');
    await tester.tap(find.text('Свои названия и цвета'));
    await _settle(tester);
    await _back(tester);
    await tester.tap(find.text('Сегодня').last);
    await _settle(tester);
    expect(find.text('ЧТК и этика'), findsWidgets);
    expect(find.text('Этика'), findsNothing);
    expect(gateway.lastPlan.map((n) => n.title), contains('ЧТК и этика → 2-15'));
  });

  testWidgets('Быстрые действия на значке: ссылки открывают «Завтра», «Неделю» и «Поиск»', (tester) async {
    final links = FakeLinks();
    await _start(tester, prefs: profile, extraOverrides: [linkChannelProvider.overrideWithValue(links)]); // среда 7 октября
    expect(find.textContaining('Среда, 7 октября'), findsWidgets);

    links.send('unigraf://day/tomorrow');
    await _settle(tester);
    expect(find.textContaining('Четверг, 8 октября'), findsWidgets);

    links.send('unigraf://week');
    await _settle(tester);
    expect(find.text('1 неделя'), findsWidgets); // вкладка «Неделя»

    links.send('unigraf://search');
    await _settle(tester);
    expect(find.text('Группа'), findsOneWidget); // вкладка «Поиск»
  });

  testWidgets('Общая лекция: на карточке значок «+1», в меню пары — с какими группами она объединена', (tester) async {
    await _start(tester, prefs: profile);

    // «Технологическое предпринимательство» — лекция вместе с 2 БИ-25; практика (ЧТК и этика) ни с кем не объединена
    expect(find.text('+1'), findsOneWidget);
    await tester.tap(find.text('Технологическое предпринимательство').last);
    await _settle(tester);
    expect(find.text('Лекция вместе с группами'), findsOneWidget);
    expect(find.text('2 БИ-25'), findsOneWidget);
  });

  testWidgets('Подпись внизу: без обновлений с сайта пишет дату расписания, а не «встроенная копия»', (tester) async {
    await _start(tester, prefs: profile);
    expect(find.textContaining('встроенная копия'), findsNothing);
    expect(find.textContaining('расписание от '), findsOneWidget);
  });

  testWidgets('Меню пары: полное ФИО преподавателя из справочника института', (tester) async {
    await _start(tester, prefs: profile);
    await tester.tap(find.text('Технологическое предпринимательство').last);
    await _settle(tester);
    expect(find.text('Халиев Магомед Сайд-Усманович'), findsOneWidget); // в расписании только «Халиев М.С-У.»
    expect(find.text('Преподаватель'), findsOneWidget);
  });

  group('Виджеты: добавление одним нажатием', () {
    testWidgets('подсказка на «Сегодня» → выбрать вид → система просит добавить; подсказка пропадает', (tester) async {
      final pinner = FakeWidgetPinner(supported: true);
      await _start(tester, prefs: profile, extraOverrides: [widgetPinnerProvider.overrideWithValue(pinner)]);

      expect(find.text('Виджет на главный экран'), findsOneWidget);
      final promoY = tester.getTopLeft(find.text('Виджет на главный экран')).dy;
      expect(promoY, greaterThan(tester.getBottomLeft(find.text('ЧТК и этика')).dy));
      expect(promoY, lessThan(tester.getTopLeft(find.text('Мои правки')).dy));
      await tester.tap(find.text('Добавить'));
      await _settle(tester);
      expect(find.text('Какой виджет добавить?'), findsOneWidget);
      await tester.tap(find.text('Ближайшая пара (строка)'));
      await _settle(tester);

      expect(pinner.pinned, ['StripWidget']);
      expect(find.text('Виджет на главный экран'), findsNothing);
    });

    testWidgets('«Скрыть подсказку» убирает её насовсем', (tester) async {
      await _start(tester, prefs: profile, extraOverrides: [widgetPinnerProvider.overrideWithValue(FakeWidgetPinner(supported: true))]);
      await tester.tap(find.byTooltip('Скрыть подсказку'));
      await _settle(tester);
      expect(find.text('Виджет на главный экран'), findsNothing);
    });

    testWidgets('на телефоне без поддержки подсказки нет, а в настройках — ручная инструкция', (tester) async {
      final pinner = FakeWidgetPinner(supported: false);
      await _start(tester, prefs: profile, extraOverrides: [widgetPinnerProvider.overrideWithValue(pinner)]);
      expect(find.text('Виджет на главный экран'), findsNothing);

      await tester.tap(find.text('Настройки').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Добавить виджет'), find.byType(Scrollable).first, const Offset(0, -300));
      await tester.tap(find.text('Добавить виджет'));
      await _settle(tester);
      await tester.tap(find.text('Сегодня').last);
      await _settle(tester);

      expect(pinner.pinned, isEmpty);
      expect(find.textContaining('Нажмите и удерживайте пустое место'), findsOneWidget);
    });
  });

  group('Староста и группа', () {
    // Хеш расписания 1 БИ-25 в встроенной копии: правки старосты привязаны к нему
    String groupHash() {
      final index = jsonDecode(File('assets/schedule/index.json').readAsStringSync()) as Map<String, dynamic>;
      for (final form in index['forms'] as List) {
        for (final g in (form as Map)['groups'] as List) {
          if ((g as Map)['id'] == 'ofo-1-bi-25') return g['hash'] as String;
        }
      }
      throw StateError('нет группы');
    }

    testWidgets('студент видит правку старосты (аудитория 3-33, пометка), а правки к старому расписанию — нет', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['o1'] = backend.override(); // 7 октября, 4 пара: аудитория 3-33
      backend.overrides['old'] = backend.override(id: 'old', pair: 3, room: '9-99', hash: 'старый-хеш'); // к прошлому расписанию
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);

      expect(find.text('3-33'), findsWidgets);
      expect(find.text('2-15'), findsNothing); // прежняя аудитория заменена
      // сервер сохранил правку 9 октября в 12:00 UTC, то есть в 15:00 по Москве; сегодня в тесте 7 октября — с датой
      expect(find.text('изменено старостой 9 октября в 15:00'), findsOneWidget);
      expect(find.text('9-99'), findsNothing); // устаревшая правка не действует
    });

    testWidgets('выключатель «Правки и ДЗ старосты» возвращает расписание как есть', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['o1'] = backend.override();
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);
      expect(find.text('3-33'), findsWidgets);

      await _openSettings(tester);
      await _tapSetting(tester, 'Правки и ДЗ старосты');
      await tester.tap(find.text('Сегодня').last);
      await _settle(tester);
      expect(find.text('3-33'), findsNothing);
      expect(find.text('2-15'), findsWidgets);
    });

    testWidgets('вкладка «Староста» в ДЗ: задание видно, отметить «сделано» можно у себя', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.homework['h1'] = backend.hw();
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      expect(find.textContaining('Староста (1)'), findsOneWidget);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      expect(find.text('Читать главу 3'), findsOneWidget);
      expect(find.text('от старосты'), findsOneWidget);
      expect(find.byTooltip('Удалить для всей группы'), findsNothing); // студент удалить не может

      await tester.tap(find.byType(Checkbox));
      await _settle(tester);
      expect(find.textContaining('Староста (0)'), findsOneWidget); // отметил выполненным
    });

    testWidgets('староста: неверный код — ошибка; верный код (регистр не важен) — режим старосты', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _openSettings(tester);
      await _tapSetting(tester, 'Я староста');
      await tester.enterText(find.byType(TextField).last, 'WRONG');
      await tester.tap(find.text('Подтвердить'));
      await _settle(tester);
      expect(find.textContaining('Код не подошёл'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'goodcode'); // регистр не важен
      await tester.tap(find.text('Подтвердить'));
      await _settle(tester);
      expect(find.textContaining('Вы староста:'), findsOneWidget);
      expect(find.text('Изменения для группы'), findsOneWidget);
    });

    testWidgets('староста отменяет пару для подгруппы: пара исчезает, правка привязана к предмету и хешу расписания', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api());
      await _settle(tester);
      expect(find.text('ЧТК и этика'), findsWidgets);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Отменить пару для подгруппы'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Отменить пару для подгруппы'));
      await _settle(tester);

      expect(backend.calls, contains('put_group_override'));
      final saved = backend.overrides.values.single;
      expect(saved['type'], 'cancel');
      expect(saved['pair'], 4);
      expect(saved['date'], '2026-10-07');
      expect(saved['match_subject'], 'ЧТК и этика'); // другой предмет в это время (у другой подгруппы) не отменяется
      expect(saved['base_hash'], groupHash());
      expect(find.text('ЧТК и этика'), findsNothing);
      expect(find.text('Сохранено для вашей подгруппы'), findsOneWidget);
    });

    testWidgets('староста отменяет пару для всей группы: выбор «Вся группа», правка без названия предмета', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Вся группа'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Вся группа'));
      await tester.pump();
      await tester.dragUntilVisible(find.text('Отменить пару для группы'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Отменить пару для группы'));
      await _settle(tester);

      final saved = backend.overrides.values.single;
      expect((saved['type'], saved['pair'], saved['match_subject']), ('cancel', 4, null));
      expect(find.text('Сохранено для всей группы'), findsOneWidget);
    });

    testWidgets('предупреждение про личные данные в файлах показывается только когда ДЗ идёт всей группе', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      final warning = find.textContaining('Не прикрепляйте ведомости');
      await tester.ensureVisible(find.text('Для всей группы'));
      await tester.tap(find.text('Для всей группы')); // у старосты выключен или включён по умолчанию — приводим к «включено»
      await _settle(tester);
      bool on() => tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Для всей группы')).value;
      if (!on()) {
        await tester.tap(find.text('Для всей группы'));
        await _settle(tester);
      }
      expect(on(), isTrue);
      await tester.ensureVisible(warning);
      expect(warning, findsOneWidget);
      await tester.tap(find.text('Для всей группы'));
      await _settle(tester);
      expect(on(), isFalse);
      expect(warning, findsNothing);
    });

    testWidgets('староста задаёт ДЗ для всей группы: уходит на сервер и появляется во вкладке «Староста»', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Подготовить доклад');
      await tester.tap(find.text('Для всей группы'));
      await _settle(tester);
      await tester.tap(find.text('Добавить'));
      await _settle(tester);

      expect(backend.homework.values.single['body'], 'Подготовить доклад');
      expect(backend.homework.values.single['subject'], 'ЧТК и этика');

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      expect(find.text('Подготовить доклад'), findsOneWidget);
      expect(find.byTooltip('Удалить для всей группы'), findsOneWidget); // староста может удалить

      await tester.tap(find.byTooltip('Удалить для всей группы'));
      await _settle(tester);
      expect(backend.homework.values.single['deleted'], isTrue);
      expect(find.text('Подготовить доклад'), findsNothing);
    });

    const editor = {'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'};

    Future<void> openGroupHomework(WidgetTester tester) async {
      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
    }

    testWidgets('ДЗ у старосты исчезает сразу, не дожидаясь медленного ответа сервера', (tester) async {
      final backend = FakeBackend(hash: groupHash())..holdDeletes = Completer<void>();
      backend.homework['h1'] = backend.hw();
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      await openGroupHomework(tester);
      expect(find.text('Читать главу 3'), findsOneWidget);

      await tester.tap(find.byTooltip('Удалить для всей группы'));
      await _settle(tester);
      expect(find.text('Читать главу 3'), findsNothing); // сервер ещё не ответил, а у старосты уже пусто
      expect(backend.homework['h1']!['deleted'], isFalse);

      backend.holdDeletes!.complete();
      await _settle(tester);
      expect(backend.homework['h1']!['deleted'], isTrue);
      expect(find.text('Читать главу 3'), findsNothing);
    });

    testWidgets('если сервер не принял удаление ДЗ, оно возвращается и показывается ошибка', (tester) async {
      final backend = FakeBackend(hash: groupHash())..failDeletes = true;
      backend.homework['h1'] = backend.hw();
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      await openGroupHomework(tester);

      await tester.tap(find.byTooltip('Удалить для всей группы'));
      await _settle(tester);
      expect(find.text('Читать главу 3'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(backend.homework['h1']!['deleted'], isFalse);
    });

    testWidgets('правка старосты видна в «Мои правки» на экране «Сегодня», староста убирает её оттуда, пара возвращается', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['c1'] = backend.override(id: 'c1', pair: 4, type: 'cancel', room: null);
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      expect(find.text('ЧТК и этика'), findsNothing); // отменена старостой

      await tester.tap(find.text('Мои правки (1)'));
      await _settle(tester);
      expect(find.text('Отменена: 4 пара'), findsOneWidget);
      expect(find.text('Правка старосты для всей группы'), findsOneWidget);

      await tester.tap(find.byTooltip('Убрать правку'));
      await _settle(tester);
      expect(backend.overrides['c1']!['deleted'], isTrue);
      expect(find.text('Отменена: 4 пара'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      expect(find.text('ЧТК и этика'), findsWidgets); // пара вернулась в расписание
    });

    testWidgets('«Мои правки» делятся: для вашей подгруппы и для всей группы; правку другой подгруппы видит только староста', (tester) async {
      Future<FakeBackend> open(WidgetTester tester, Map<String, Object> prefs) async {
        final backend = FakeBackend(hash: groupHash());
        // 3 пара в среду — управление проектами у 2-й подгруппы; правка без названия — для всей группы
        backend.overrides['sub'] = {...backend.override(id: 'sub', pair: 2, room: '3-33'), 'match_subject': 'Управление проектами'};
        backend.overrides['all'] = backend.override(id: 'all', pair: 4, room: '1-01');
        await _start(tester, prefs: prefs, sharedApi: backend.api());
        await _settle(tester);
        return backend;
      }

      // вторая подгруппа: видит обе правки в двух блоках
      await open(tester, {...profile, 'subgroup': 2, ...editor});
      await tester.tap(find.text('Мои правки (2)'));
      await _settle(tester);
      expect(find.text('Для вашей подгруппы'), findsOneWidget);
      expect(find.text('Для всей группы'), findsOneWidget);
      expect(find.text('Для другой подгруппы'), findsNothing);
      expect(find.text('Правка старосты для вашей подгруппы'), findsOneWidget);
    });

    testWidgets('первая подгруппа: правка второй не попадает ни в счётчик, ни в список; староста видит её отдельным блоком', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['sub'] = {...backend.override(id: 'sub', pair: 2, room: '3-33'), 'match_subject': 'Управление проектами'};
      backend.overrides['all'] = backend.override(id: 'all', pair: 4, room: '1-01');
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);

      expect(find.text('Мои правки (1)'), findsOneWidget); // правка второй подгруппы не считается
      await tester.tap(find.text('Мои правки (1)'));
      await _settle(tester);
      expect(find.text('Для вашей подгруппы'), findsNothing);
      expect(find.text('Для всей группы'), findsOneWidget);
      expect(find.text('Для другой подгруппы'), findsOneWidget); // староста: чтобы можно было убрать, не переключая подгруппу
      expect(find.text('Правка старосты для другой подгруппы — у вас в расписании её не видно'), findsOneWidget);
    });

    testWidgets('студент первой подгруппы не видит правки второй в «Мои правки»', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['sub'] = {...backend.override(id: 'sub', pair: 2, room: '3-33'), 'match_subject': 'Управление проектами'};
      backend.overrides['all'] = backend.override(id: 'all', pair: 4, room: '1-01');
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);

      await tester.tap(find.text('Мои правки (1)'));
      await _settle(tester);
      expect(find.text('Для другой подгруппы'), findsNothing);
      expect(find.text('Правка старосты для другой подгруппы — у вас в расписании её не видно'), findsNothing);
      expect(find.textContaining('Управление проектами'), findsNothing);
    });

    testWidgets('староста при крупном шрифте: выбор «Моя подгруппа / Вся группа» помещается', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Вся группа'), find.byType(Scrollable).last, const Offset(0, -200));
      expect(find.text('Моя подгруппа'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('студент видит правку старосты в «Мои правки», но убрать её не может', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['c1'] = backend.override(id: 'c1', pair: 4, type: 'cancel', room: null);
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);

      await tester.tap(find.text('Мои правки (1)'));
      await _settle(tester);
      expect(find.text('Отменена: 4 пара'), findsOneWidget);
      expect(find.byTooltip('Убрать правку'), findsNothing);
    });

    testWidgets('староста переносит пару для группы и убирает правку: пара возвращается на прежнее место', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Перенести для подгруппы'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Перенести для подгруппы'));
      await _settle(tester);
      await tester.tap(find.text('5 пара'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Перенести'));
      await _settle(tester);

      expect(backend.overrides.values.where((o) => o['deleted'] != true), hasLength(2)); // отмена + новое место
      expect(find.text('16:20–17:50'), findsOneWidget);
      expect(find.text('14:40–16:10'), findsNothing);

      // убираем правку с перенесённой пары
      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Убрать правку старосты'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Убрать правку старосты'));
      await _settle(tester);

      expect(backend.overrides.values.where((o) => o['deleted'] != true), isEmpty); // убрались обе правки
      expect(find.text('14:40–16:10'), findsOneWidget); // ЧТК снова на 4 паре
      expect(find.text('16:20–17:50'), findsNothing);
      expect(find.text('перенесено'), findsNothing);
    });

    testWidgets('перенос для группы можно убрать и из «Мои правки»: одна кнопка убирает и отмену, и новое место', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Перенести для подгруппы'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Перенести для подгруппы'));
      await _settle(tester);
      await tester.tap(find.text('5 пара'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Перенести'));
      await _settle(tester);

      await tester.tap(find.text('Мои правки (2)'));
      await _settle(tester);
      expect(find.byTooltip('Убрать правку'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Убрать правку').last);
      await _settle(tester);

      expect(backend.overrides.values.where((o) => o['deleted'] != true), isEmpty);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      expect(find.text('14:40–16:10'), findsOneWidget);
    });

    testWidgets('«Своя пара»: под полями появляются подсказки из расписания, нажатие подставляет значение', (tester) async {
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: FakeBackend(hash: groupHash()).api());
      await _settle(tester);

      await tester.tap(find.text('Мои правки').hitTestable());
      await _settle(tester);
      await tester.tap(find.text('Добавить пару'));
      await _settle(tester);

      final subject = find.widgetWithText(TextField, 'Название');
      await tester.tap(subject);
      await tester.enterText(subject, 'Фило');
      await tester.pump();
      expect(find.widgetWithText(ActionChip, 'Философия'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'ЧТК и этика'), findsNothing); // не подходит под «Фило»

      await tester.tap(find.widgetWithText(ActionChip, 'Философия'));
      await tester.pump();
      expect(tester.widget<TextField>(subject).controller!.text, 'Философия');
      expect(find.widgetWithText(ActionChip, 'Философия'), findsNothing); // уже введено

      final room = find.widgetWithText(TextField, 'Аудитория');
      await tester.tap(room);
      await tester.pump();
      final roomChips = find.descendant(of: find.byType(AlertDialog), matching: find.byType(ActionChip));
      expect(roomChips, findsWidgets); // пустое поле: самые частые аудитории
      final first = tester.widget<ActionChip>(roomChips.first);
      await tester.tap(roomChips.first);
      await tester.pump();
      expect(tester.widget<TextField>(room).controller!.text, ((first.label as ConstrainedBox).child as Text).data);

      // выбранное можно переписать вручную
      await tester.enterText(room, '9-99');
      await tester.pump();
      await tester.tap(find.text('Добавить'));
      await _settle(tester);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      expect(find.text('9-99'), findsWidgets);
    });

    testWidgets('«Своя пара»: на узком экране с клавиатурой подсказки не ломают окно и до них можно дотянуться', (tester) async {
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: FakeBackend(hash: groupHash()).api());
      await _settle(tester);
      await tester.tap(find.text('Мои правки').hitTestable());
      await _settle(tester);
      await tester.tap(find.text('Добавить пару'));
      await _settle(tester);
      tester.view.physicalSize = const Size(360, 700); // телефон 360 dp
      tester.view.viewInsets = const FakeViewPadding(bottom: 300); // открытая клавиатура
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.ensureVisible(find.widgetWithText(TextField, 'Преподаватель')); // окно прокручивается
      await tester.pump();
      await tester.tap(find.widgetWithText(TextField, 'Преподаватель'));
      await tester.pump();
      final chip = find.descendant(of: find.byType(AlertDialog), matching: find.byType(ActionChip));
      expect(chip, findsWidgets);
      await tester.ensureVisible(chip.first);
      await tester.pump();
      expect(tester.takeException(), isNull); // нет переполнения
      await tester.tap(chip.first);
      await tester.pump();
      expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Преподаватель')).controller!.text, isNotEmpty);
    });

    Future<void> openAnnounce(WidgetTester tester) async {
      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Объявить аттестацию, зачёт или экзамен'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Объявить аттестацию, зачёт или экзамен'));
      await _settle(tester);
    }

    testWidgets('староста объявляет аттестацию: по умолчанию на следующее такое же занятие, пояснение про подгруппу', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      await openAnnounce(tester);

      expect(find.text('Объявить для группы'), findsOneWidget);
      expect(find.textContaining('Объявление увидит ваша подгруппа (БИ-25-1)'), findsOneWidget);
      expect(find.textContaining('добавьте экзамен через «Добавить пару»'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Объявить')).onPressed, isNull); // вид не выбран

      await tester.tap(find.text('Аттестация'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Объявить'));
      await _settle(tester);

      final saved = backend.overrides.values.single;
      expect((saved['type'], saved['kind'], saved['date'], saved['pair']), ('replace', 'attestation', '2026-10-21', 4));
      expect((saved['match_subject'], saved['note'], saved['base_hash']), ('ЧТК и этика', 'Аттестация', groupHash()));
      expect(find.text('Практика'), findsWidgets); // сегодняшняя пара не тронута
      expect(find.text('Аттестация'), findsNothing);
    });

    testWidgets('аттестация на сегодняшнюю пару: яркая метка и заметка, убрать правку возвращает обычную пару', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      expect(find.text('Практика'), findsWidgets);

      await openAnnounce(tester);
      await tester.tap(find.text('это занятие'));
      await tester.tap(find.text('Экзамен'));
      await tester.enterText(find.widgetWithText(TextField, 'Заметка (необязательно)'), 'темы 1–5');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Объявить'));
      await _settle(tester);

      expect(backend.overrides.values.single['note'], 'Экзамен: темы 1–5');
      expect(find.text('Экзамен'), findsOneWidget); // метка; название в заметке не повторяется
      expect(find.text('темы 1–5'), findsOneWidget);
      expect(find.text('Практика'), findsNothing);
      expect(find.text('2-15'), findsWidgets); // аудитория и преподаватель остались

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Убрать правку старосты'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Убрать правку старосты'));
      await _settle(tester);
      expect(backend.overrides.values.where((o) => o['deleted'] != true), isEmpty);
      expect(find.text('Экзамен'), findsNothing);
      expect(find.text('Практика'), findsWidgets);
    });

    testWidgets('аттестация складывается с прежней правкой аудитории: обе остаются', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['r1'] = backend.override(id: 'r1', pair: 4, type: 'replace', room: '3-33'); // 7 октября, 4 пара
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      expect(find.text('3-33'), findsWidgets);

      await openAnnounce(tester);
      await tester.tap(find.text('это занятие'));
      await tester.tap(find.text('Зачёт'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Объявить'));
      await _settle(tester);

      final live = backend.overrides.values.where((o) => o['deleted'] != true).toList();
      expect(live, hasLength(1));
      expect((live.single['room'], live.single['kind']), ('3-33', 'credit'));
      expect(find.text('Зачёт'), findsOneWidget);
      expect(find.text('3-33'), findsWidgets);

      // и наоборот: потом поменяли аудиторию — тип остался
      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Изменить для подгруппы'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Изменить для подгруппы'));
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Аудитория'), '1-01');
      await tester.tap(find.text('Сохранить'));
      await _settle(tester);
      final after = backend.overrides.values.where((o) => o['deleted'] != true).toList();
      expect(after, hasLength(1));
      expect((after.single['room'], after.single['kind']), ('1-01', 'credit'));
    });

    testWidgets('студент без старосты отмечает зачёт у себя: метка, «Мои правки» и ничего не уходит на сервер', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Отметить аттестацию или экзамен'), find.byType(Scrollable).last, const Offset(0, -200));
      await tester.tap(find.text('Отметить аттестацию или экзамен'));
      await _settle(tester);
      expect(find.text('Отметить у себя'), findsOneWidget);
      expect(find.textContaining('Объявление увидит'), findsNothing); // пояснения про подгруппу только у старосты
      await tester.tap(find.text('это занятие'));
      await tester.tap(find.text('Зачёт'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Отметить'));
      await _settle(tester);

      expect(find.text('Зачёт'), findsOneWidget);
      expect(backend.overrides, isEmpty);

      await tester.tap(find.text('Мои правки (1)'));
      await _settle(tester);
      expect(find.text('Зачёт: 4 пара (ЧТК и этика)'), findsOneWidget);
    });

    testWidgets('староста добавляет экзамен как пару для всей группы: уходит на сервер, повтор «каждую неделю» скрыт', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);

      await tester.tap(find.text('Мои правки').hitTestable());
      await _settle(tester);
      await tester.tap(find.text('Добавить пару'));
      await _settle(tester);
      expect(find.text('Каждую неделю'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Экзамен'));
      await tester.pump();
      expect(find.text('Каждую неделю'), findsNothing);
      expect(find.text('Для всей группы'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Название'), 'Математика');
      await tester.pump();
      await tester.tap(find.text('Добавить'));
      await _settle(tester);

      final saved = backend.overrides.values.single;
      expect((saved['type'], saved['kind'], saved['subject'], saved['repeat_weekly']), ('add', 'exam', 'Математика', false));
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      expect(find.text('Экзамен'), findsOneWidget);
      expect(find.text('Математика'), findsWidgets);
    });

    testWidgets('староста может добавить пару только себе: переключатель «Для всей группы» выключается', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      await tester.tap(find.text('Мои правки').hitTestable());
      await _settle(tester);
      await tester.tap(find.text('Добавить пару'));
      await _settle(tester);
      await tester.tap(find.byType(SwitchListTile).last);
      await tester.pump();
      expect(find.text('Только у вас на телефоне'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Название'), 'Консультация');
      await tester.pump();
      await tester.tap(find.text('Добавить'));
      await _settle(tester);
      expect(backend.overrides, isEmpty);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      expect(find.text('Консультация'), findsWidgets);
    });

    testWidgets('«Добавить ДЗ» из вкладки «Староста» сразу для всей группы, из вкладки «Мои» — только себе', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: backend.api());
      await _settle(tester);
      bool groupSwitch() => tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Для всей группы')).value;

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      expect(groupSwitch(), isFalse); // вкладка «Мои»
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);

      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      expect(groupSwitch(), isTrue); // вкладка «Староста»
      await tester.tap(find.byType(DropdownMenu<String>));
      await _settle(tester);
      await tester.tap(find.text('Философия').last);
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Прочитать конспект');
      await tester.pump();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Добавить'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Добавить'));
      await _settle(tester);
      expect(backend.homework.values.single['body'], 'Прочитать конспект'); // ушло группе без лишних нажатий
    });

    testWidgets('«Добавить ДЗ» с пары в меню по-прежнему сначала только себе', (tester) async {
      await _start(tester, prefs: {...profile, ...editor}, sharedApi: FakeBackend(hash: groupHash()).api());
      await _settle(tester);
      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Для всей группы')).value, isFalse);
    });

    testWidgets('староста прикрепляет файл к ДЗ группы: файл уходит на сервер, у старосты открывается без скачивания', (tester) async {
      final dir = Directory.systemTemp.createTempSync('hw_files');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/Задачи.pdf')..writeAsBytesSync([5, 6, 7, 8]);
      final store = FakeAttachmentStore();
      addTearDown(() => store.dir.deleteSync(recursive: true));
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api(), extraOverrides: [
        attachmentStoreProvider.overrideWithValue(store),
        attachmentPickerProvider.overrideWithValue(FakeAttachmentPicker([PickedFileInfo(name: 'Задачи.pdf', path: source.path, sizeBytes: 4)])),
      ]);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Решить задачи');
      await tester.tap(find.text('Для всей группы'));
      await _settle(tester);
      await tester.tap(find.text('Прикрепить'));
      await _settle(tester);
      await tester.tap(find.text('Файл'));
      await _settle(tester);
      await tester.tap(find.text('Добавить'));
      await _settle(tester);

      expect(backend.files.values.single.name, 'Задачи.pdf');
      expect(backend.files.values.single.bytes, [5, 6, 7, 8]);
      final saved = backend.homework.values.single;
      expect((saved['files'] as List).single['name'], 'Задачи.pdf');
      expect((saved['files'] as List).single['id'], backend.files.keys.single);

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      await tester.tap(find.text('Задачи.pdf'));
      await _settle(tester);
      expect(store.opened, ['Задачи.pdf']);
      expect(backend.calls, isNot(contains('get_group_file'))); // свой файл не скачивается заново
    });

    testWidgets('студент видит файл от старосты, нажатие скачивает его и открывает; повторно — без скачивания', (tester) async {
      final store = FakeAttachmentStore();
      addTearDown(() => store.dir.deleteSync(recursive: true));
      final backend = FakeBackend(hash: groupHash());
      backend.files['f1'] = (name: 'Лекция.pdf', bytes: [1, 2, 3]);
      backend.homework['h1'] = backend.hw(files: [
        {'id': 'f1', 'name': 'Лекция.pdf', 'size': 3},
      ]);
      await _start(tester, prefs: profile, sharedApi: backend.api(), extraOverrides: [attachmentStoreProvider.overrideWithValue(store)]);

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      expect(find.text('Лекция.pdf'), findsOneWidget);
      expect(find.byIcon(Icons.download_rounded), findsOneWidget); // ещё не скачан

      await tester.tap(find.text('Лекция.pdf'));
      await _settle(tester);
      expect(store.opened, ['Лекция.pdf']);
      expect(backend.calls.where((c) => c == 'get_group_file'), hasLength(1));
      expect(find.byIcon(Icons.download_rounded), findsNothing); // теперь лежит в телефоне

      await tester.tap(find.text('Лекция.pdf'));
      await _settle(tester);
      expect(store.opened, ['Лекция.pdf', 'Лекция.pdf']);
      expect(backend.calls.where((c) => c == 'get_group_file'), hasLength(1));
    });

    testWidgets('ДЗ удалили на сервере (например, через 3 недели после срока): скачанный файл стирается из телефона', (tester) async {
      final store = FakeAttachmentStore();
      addTearDown(() => store.dir.deleteSync(recursive: true));
      final backend = FakeBackend(hash: groupHash());
      backend.files['f1'] = (name: 'Лекция.pdf', bytes: [1, 2, 3]);
      backend.homework['h1'] = backend.hw(files: [
        {'id': 'f1', 'name': 'Лекция.pdf', 'size': 3},
      ]);
      await _start(tester, prefs: profile, sharedApi: backend.api(), extraOverrides: [attachmentStoreProvider.overrideWithValue(store)]);

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      await tester.tap(find.text('Лекция.pdf'));
      await _settle(tester);
      expect(store.opened, ['Лекция.pdf']);
      expect(store.dir.listSync(), hasLength(1)); // файл лежит в телефоне

      // сервер убрал ДЗ (помечено удалённым позже, чем телефон последний раз обновлялся)
      backend.homework['h1'] = {...backend.homework['h1']!, 'deleted': true, 'updated_at': '2026-10-09T13:00:00+00:00'};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed); // как при возвращении в приложение
      await _settle(tester);

      expect(store.dir.listSync(), isEmpty); // скачанный файл стёрт
      expect(store.deleted, ['Лекция.pdf']);
    });

    testWidgets('нет интернета при скачивании файла: понятное сообщение, файл можно скачать позже', (tester) async {
      final store = FakeAttachmentStore();
      addTearDown(() => store.dir.deleteSync(recursive: true));
      final backend = FakeBackend(hash: groupHash());
      backend.homework['h1'] = backend.hw(files: [
        {'id': 'нет-на-сервере', 'name': 'Лекция.pdf', 'size': 3},
      ]);
      await _start(tester, prefs: profile, sharedApi: backend.api(), extraOverrides: [attachmentStoreProvider.overrideWithValue(store)]);

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      await tester.tap(find.text('Лекция.pdf'));
      await _settle(tester);
      expect(find.textContaining('Файл не найден на сервере'), findsOneWidget);
      expect(store.opened, isEmpty);
      expect(find.byIcon(Icons.download_rounded), findsOneWidget); // осталась возможность повторить
    });

    testWidgets('ДЗ для подгруппы: студент видит общее и своё, ДЗ другой подгруппы скрыто', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.homework['all'] = {...backend.hw(id: 'all', text: 'Для всех'), 'subgroup': null};
      backend.homework['mine'] = {...backend.hw(id: 'mine', text: 'Для моей подгруппы'), 'subgroup': 1};
      backend.homework['other'] = {...backend.hw(id: 'other', text: 'Для второй подгруппы'), 'subgroup': 2};
      await _start(tester, prefs: profile, sharedApi: backend.api()); // профиль: подгруппа 1
      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);

      expect(find.textContaining('Староста (2)'), findsOneWidget);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      expect(find.text('Для всех'), findsOneWidget);
      expect(find.text('Для моей подгруппы'), findsOneWidget);
      expect(find.text('Для второй подгруппы'), findsNothing);
      expect(find.text('для БИ-25-1'), findsOneWidget);
    });

    testWidgets('староста видит ДЗ всех подгрупп и может удалить любое', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.homework['other'] = {...backend.hw(id: 'other', text: 'Для второй подгруппы'), 'subgroup': 2};
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api());
      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Староста'));
      await _settle(tester);
      expect(find.text('Для второй подгруппы'), findsOneWidget);
      expect(find.text('для БИ-25-2'), findsOneWidget);
      expect(find.byTooltip('Удалить для всей группы'), findsOneWidget);
    });

    testWidgets('староста: у предмета с подгруппами можно выбрать подгруппу, у остальных выбора нет', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api());

      Future<void> openSheet(String subject) async {
        await tester.tap(find.text('ДЗ').last);
        await _settle(tester);
        await tester.tap(find.text('Добавить ДЗ'));
        await _settle(tester);
        await tester.tap(find.byType(DropdownMenu<String>));
        await _settle(tester);
        await tester.tap(find.text(subject).last);
        await _settle(tester);
        await tester.enterText(find.byType(TextField).last, 'Выучить слова');
        await tester.tap(find.text('Для всей группы'));
        await _settle(tester);
      }

      // Философия делится не по подгруппам — выбора нет
      await openSheet('Философия');
      expect(find.text('Для кого ДЗ'), findsNothing);
      await tester.tapAt(const Offset(10, 10)); // закрыть окно
      await _settle(tester);

      await openSheet('Иностранный язык');
      expect(find.text('Для кого ДЗ'), findsOneWidget);
      await tester.tap(find.text('БИ-25-2'));
      await _settle(tester);
      await tester.tap(find.text('Добавить'));
      await _settle(tester);

      final saved = backend.homework.values.single;
      expect(saved['subject'], 'Иностранный язык');
      expect(saved['subgroup'], 2);
    });

    testWidgets('когда расписание обновилось (новый хеш), староста стирает устаревшие правки на сервере', (tester) async {
      final backend = FakeBackend(hash: 'старый-хеш');
      backend.overrides['o1'] = backend.override(); // привязана к «старому» расписанию
      await _start(tester, prefs: {...profile, 'editorToken': 'tok-GOODCODE', 'editorGroup': 'ofo-1-bi-25'}, sharedApi: backend.api());
      await _settle(tester);
      await _settle(tester);

      expect(backend.calls, contains('clear_stale_group_overrides'));
      expect(backend.overrides['o1']!['deleted'], isTrue);
      expect(find.text('3-33'), findsNothing);
    });

    testWidgets('без интернета остаётся то, что сохранено в телефоне; ошибок на экране нет', (tester) async {
      final backend = FakeBackend(hash: groupHash());
      backend.overrides['o1'] = backend.override();
      final failing = SharedApi('https://fake.test', 'key', client: MockClient((_) async => throw http.ClientException('нет сети')));
      await _start(tester, prefs: profile, sharedApi: failing);
      await _settle(tester);
      expect(find.text('3-33'), findsNothing); // ещё ничего не скачано
      expect(find.text('ЧТК и этика'), findsWidgets); // обычное расписание работает
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Поиск: свободные аудитории и расписание преподавателя', (tester) async {
    await _start(tester, prefs: profile); // среда 07.10.2026 13:30 МСК, 3 пара идёт

    await tester.tap(find.text('Поиск').last);
    await _settle(tester);

    // Преподаватель: набираем имя («Сайд-Усманович» — из середины полного ФИО) → выбираем из подсказок
    await tester.enterText(find.byType(TextField).first, 'Сайд-Усман');
    await _settle(tester);
    await tester.tap(find.text('Халиев Магомед Сайд-Усманович').last);
    await _settle(tester);
    expect(find.textContaining('Сейчас ведёт: Технологическое предпринимательство'), findsOneWidget);

    // Свободные аудитории на 3 пару: 2-05 занята, значит в списке свободных её нет
    await tester.tap(find.text('Аудитория'));
    await _settle(tester);
    await tester.tap(find.text('Свободные'));
    await _settle(tester);
    await tester.tap(find.text('3 пара'));
    await _settle(tester);
    expect(find.textContaining('свободно'), findsOneWidget);
    expect(find.widgetWithText(Chip, '2-05'), findsNothing);
    expect(find.widgetWithText(Chip, '3 корпус'), findsNothing); // «3 корпус» — не аудитория
  });

  testWidgets('Баннер «Расписание обновилось» показывается и закрывается кнопкой «Понятно»', (tester) async {
    await _start(tester, prefs: {...profile, 'updateBanner': ['Изменено: Ср, 4 пара — ЧТК и этика (аудитория: 2-15 → 2-16)']});
    expect(find.text('Расписание обновилось: 1 изменение'), findsOneWidget);
    expect(find.textContaining('2-15 → 2-16'), findsOneWidget);

    await tester.tap(find.text('Понятно'));
    await _settle(tester);
    expect(find.text('Расписание обновилось: 1 изменение'), findsNothing);
  });

  testWidgets('Крупный шрифт (×2) и узкий экран: ни на одной вкладке нет переполнения', (tester) async {
    // Настоящий шрифт приложения: тестовый шрифт Ahem намного шире и дал бы ложные переполнения
    await tester.runAsync(() async {
      final loader = FontLoader('Onest')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Onest.ttf').readAsBytesSync())));
      await loader.load();
    });
    // Подсказка про виджет тоже показана (телефон умеет добавлять виджеты) — она не должна переполняться
    await _start(tester, prefs: profile, extraOverrides: [widgetPinnerProvider.overrideWithValue(FakeWidgetPinner(supported: true))]);
    tester.view.physicalSize = const Size(320, 640); // узкий телефон
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _settle(tester);

    for (final tab in ['Сегодня', 'Неделя', 'ДЗ', 'Поиск', 'Настройки']) {
      await tester.tap(find.text(tab).last);
      await _settle(tester);
      final problem = tester.takeException();
      if (problem != null) fail('вкладка «$tab» ломается при крупном шрифте: $problem');
    }
  });

  group('Значок ДЗ на паре', () {
    // ЧТК и этика идёт сегодня в 14:40 (среда 07.10.2026): задания на этот день попадают на её карточку
    Future<ProviderContainer> startWithThreeSources(WidgetTester tester) async {
      final backend = FakeBackend(hash: 'x');
      backend.homework['h1'] = backend.hw(subject: 'ЧТК и этика', due: '2026-10-07', text: 'Староста просит: §5');
      backend.teacherRows['b/ofo-1-bi-25'] = {
        'id': 'b/ofo-1-bi-25', 'group_id': 'ofo-1-bi-25', 'batch_id': 'b', 'author': 'Халиев М.С-У.', 'subject': 'ЧТК и этика',
        'body': 'Преподаватель просит: конспект', 'due_date': '2026-10-07', 'kind': null, 'subgroup': null, 'files': <Map<String, dynamic>>[],
        'deleted': false, 'updated_at': '2026-10-09T12:00:00+00:00',
      };
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);
      final container = ProviderScope.containerOf(tester.element(find.byType(UniGrafApp)));
      await tester.runAsync(() => container.read(homeworkRepositoryProvider).add(HomeworkItem(
            subject: 'ЧТК и этика',
            text: 'Своя заметка',
            dueDate: parseDay('2026-10-07'),
            createdAt: DateTime.utc(2026, 10, 6),
          )));
      container.invalidate(homeworkProvider);
      await _settle(tester);
      return container;
    }

    testWidgets('на карточке один значок с цифрой 3; нажатие открывает окно: преподаватель, староста, ваше', (tester) async {
      await startWithThreeSources(tester);
      expect(find.byType(HomeworkBadge), findsOneWidget); // только у ЧТК: у других пар задания нет
      expect(find.descendant(of: find.byType(HomeworkBadge), matching: find.text('3')), findsOneWidget);

      await tester.tap(find.byType(HomeworkBadge));
      await _settle(tester);
      expect(find.textContaining('ДЗ на 7 октября'), findsOneWidget);
      expect(find.textContaining('3 задания'), findsOneWidget);
      final teacher = tester.getTopLeft(find.text('Преподаватель просит: конспект')).dy;
      final headman = tester.getTopLeft(find.text('Староста просит: §5')).dy;
      final mine = tester.getTopLeft(find.text('Своя заметка')).dy;
      expect(teacher, lessThan(headman));
      expect(headman, lessThan(mine));
      expect(find.text('Преподаватель'), findsOneWidget);
      expect(find.text('Староста'), findsOneWidget);
      expect(find.text('Мои'), findsOneWidget);
    });

    testWidgets('значок ДЗ доступен читалке экрана отдельной кнопкой и открывает окно (а не меню пары)', (tester) async {
      final handle = tester.ensureSemantics();
      await startWithThreeSources(tester);
      final badge = find.bySemanticsLabel(RegExp(r'Домашнее задание: 3 задания'));
      expect(badge, findsOneWidget);
      // нажатие именно по «семантическому» узлу: у значка он свой, а не у карточки (так делает читалка экрана и веб с включённой доступностью)
      tester.binding.pipelineOwner.semanticsOwner!.performAction(tester.getSemantics(badge).id, SemanticsAction.tap);
      await _settle(tester);
      expect(find.textContaining('ДЗ на 7 октября'), findsOneWidget);
      expect(find.text('Действия с парой'), findsNothing);
      handle.dispose();
    });

    testWidgets('«Всё выполнено» отмечает все три: значок становится серым с галочкой, а ДЗ старосты помнится в телефоне', (tester) async {
      await startWithThreeSources(tester);
      await tester.tap(find.byType(HomeworkBadge));
      await _settle(tester);
      await tester.tap(find.text('Всё выполнено'));
      await _settle(tester);
      expect(find.text('Снять отметки'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10)); // тап по затемнению закрывает окно
      await _settle(tester);

      final badge = tester.widget<HomeworkBadge>(find.byType(HomeworkBadge));
      expect(badge.homework.allDone, isTrue);
      expect(find.descendant(of: find.byType(HomeworkBadge), matching: find.byIcon(Icons.check_rounded)), findsOneWidget); // галочка на значке
      final sp = await SharedPreferences.getInstance();
      expect(sp.getStringList('groupHomeworkDone'), containsAll(['h1', 'b/ofo-1-bi-25']));
    });

    testWidgets('одно задание можно отметить отдельно: значок остаётся красным с цифрой 2', (tester) async {
      await startWithThreeSources(tester);
      await tester.tap(find.byType(HomeworkBadge));
      await _settle(tester);
      await tester.tap(find.byType(Checkbox).first);
      await _settle(tester);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      final badge = tester.widget<HomeworkBadge>(find.byType(HomeworkBadge));
      expect(badge.homework.open, 2);
      expect(badge.homework.allDone, isFalse);
    });

    testWidgets('«Открыть в «ДЗ»» переключает на вкладку ДЗ и показывает раздел первого невыполненного (преподаватель)', (tester) async {
      await startWithThreeSources(tester);
      await tester.tap(find.byType(HomeworkBadge));
      await _settle(tester);
      await tester.tap(find.text('Открыть в «ДЗ»'));
      await _settle(tester);
      expect(find.text('Домашка'), findsOneWidget);
      expect(find.text('Преподаватель просит: конспект'), findsOneWidget);
      expect(find.text('Староста просит: §5'), findsNothing); // это другой раздел
    });

    testWidgets('крупный шрифт ×2 на 320 dp: карточка со значком, окно и «Неделя» не переполняются', (tester) async {
      await tester.runAsync(() async {
        final loader = FontLoader('Onest')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Onest.ttf').readAsBytesSync())));
        await loader.load();
      });
      await startWithThreeSources(tester);
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'карточка пары со значком');

      await tester.dragUntilVisible(find.byType(HomeworkBadge), find.byType(Scrollable).first, const Offset(0, -150));
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'карточка пары со значком после прокрутки');
      await tester.tap(find.byType(HomeworkBadge));
      await _settle(tester);
      await tester.dragUntilVisible(find.text('Своя заметка'), find.byType(ListView).last, const Offset(0, -80)); // список в окне прокручивается
      expect(find.text('Своя заметка'), findsOneWidget);
      expect(find.text('Открыть в «ДЗ»'), findsOneWidget); // кнопки внизу остаются на месте
      expect(tester.takeException(), isNull, reason: 'окно с заданиями');
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);

      await tester.tap(find.text('Неделя').last);
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'неделя со значком');
    });

    testWidgets('без заданий значка нет', (tester) async {
      await _start(tester, prefs: profile);
      expect(find.byType(HomeworkBadge), findsNothing);
    });

    testWidgets('в «Неделе» значок тоже нажимается и открывает то же окно', (tester) async {
      await startWithThreeSources(tester);
      await tester.tap(find.text('Неделя').last);
      await _settle(tester);
      expect(find.byType(HomeworkInlineBadge), findsOneWidget);
      await tester.ensureVisible(find.byType(HomeworkInlineBadge));
      await tester.tap(find.byType(HomeworkInlineBadge));
      await _settle(tester);
      expect(find.text('Своя заметка'), findsOneWidget);
      expect(find.text('Всё выполнено'), findsOneWidget);
    });
  });

  group('Подсказка о дубле при добавлении ДЗ', () {
    testWidgets('если староста уже задал на этот предмет и срок, показываем подсказку; «Не добавлять» закрывает окно', (tester) async {
      final index = ScheduleIndex.fromJson(jsonDecode(File('test/fixtures/index.json').readAsStringSync()) as Map<String, dynamic>);
      final schedule = GroupSchedule.fromJson(jsonDecode(File('test/fixtures/ofo-1-bi-25.json').readAsStringSync()) as Map<String, dynamic>);
      final due = nextOccurrence('ЧТК и этика', parseDay('2026-10-07'), index, schedule,
          const UserProfile(formCode: 'ofo', groupId: 'ofo-1-bi-25', subgroup: 1, pe: PeChoice.male))!;
      final dueText = due.toIso8601String().substring(0, 10);

      final backend = FakeBackend(hash: 'x');
      backend.homework['h1'] = backend.hw(subject: 'ЧТК и этика', due: dueText, text: 'Староста уже задал это');
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      expect(find.text('На эту пару уже задано'), findsOneWidget);
      expect(find.textContaining('Староста уже задал это'), findsOneWidget);
      expect(find.text('Новое ДЗ'), findsOneWidget);

      await tester.tap(find.text('Не добавлять'));
      await _settle(tester);
      expect(find.text('Новое ДЗ'), findsNothing);
    });

    testWidgets('если ничего не задано, подсказки нет', (tester) async {
      await _start(tester, prefs: profile);
      await tester.longPress(find.text('ЧТК и этика').last);
      await _settle(tester);
      await tester.tap(find.text('Добавить ДЗ'));
      await _settle(tester);
      expect(find.text('Новое ДЗ'), findsOneWidget);
      expect(find.text('На эту пару уже задано'), findsNothing);
    });
  });

  testWidgets('«Неделя» при шрифте ×1,6 на 360 dp: время пары и название дня не рвутся', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader('Onest')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Onest.ttf').readAsBytesSync())));
      await loader.load();
    });
    await _start(tester, prefs: profile);
    tester.view.physicalSize = const Size(360, 780);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _settle(tester);

    await tester.tap(find.text('Неделя').last);
    await _settle(tester);
    expect(tester.takeException(), isNull);

    // сколько строк занял текст: у перенесённого слова прямоугольников выделения больше одного
    int lines(Finder f) {
      final p = tester.renderObject<RenderParagraph>(f);
      return p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: p.text.toPlainText().length)).length;
    }

    final times = find.byWidgetPredicate((w) => w is Text && RegExp(r'^\d\d:\d\d$').hasMatch(w.data ?? ''));
    expect(times, findsWidgets);
    for (var i = 0; i < times.evaluate().length; i++) {
      expect(lines(times.at(i)), 1, reason: 'время №$i перенеслось на вторую строку');
    }
    // название дня целиком (сжимается, но не обрезается многоточием)
    final monday = find.text('Понедельник');
    expect(monday, findsWidgets);
    final para = tester.renderObject<RenderParagraph>(monday.first);
    expect(para.didExceedMaxLines, isFalse);
    // переключатель недель под заголовком, на всю ширину: обе подписи видны без «· сейчас»
    expect(find.text('1 неделя'), findsOneWidget);
    expect(find.text('2 неделя'), findsOneWidget);
  });

  testWidgets('После конца семестра «Сегодня» говорит, что семестр закончился, и не показывает номер недели', (tester) async {
    await _start(tester, prefs: profile, now: DateTime.utc(2027, 1, 15, 10)); // 15 января 2027, семестр шёл до 26 декабря
    await _settle(tester);
    expect(find.text('Семестр закончился'), findsWidgets);
    expect(find.text('Вне семестра'), findsOneWidget);
    expect(find.textContaining('неделя'), findsNothing);
    expect(find.text('Свободный день'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Крупный шрифт (×2): поиск преподавателя с длинным полным ФИО и режимы поиска не ломаются', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader('Onest')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Onest.ttf').readAsBytesSync())));
      await loader.load();
    });
    await _start(tester, prefs: profile);
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _settle(tester);

    await tester.tap(find.text('Поиск').last);
    await _settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Сайд-Усман');
    await _settle(tester);
    await tester.tap(find.text('Халиев Магомед Сайд-Усманович').last);
    await _settle(tester);
    expect(tester.takeException(), isNull);

    for (final mode in ['Аудитория', 'Свободные', 'Пары в аудитории', 'Группа', 'Преподаватель']) {
      await tester.tap(find.text(mode));
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'режим «$mode»');
    }
  });

  testWidgets('Поиск группы: ввод названия, пары на день, подгруппы; выбор кнопкой по курсу', (tester) async {
    await _start(tester, prefs: profile); // среда 07.10.2026 13:30 МСК
    await tester.tap(find.text('Поиск').last);
    await _settle(tester);
    await tester.tap(find.text('Группа'));
    await _settle(tester);

    // Пока группа не выбрана: подсказка и кнопки групп по курсам
    expect(find.textContaining('Введите название группы'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, '2 БИ-25'), findsOneWidget);

    // Ввод «би25» → подсказки → выбор
    await tester.enterText(find.byType(TextField).first, 'би25');
    await _settle(tester);
    await tester.tap(find.text('2 БИ-25').last);
    await _settle(tester);
    // Среда у 2 БИ-25: в 2 пару разные предметы у подгрупп (с пометкой), в 3 — общая лекция. «Сегодня» под вкладкой не видна
    expect(find.text('Технологическое предпринимательство').hitTestable(), findsNWidgets(2));
    expect(find.text('п/г 2').hitTestable(), findsOneWidget);
    expect(find.textContaining('без правок старосты'), findsOneWidget);
    expect(find.text('Обе подгруппы'), findsOneWidget);

    // Другой день, переключение подгруппы — без ошибок
    await tester.tap(find.text('Завтра'));
    await _settle(tester);
    await tester.tap(find.text('БИ-25-3'));
    await _settle(tester);
    expect(tester.takeException(), isNull);

    // Режим помнит группу: вернулись — поле с названием, расписание на месте
    await tester.tap(find.text('Преподаватель'));
    await _settle(tester);
    await tester.tap(find.text('Группа'));
    await _settle(tester);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '2 БИ-25');
  });

  testWidgets('Поиск группы: кнопка с названием открывает расписание', (tester) async {
    await _start(tester, prefs: profile);
    await tester.tap(find.text('Поиск').last);
    await _settle(tester);
    await tester.tap(find.text('Группа'));
    await _settle(tester);
    await tester.ensureVisible(find.widgetWithText(ActionChip, '1 БИ-25'));
    await tester.tap(find.widgetWithText(ActionChip, '1 БИ-25'));
    await _settle(tester);
    expect(find.text('Технологическое предпринимательство').hitTestable(), findsOneWidget); // «Сегодня» под вкладкой тоже есть, но не видна
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '1 БИ-25');
  });

  testWidgets('Поиск аудитории: подсказка объясняет, что вводить; переключатель «Пары в аудитории / Свободные»', (tester) async {
    await _start(tester, prefs: profile);
    await tester.tap(find.text('Поиск').last);
    await _settle(tester);
    await tester.tap(find.text('Аудитория'));
    await _settle(tester);

    expect(find.text('Пары в аудитории'), findsNWidgets(2)); // кнопка переключателя и заголовок подсказки
    expect(find.textContaining('Введите номер, например 2-05'), findsOneWidget);
    expect(find.textContaining('выберите «Свободные»'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '2-15');
    await _settle(tester);
    await tester.tap(find.text('2-15').last);
    await _settle(tester);
    expect(find.text('ЧТК и этика').hitTestable(), findsOneWidget);

    // «Свободные» и обратно: номер аудитории остаётся в поле
    await tester.tap(find.text('Свободные'));
    await _settle(tester);
    expect(find.textContaining('свободно'), findsOneWidget);
    await tester.tap(find.text('Пары в аудитории').first);
    await _settle(tester);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '2-15');
    expect(find.text('ЧТК и этика').hitTestable(), findsOneWidget);
  });

  testWidgets('Позже: учитываем старый флаг и интервал, не просим разрешение', (tester) async {
    final gateway = FakeGateway();
    await _start(tester, prefs: {...profile, 'notificationPermissionAsked': true, 'notifyBeforeMin': 15}, gateway: gateway);
    expect(find.textContaining('за 15 минут до пары'), findsOneWidget);
    await tester.tap(find.text('Позже'));
    await _settle(tester);
    expect((await SharedPreferences.getInstance()).getInt('notificationAskCount'), 2);
    expect(gateway.permissionRequests, 0);
    expect(find.text('Позже'), findsNothing);
  });

  testWidgets('Без напоминаний о парах предлагаем только ДЗ', (tester) async {
    await _start(tester, prefs: {...profile, 'notifyBeforeMin': 0}, gateway: FakeGateway());
    expect(find.text('Напоминать вечером о ДЗ на завтра?'), findsOneWidget);
  });

  testWidgets('При выключенных напоминаниях вопроса нет', (tester) async {
    await _start(tester, prefs: {...profile, 'notifyBeforeMin': 0, 'eveningHomeworkReminder': false}, gateway: FakeGateway());
    expect(find.text('Разрешить'), findsNothing);
  });

  testWidgets('Уведомления: план строится из расписания, разрешение спрашивается один раз', (tester) async {
    final gateway = FakeGateway();
    await _start(tester, prefs: profile, gateway: gateway); // среда 07.10.2026 13:30 МСК
    await _settle(tester);

    expect(gateway.permissionRequests, 0);
    await tester.tap(find.text('Разрешить'));
    await _settle(tester);
    expect(gateway.permissionRequests, 1);
    expect(gateway.plans, isNotEmpty);
    final titles = gateway.lastPlan.map((n) => n.title).toList();
    expect(titles.first, 'ЧТК и этика → 2-15'); // пара в 14:40, напоминание в 14:30
    expect(titles, isNot(contains('Технологическое предпринимательство → 2-05'))); // уже идёт
  });

  testWidgets('Уведомления: если разрешения нет, кнопка в настройках открывает настройки телефона', (tester) async {
    final gateway = FakeGateway()..grantOnRequest = false; // пользователь отказал
    await _start(tester, prefs: {...profile, 'notificationAskCount': 2}, gateway: gateway);
    await _openSettings(tester, 'Уведомления');
    expect(gateway.permissionRequests, 0, reason: 'после двух вопросов при запуске больше не спрашиваем');

    await tester.tap(find.text('Разрешить уведомления'));
    await _settle(tester);
    expect(gateway.settingsOpened, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    gateway.granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(find.text('Разрешить уведомления'), findsNothing);
  });

  testWidgets('Уведомления: нажатие открывает нужный день или вкладку «ДЗ»', (tester) async {
    final gateway = FakeGateway()..granted = true;
    await _start(tester, prefs: profile, gateway: gateway); // среда 07.10.2026
    expect(gateway.lastPlan.first.payload, 'day:2026-10-07');
    expect(find.textContaining('7 октября'), findsWidgets);

    gateway.tapController.add('day:2026-10-09'); // пятница
    await _settle(tester);
    expect(find.textContaining('9 октября'), findsWidgets);
    expect(find.textContaining('7 октября'), findsNothing);

    gateway.tapController.add(homeworkPayload);
    await _settle(tester);
    expect(find.text('Добавить ДЗ'), findsOneWidget);
  });

  testWidgets('Личные правки: отмена пары убирает её с экрана и из уведомлений, «Мои правки» возвращает', (tester) async {
    final gateway = FakeGateway()..granted = true;
    await _start(tester, prefs: profile, gateway: gateway);
    expect(find.text('ЧТК и этика'), findsWidgets);

    // Долгое нажатие на строку пары → «Отменить пару»
    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    expect(find.text('Отменить пару'), findsOneWidget);
    await tester.tap(find.text('Отменить пару'));
    await _settle(tester);

    expect(find.text('ЧТК и этика'), findsNothing);
    expect(gateway.lastPlan.map((n) => n.title), isNot(contains('ЧТК и этика → 2-15')));
    expect(find.text('Мои правки (1)'), findsOneWidget);

    // Открываем список правок и убираем отмену
    await tester.tap(find.text('Мои правки (1)'));
    await _settle(tester);
    expect(find.text('Отменена: 4 пара'), findsOneWidget);
    await tester.tap(find.byTooltip('Убрать правку'));
    await _settle(tester);
    await tester.tapAt(const Offset(10, 10)); // закрыть окно
    await _settle(tester);

    expect(find.text('ЧТК и этика'), findsWidgets);
    expect(gateway.lastPlan.map((n) => n.title), contains('ЧТК и этика → 2-15'));
  });

  testWidgets('Личные правки: изменение аудитории показывается на экране и помечается', (tester) async {
    await _start(tester, prefs: profile);
    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    await tester.tap(find.text('Изменить'));
    await _settle(tester);

    await tester.enterText(find.widgetWithText(TextField, 'Аудитория'), '3-01');
    await tester.tap(find.text('Сохранить'));
    await _settle(tester);

    expect(find.text('3-01'), findsWidgets);
    expect(find.text('2-15'), findsNothing);
    expect(find.text('изменено вами'), findsOneWidget);
  });

  testWidgets('Личные правки: своя пара на свободный день', (tester) async {
    // Пятница 09.10 у юношей пуста (физ-ра только у девушек). Приложение сразу открывает субботу — листаем назад
    await _start(tester, prefs: profile, now: DateTime.utc(2026, 10, 9, 8, 0)); // пт 09.10, 11:00 МСК
    await tester.fling(find.byType(PageView), const Offset(600, 0), 2000);
    await _settle(tester);
    await tester.pumpAndSettle(); // дать странице докатиться до конца
    await _settle(tester);
    expect(find.textContaining('Пятница, 9 октября'), findsOneWidget);
    expect(find.text('Пар нет'), findsOneWidget);

    await tester.tap(find.text('Мои правки').hitTestable());
    await _settle(tester);
    await tester.tap(find.text('Добавить свою пару'));
    await _settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Название'), 'Консультация');
    await tester.enterText(find.widgetWithText(TextField, 'Аудитория'), '2-10');
    await tester.pump();
    await tester.tap(find.text('Добавить'));
    await _settle(tester);
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);

    expect(find.text('Консультация'), findsWidgets);
    expect(find.text('2-10'), findsWidgets);
  });

  testWidgets('Перенос пары: ЧТК с 4 пары на 5 — на экране «перенесено», старое место пустое', (tester) async {
    final gateway = FakeGateway()..granted = true;
    await _start(tester, prefs: profile, gateway: gateway); // ср 07.10, 13:30
    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    await tester.tap(find.text('Перенести'));
    await _settle(tester);
    expect(find.text('Перенести пару'), findsOneWidget);

    await tester.tap(find.text('5 пара'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Перенести'));
    await _settle(tester);

    // Время 5 пары — 16:20 (раньше ЧТК была в 14:40)
    expect(find.text('16:20–17:50'), findsOneWidget);
    expect(find.text('14:40–16:10'), findsNothing);
    expect(find.text('перенесено'), findsOneWidget);
    // Напоминание теперь за 10 минут до 16:20, то есть в 16:10 (13:10 UTC)
    expect(gateway.lastPlan.first.title, 'ЧТК и этика → 2-15');
    expect(gateway.lastPlan.first.fireAt, DateTime.utc(2026, 10, 7, 13, 10));
  });

  testWidgets('Отмена каждую неделю: в «Мои правки» видно правило, удаление возвращает пару', (tester) async {
    await _start(tester, prefs: profile);
    await tester.longPress(find.text('ЧТК и этика').last);
    await _settle(tester);
    await tester.tap(find.text('Отменить каждую неделю'));
    await _settle(tester);
    expect(find.text('ЧТК и этика'), findsNothing);

    await tester.tap(find.text('Мои правки (1)'));
    await _settle(tester);
    expect(find.textContaining('каждую неделю'), findsWidgets);
    await tester.tap(find.byTooltip('Убрать правку'));
    await _settle(tester);
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);
    expect(find.text('ЧТК и этика'), findsWidgets);
  });


  group('Режим преподавателя', () {
    // Преподаватель, у которого в среду 7 октября 13:00 общая лекция «Технологическое предпринимательство» у двух групп БИ-25
    const teacher = 'Халиев Магомед Сайд-Усманович';
    const teacherPrefs = {'role': 'teacher', 'teacherName': teacher};
    const teacherSession = {'teacherToken': 'tok-teacher-TEACHCODE', 'teacherCodeName': 'Халиев М.С-У.', 'teacherCodeGroups': ['ofo-1-bi-25', 'ofo-2-bi-25']};

    testWidgets('Настройки преподавателя: свои предметы и уже разрешённые уведомления', (tester) async {
      await _start(tester, prefs: teacherPrefs);
      await _openSettings(tester, 'Предметы');
      expect(find.text('Название и цвет каждого вашего предмета'), findsOneWidget);
      await _back(tester);
      await tester.tap(find.text('Уведомления'));
      await _settle(tester);
      expect(find.text('Напоминание перед парой'), findsOneWidget);
      expect(find.text('Разрешить уведомления'), findsNothing);
    });

    testWidgets('первый запуск: «Я преподаватель» → поиск себя в списке → расписание, где вместо преподавателя группы', (tester) async {
      await _start(tester);
      await tester.tap(find.text('Я преподаватель'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Халиев');
      await _settle(tester);
      await tester.tap(find.text(teacher));
      await _settle(tester);

      // среда 07.10.2026 13:30: идёт общая лекция, на карточке группы
      expect(find.text('Технологическое предпринимательство'), findsWidgets);
      expect(find.textContaining('1\u00A0БИ-25'), findsWidgets);
      expect(find.textContaining('2\u00A0БИ-25'), findsWidgets);
      expect(find.text('Мои правки'), findsNothing); // личных правок у преподавателя нет
      expect(tester.takeException(), isNull);
    });

    testWidgets('меню пары у преподавателя: группы, «Отправить ДЗ студентам», без «Отменить/Перенести/Изменить»', (tester) async {
      await _start(tester, prefs: teacherPrefs);
      await _settle(tester);
      await tester.longPress(find.text('Технологическое предпринимательство').last);
      await _settle(tester);
      expect(find.text('Группы'), findsOneWidget);
      expect(find.text('Отправить ДЗ студентам'), findsOneWidget);
      expect(find.text('Название и цвет'), findsOneWidget);
      expect(find.text('Отменить пару'), findsNothing);
      expect(find.text('Перенести'), findsNothing);
      expect(find.text('Изменить'), findsNothing);
    });

    testWidgets('вкладка «ДЗ» без кода предлагает ввести код: неверный — ошибка, верный — открывается отправка', (tester) async {
      final backend = FakeBackend();
      await _start(tester, prefs: teacherPrefs, sharedApi: backend.api());
      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      expect(find.text('Домашка студентам'), findsOneWidget);
      expect(find.text('Ввести код'), findsOneWidget);

      await tester.tap(find.text('Ввести код'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'WRONG');
      await tester.tap(find.text('Подтвердить'));
      await _settle(tester);
      expect(find.textContaining('Код не подошёл'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'teachcode'); // регистр не важен
      await tester.tap(find.text('Подтвердить'));
      await _settle(tester);
      expect(find.textContaining('Подпись для студентов: Халиев М.С-У.'), findsOneWidget);
      expect(find.text('Отправить ДЗ'), findsOneWidget);
      expect(find.text('Вы пока ничего не отправляли'), findsOneWidget);
    });

    testWidgets('отправка ДЗ: уходит всем разрешённым группам предмета и появляется в списке отправленного', (tester) async {
      final backend = FakeBackend();
      await _start(tester, prefs: {...teacherPrefs, ...teacherSession}, sharedApi: backend.api());
      await _settle(tester);

      await tester.longPress(find.text('Технологическое предпринимательство').last);
      await _settle(tester);
      await tester.tap(find.text('Отправить ДЗ студентам'));
      await _settle(tester);
      expect(find.text('1 БИ-25'), findsWidgets); // кнопки групп
      await tester.enterText(find.byType(TextField).last, 'Подготовить доклад');
      await tester.pump();
      await tester.tap(find.text('Отправить'));
      await _settle(tester);

      expect(backend.calls, contains('put_teacher_homework'));
      expect(backend.teacherRows.values.map((r) => r['group_id']).toSet(), {'ofo-1-bi-25', 'ofo-2-bi-25'});
      final row = backend.teacherRows.values.first;
      expect(row['body'], 'Подготовить доклад');
      expect(row['subject'], 'Технологическое предпринимательство');
      expect(row['author'], 'Халиев М.С-У.');

      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      expect(find.text('Подготовить доклад'), findsOneWidget);
      expect(find.text('1 БИ-25'), findsWidgets);

      // удалить у студентов
      await tester.tap(find.byTooltip('Действия с заданием'));
      await _settle(tester);
      await tester.tap(find.text('Удалить у студентов'));
      await _settle(tester);
      await tester.tap(find.text('Удалить'));
      await _settle(tester);
      expect(backend.teacherRows.values.every((r) => r['deleted'] == true), isTrue);
      expect(find.text('Подготовить доклад'), findsNothing);
    });

    testWidgets('группа, которой нет в коде преподавателя, не предлагается и объясняется', (tester) async {
      final backend = FakeBackend()..teacherCodes['TEACHCODE'] = (name: 'Халиев М.С-У.', groups: ['ofo-1-bi-25']);
      await _start(tester, prefs: {...teacherPrefs, 'teacherToken': 'tok-teacher-TEACHCODE', 'teacherCodeName': 'Халиев М.С-У.', 'teacherCodeGroups': ['ofo-1-bi-25']}, sharedApi: backend.api());
      await _settle(tester);
      await tester.longPress(find.text('Технологическое предпринимательство').last);
      await _settle(tester);
      await tester.tap(find.text('Отправить ДЗ студентам'));
      await _settle(tester);
      expect(find.textContaining('Нет разрешения на отправку'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Текст');
      await tester.pump();
      await tester.tap(find.text('Отправить'));
      await _settle(tester);
      expect(backend.teacherRows.values.map((r) => r['group_id']).toSet(), {'ofo-1-bi-25'});
    });

    testWidgets('студент видит ДЗ преподавателя во вкладке «Преподаватели» с именем автора', (tester) async {
      final backend = FakeBackend();
      backend.teacherRows['b/ofo-1-bi-25'] = {
        'id': 'b/ofo-1-bi-25', 'group_id': 'ofo-1-bi-25', 'batch_id': 'b', 'author': 'Халиев М.С-У.', 'subject': 'Философия',
        'body': 'Прочитать главу 5', 'due_date': '2026-10-14', 'kind': null, 'subgroup': null, 'files': <Map<String, dynamic>>[],
        'deleted': false, 'updated_at': '2026-10-09T12:00:00+00:00',
      };
      await _start(tester, prefs: profile, sharedApi: backend.api());
      await _settle(tester);
      await tester.tap(find.text('ДЗ').last);
      await _settle(tester);
      await tester.tap(find.textContaining('Преподаватели'));
      await _settle(tester);
      expect(find.text('Прочитать главу 5'), findsOneWidget);
      expect(find.textContaining('от преподавателя: Халиев Магомед Сайд-Усманович'), findsOneWidget);
      expect(find.byTooltip('Удалить для всей группы'), findsNothing); // удалять может только преподаватель
    });

    testWidgets('переключение ролей: студент → преподаватель → студент, профиль студента сохраняется', (tester) async {
      await _start(tester, prefs: profile);
      expect(find.text('ЧТК и этика'), findsWidgets);

      await _openSettings(tester);
      await tester.tap(find.text('1 БИ-25'));
      await _settle(tester);
      await tester.tap(find.text('Я преподаватель'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Халиев');
      await _settle(tester);
      await tester.tap(find.text(teacher));
      await _settle(tester);

      // теперь расписание преподавателя
      if (find.byType(BackButton).evaluate().isNotEmpty) await _back(tester);
      await tester.tap(find.text('Сегодня').last);
      await _settle(tester);
      expect(find.textContaining('1\u00A0БИ-25'), findsWidgets);
      expect(find.text('ЧТК и этика'), findsNothing);

      await _openSettings(tester);
      await tester.tap(find.text('режим преподавателя'));
      await _settle(tester);
      expect(find.text('Режим студента'), findsOneWidget);
      await tester.tap(find.text('Режим студента'));
      await _settle(tester);
      await _back(tester);
      await tester.tap(find.text('Сегодня').last);
      await _settle(tester);
      expect(find.text('ЧТК и этика'), findsWidgets); // группа студента на месте
    });
  });

  group('Обновление приложения', () {
    List overridesFor(String current, UpdateInfo info) => [
          appVersionProvider.overrideWithValue(current),
          updateEnabledProvider.overrideWithValue(true),
          updateFetcherProvider.overrideWithValue(() async => info),
        ];

    testWidgets('на сайте версия новее: над содержимым появляется плашка, «Позже» её убирает', (tester) async {
      await _start(tester, prefs: profile, extraOverrides: overridesFor('0.3.4', const UpdateInfo(latest: '0.3.5')));
      expect(find.text('Вышла версия 0.3.5'), findsOneWidget);
      expect(find.text('2 неделя'), findsOneWidget); // расписание на месте
      await tester.tap(find.byTooltip('Позже'));
      await tester.pump();
      expect(find.text('Вышла версия 0.3.5'), findsNothing);
    });

    testWidgets('версия ниже минимальной: вместо приложения — экран «Нужно обновить»', (tester) async {
      await _start(tester, prefs: profile, extraOverrides: overridesFor('0.3.0', const UpdateInfo(latest: '0.3.5', min: '0.3.3')));
      expect(find.text('Нужно обновить приложение'), findsOneWidget);
      expect(find.text('Сегодня'), findsNothing);
    });

    testWidgets('нет данных о новой версии: плашки и блокировки нет', (tester) async {
      await _start(tester, prefs: profile);
      expect(find.textContaining('Вышла версия'), findsNothing);
      expect(find.text('Нужно обновить приложение'), findsNothing);
    });
  });

  group('Удобство на разных экранах', () {
    testWidgets('первый запуск на небольшом экране: после выбора формы список сам подкручивается к «Курсу»', (tester) async {
      await _start(tester);
      tester.view.physicalSize = const Size(390, 700);
      await tester.pump();
      await tester.tap(find.text('Очная'));
      await _settle(tester);
      // шаг «Курс» целиком в пределах экрана (без прокрутки он был бы ниже края)
      expect(tester.getRect(find.text('4 курс')).bottom, lessThanOrEqualTo(700));
      await tester.tap(find.text('2 курс'));
      await _settle(tester);
      expect(tester.getRect(find.text('1 БИ-25')).bottom, lessThanOrEqualTo(700));
    });

    testWidgets('широкий экран (компьютер): приложение встаёт колонкой по центру, а не растягивается на всю ширину', (tester) async {
      await _start(tester, prefs: profile);
      tester.view.physicalSize = const Size(1500, 900);
      await tester.pump();
      await _settle(tester);
      final scaffold = tester.getRect(find.byType(Scaffold).first);
      expect(scaffold.width, 720);
      expect(scaffold.center.dx, 750); // по центру окна
    });

    testWidgets('телефон: ширина не ограничивается', (tester) async {
      await _start(tester, prefs: profile);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();
      await _settle(tester);
      expect(tester.getRect(find.byType(Scaffold).first).width, 390);
    });
  });

  group('Неделя: дни отделены друг от друга', () {
    testWidgets('у каждого дня своя полоса: число, сколько пар, «сегодня»; сверху даты недели', (tester) async {
      await _start(tester, prefs: profile); // 07.10.2026, среда, 2 неделя
      await tester.tap(find.text('Неделя').last);
      await _settle(tester);

      expect(find.text('5–10 октября'), findsOneWidget); // даты недели в верхней панели
      expect(find.text('2 неделя · сейчас'), findsOneWidget);
      expect(find.text('Понедельник'), findsOneWidget);
      expect(find.text('4 пары · 09:00–16:10'), findsOneWidget); // сколько пар в этот день и во сколько
      expect(find.text('5'), findsWidgets); // плитка с числом дня
      expect(find.text('сегодня'), findsOneWidget); // только у 7 октября
      expect(find.text('Среда'), findsOneWidget);
    });

    testWidgets('дни без пар компактные: «пар нет», без точек и карточек', (tester) async {
      await _start(tester, prefs: profile);
      await tester.tap(find.text('Неделя').last);
      await _settle(tester);
      expect(find.textContaining('пар нет'), findsWidgets);
    });

    testWidgets('переключатель недели остаётся на месте и меняет даты', (tester) async {
      await _start(tester, prefs: profile);
      await tester.tap(find.text('Неделя').last);
      await _settle(tester);
      await tester.tap(find.text('1 неделя'));
      await _settle(tester);
      expect(find.text('12–17 октября'), findsOneWidget);
      expect(find.text('сегодня'), findsNothing); // сегодня во 2 неделе
    });
  });

  group('Неделя в воскресенье', () {
    testWidgets('воскресенье без своих пар: «Неделя» открывается на следующей неделе', (tester) async {
      // 11.10.2026 — воскресенье конца 2 недели (5–10 октября); следующая — 1 неделя, 12–17 октября
      await _start(tester, prefs: profile, now: DateTime.utc(2026, 10, 11, 10, 30));
      await tester.tap(find.text('Неделя').last);
      await _settle(tester);
      expect(find.text('12–17 октября'), findsOneWidget);
      expect(find.text('1 неделя · сейчас'), findsOneWidget);
      expect(find.text('сегодня'), findsNothing); // сегодня воскресенье, его в списке дней нет
    });

    testWidgets('в субботу неделя ещё текущая', (tester) async {
      await _start(tester, prefs: profile, now: DateTime.utc(2026, 10, 10, 10, 30));
      await tester.tap(find.text('Неделя').last);
      await _settle(tester);
      expect(find.text('5–10 октября'), findsOneWidget);
      expect(find.text('2 неделя · сейчас'), findsOneWidget);
    });
  });

  test('даты недели: в одном месяце и на стыке месяцев', () {
    expect(weekRangeText(DateTime(2026, 10, 5), DateTime(2026, 10, 10)), '5–10 октября');
    expect(weekRangeText(DateTime(2026, 9, 28), DateTime(2026, 10, 3)), '28 сент – 3 окт');
  });
}
