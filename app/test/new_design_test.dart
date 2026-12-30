import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/features/common/day_strip.dart';
import 'package:unigraf/features/common/glass_nav_bar.dart';
import 'package:unigraf/features/common/time_rail.dart';
import 'package:unigraf/features/homework/homework_card.dart';
import 'package:unigraf/theme/app_theme.dart';
import 'package:unigraf/theme/subject_palette.dart';

Widget _screen(Widget child, {bool still = false, double scale = 1}) => MaterialApp(
  theme: buildTheme(const ColorScheme.light()),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still, textScaler: TextScaler.linear(scale)),
      child: Material(child: Center(child: child)),
    ),
  ),
);

void main() {
  group('Нижняя панель', () {
    const items = [
      GlassNavItem(Icons.today_outlined, Icons.today, 'Сегодня'),
      GlassNavItem(Icons.calendar_view_week_outlined, Icons.calendar_view_week, 'Неделя'),
      GlassNavItem(Icons.assignment_outlined, Icons.assignment, 'ДЗ'),
      GlassNavItem(Icons.search, Icons.search, 'Поиск'),
      GlassNavItem(Icons.settings_outlined, Icons.settings, 'Настройки'),
    ];
    Widget bar({int index = 0, ValueChanged<int>? select}) => GlassNavBar(items: items, index: index, onSelect: select ?? (_) {});

    testWidgets('касание выбирает вкладку', (tester) async {
      final calls = <int>[];
      await tester.pumpWidget(_screen(bar(select: calls.add)));
      await tester.tap(find.text('Неделя'));
      expect(calls, [1]);
    });

    testWidgets('перетаскивание выбирает третью вкладку только при отпускании', (tester) async {
      final calls = <int>[];
      await tester.pumpWidget(_screen(bar(select: calls.add)));
      final finger = await tester.startGesture(tester.getCenter(find.text('Сегодня')));
      await finger.moveTo(tester.getCenter(find.text('Неделя')));
      await tester.pump();
      await finger.moveTo(tester.getCenter(find.text('ДЗ')));
      await tester.pump();
      expect(calls, isEmpty);
      await finger.up();
      await tester.pumpAndSettle();
      expect(calls, [2]);
    });

    testWidgets('без анимаций линза сразу на новой вкладке', (tester) async {
      await tester.pumpWidget(_screen(bar(), still: true));
      await tester.pumpWidget(_screen(bar(index: 2), still: true));
      // Активный значок полностью заменяет обычный в центре линзы.
      expect(find.byIcon(Icons.assignment), findsOneWidget);
      expect(find.byIcon(Icons.assignment_outlined), findsNothing);
      expect(find.byIcon(Icons.today), findsNothing);
    });

    testWidgets('при ширине 320 и двойном масштабе все подписи помещаются', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      // В тестовом шрифте все буквы одинаково широкие.
      await (FontLoader('Onest')..addFont(rootBundle.load('assets/fonts/Onest.ttf'))).load();
      await tester.pumpWidget(_screen(bar(), scale: 2));
      expect(tester.takeException(), isNull);
      for (final item in items) {
        final label = find.text(item.label);
        final tab = find.ancestor(of: label, matching: find.byType(InkWell));
        expect(tester.getRect(label).width, lessThanOrEqualTo(tester.getSize(tab).width), reason: item.label);
      }
    });

    testWidgets('все вкладки — кнопки, выбрана только одна', (tester) async {
      await tester.pumpWidget(_screen(bar(index: 1)));
      for (final (i, item) in items.indexed) {
        expect(tester.getSemantics(find.text(item.label)), isSemantics(isButton: true, hasSelectedState: true, isSelected: i == 1));
      }
    });
  });

  group('Задание', () {
    var calls = 0;
    setUp(() => calls = 0);
    Widget card() => HomeworkCard(
      subject: 'Алгебра',
      tone: subjectTone('Алгебра', Brightness.light),
      text: 'Решить задачу',
      due: 'к 7 октября',
      done: false,
      onToggle: () => calls++,
    );
    final check = find.byType(Checkbox);

    testWidgets('галочка сохраняется один раз через 480 мс', (tester) async {
      await tester.pumpWidget(_screen(card()));
      await tester.tap(check);
      await tester.pump(const Duration(milliseconds: 479));
      expect(calls, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(calls, 1);
      await tester.pumpAndSettle();
      expect(calls, 1);
    });

    testWidgets('два быстрых касания дают одну запись', (tester) async {
      await tester.pumpWidget(_screen(card()));
      await tester.tap(check);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(check);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
    });

    testWidgets('после закрытия карточки отметка сохраняется', (tester) async {
      await tester.pumpWidget(_screen(card()));
      await tester.tap(check);
      await tester.pumpWidget(const SizedBox());
      expect(calls, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
    });

    testWidgets('без анимаций отметка сохраняется сразу', (tester) async {
      await tester.pumpWidget(_screen(card(), still: true));
      await tester.tap(check);
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
    });
  });

  group('Дни недели', () {
    final today = DateTime(2026, 10, 7);
    Widget strip({ValueChanged<DateTime>? select, ValueChanged<int>? shift, Animation<double>? position}) => DayStrip(
      selected: today,
      today: today,
      lessonCounts: const [0, 1, 3, 2, 0, 0, 0],
      onSelect: select ?? (_) {},
      onShiftWeek: shift ?? (_) {},
      position: position ?? const AlwaysStoppedAnimation(2.0),
      dayAt: (day) => day.weekday - 1.0,
    );

    testWidgets('касание выбирает нужную дату', (tester) async {
      final days = <DateTime>[];
      await tester.pumpWidget(_screen(strip(select: days.add)));
      await tester.tap(find.text('9'));
      expect(days, [DateTime(2026, 10, 9)]);
    });

    testWidgets('свайп влево листает вперёд, вправо — назад', (tester) async {
      final shifts = <int>[];
      await tester.pumpWidget(_screen(strip(shift: shifts.add)));
      await tester.fling(find.byType(DayStrip), const Offset(-200, 0), 800);
      await tester.fling(find.byType(DayStrip), const Offset(200, 0), 800);
      expect(shifts, [1, -1]);
    });

    testWidgets('медленное движение пальцем тоже листает неделю, а случайное короткое — нет', (tester) async {
      final shifts = <int>[];
      await tester.pumpWidget(_screen(strip(shift: shifts.add)));
      await tester.timedDrag(find.byType(DayStrip), const Offset(-150, 0), const Duration(seconds: 3));
      expect(shifts, [1]);
      await tester.timedDrag(find.byType(DayStrip), const Offset(45, 0), const Duration(seconds: 2));
      expect(shifts, [1]);
    });

    testWidgets('плашка может быть между двумя днями', (tester) async {
      final position = AnimationController.unbounded(vsync: tester, value: 2);
      addTearDown(position.dispose);
      await tester.pumpWidget(_screen(strip(position: position)));
      position.value = 2.5;
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('скринридер читает дату, слово «сегодня» и число пар', (tester) async {
      await tester.pumpWidget(_screen(strip()));
      expect(find.bySemanticsLabel(RegExp('7 октября, сегодня, 3 пары')), findsOneWidget);
    });
  });

  group('Дорожка времени', () {
    Widget rail(bool bead, {int tick = 0}) => Column(
      children: [
        for (final node in [RailNode.past, RailNode.current, RailNode.future])
          TimeRailRow(
            node: node,
            bead: bead,
            tick: tick,
            reached: node != RailNode.future,
            fill: node == RailNode.past
                ? 1
                : node == RailNode.future
                ? 0
                : 0.5 + tick / 10,
            child: const SizedBox(height: 80),
          ),
      ],
    );

    for (final bead in [false, true]) {
      testWidgets('прошлая, текущая и будущая пары ${bead ? "с бусинкой" : "без бусинки"}', (tester) async {
        await tester.pumpWidget(_screen(rail(bead)));
        await tester.pumpAndSettle();
        expect(find.byType(TimeRailRow), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('без анимаций дорожка остаётся неподвижной и при смене минуты', (tester) async {
      await tester.pumpWidget(_screen(rail(true), still: true));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(_screen(rail(true, tick: 1), still: true));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
    });
  });
}
