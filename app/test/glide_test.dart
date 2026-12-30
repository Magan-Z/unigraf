// Карточка на новом месте: сначала видна там, где была, потом доезжает и встаёт точно. Без анимаций — сразу на месте.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/features/common/glide.dart';

void main() {
  Widget list(List<String> order, {bool still = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(children: [for (final id in order) Glide(key: ValueKey(id), child: Semantics(container: true, child: SizedBox(height: 100, child: Text(id))))]),
        ),
      );
  double top(WidgetTester tester, String id) => tester.getTopLeft(find.text(id)).dy;

  testWidgets('карточки меняются местами плавно', (tester) async {
    await tester.pumpWidget(list(['а', 'б']));
    expect(top(tester, 'б'), 100);
    await tester.pumpWidget(list(['б', 'а']));
    expect(top(tester, 'б'), 100); // ещё на старом месте: прыжка нет
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 80));
    expect(top(tester, 'б'), inExclusiveRange(0, 100));
    await tester.pumpAndSettle();
    expect(top(tester, 'б'), 0);
    expect(top(tester, 'а'), 100);
  });

  testWidgets('анимации выключены: карточка сразу на новом месте', (tester) async {
    await tester.pumpWidget(list(['а', 'б'], still: true));
    await tester.pumpWidget(list(['б', 'а'], still: true));
    expect(top(tester, 'б'), 0);
  });

  testWidgets('нажатие достаётся той карточке, которая видна под пальцем, пока она едет', (tester) async {
    final taps = <String>[];
    Widget screen(List<String> order) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: Column(children: [
              for (final id in order)
                Glide(key: ValueKey(id), child: GestureDetector(onTap: () => taps.add(id), child: Container(height: 100, color: const Color(0xFFFFFFFF), child: Text(id)))),
            ]),
          ),
        );
    await tester.pumpWidget(screen(['а', 'б']));
    await tester.pumpWidget(screen(['б', 'а']));
    await tester.tapAt(const Offset(400, 50)); // здесь ещё нарисована «а»
    expect(taps, ['а']);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(400, 50));
    expect(taps, ['а', 'б']);
  });

  testWidgets('скринридер узнаёт новое место карточки', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(list(['а', 'б']));
    await tester.pumpWidget(list(['б', 'а']));
    await tester.pumpAndSettle();
    Offset place(String id) {
      var at = Offset.zero;
      SemanticsNode? n = tester.getSemantics(find.text(id));
      while (n != null) {
        if (n.transform != null) at = MatrixUtils.transformPoint(n.transform!, at);
        n = n.parent;
      }
      return at;
    }
    expect(place('а').dy, greaterThan(place('б').dy));
    semantics.dispose();
  });
}
