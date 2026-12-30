// Окна, которые вырастают из карточек, смена темы кругом и окна посередине.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/core/formatting.dart';
import 'package:unigraf/features/common/app_dialog.dart';
import 'package:unigraf/features/common/app_sheet.dart';
import 'package:unigraf/features/common/glass_nav_bar.dart';
import 'package:unigraf/features/common/theme_reveal.dart';

Widget _app({bool still = false, bool present = true}) => MaterialApp(
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: still), child: child!),
      home: Scaffold(
        body: Column(children: [
          const SizedBox(height: 80),
          if (present)
            MorphSource(
              child: Builder(
                builder: (context) => InkWell(
                  onTap: () => showAppSheet<void>(context, builder: (_) => const SizedBox(height: 300, child: Text('Окно'))),
                  child: const SizedBox(width: 300, height: 90, child: Text('Карточка')),
                ),
              ),
            ),
        ]),
      ),
    );

void main() {
  testWidgets('окно вырастает из карточки и складывается обратно', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('Карточка'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Окно'), findsOneWidget);
    expect(find.byType(MorphSource), paintsNothing, reason: 'карточка превратилась в окно, на месте её нет');
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(BottomSheet)).dy, 600);

    Navigator.of(tester.element(find.text('Окно'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('Окно'), findsNothing);
    expect(find.byType(MorphSource), paints..paragraph(), reason: 'карточка вернулась');
    expect(tester.takeException(), isNull);
    // И второй раз тоже
    await tester.tap(find.text('Карточка'));
    await tester.pumpAndSettle();
    expect(find.text('Окно'), findsOneWidget);
  });

  testWidgets('закрыли на полпути, потянули пальцем, карточка исчезла — без ошибок', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('Карточка'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    Navigator.of(tester.element(find.text('Окно'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Окно'), findsNothing);

    await tester.tap(find.text('Карточка'));
    await tester.pumpAndSettle();
    await tester.fling(find.text('Окно'), const Offset(0, 250), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Окно'), findsNothing);

    await tester.tap(find.text('Карточка'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(present: false)); // пару отменили, пока меню открыто
    Navigator.of(tester.element(find.text('Окно'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Окно'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('анимации выключены: окно просто открывается', (tester) async {
    await tester.pumpWidget(_app(still: true));
    await tester.tap(find.text('Карточка'));
    await tester.pumpAndSettle();
    expect(find.text('Окно'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('смена темы: круг расходится и снимок убирается', (tester) async {
    Widget app(ThemeMode mode) => MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: mode,
          themeAnimationStyle: AnimationStyle.noAnimation,
          builder: (context, child) => ThemeReveal(child: child!),
          home: const Scaffold(body: Text('Экран')),
        );
    final overlay = find.descendant(of: find.byType(ThemeReveal), matching: find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_BeforePainter'));
    await tester.pumpWidget(app(ThemeMode.light));
    expect(overlay, findsNothing);
    await tester.tap(find.text('Экран'));
    await tester.pumpWidget(app(ThemeMode.dark));
    await tester.pump(const Duration(milliseconds: 100));
    expect(overlay, findsOneWidget);
    expect(Theme.of(tester.element(find.text('Экран'))).brightness, Brightness.dark);
    await tester.pumpAndSettle();
    expect(overlay, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('окно посередине возвращает ответ', (tester) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answer = await showAppDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(actions: [TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Да'))]),
          ),
          child: const Text('Спросить'),
        ),
      ),
    ));
    await tester.tap(find.text('Спросить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Да'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });

  test('жест значка начинается и кончается на своём месте', () {
    for (final m in NavMotion.values) {
      final end = m.at(1).storage;
      for (var i = 0; i < 16; i++) {
        expect(end[i], closeTo(Matrix4.identity().storage[i], 1e-6), reason: '$m');
      }
    }
  });

  test('дата в заголовке с большой буквы', () => expect(dayHeading(DateTime.utc(2026, 12, 15)), 'Вторник, 15 декабря'));
}
