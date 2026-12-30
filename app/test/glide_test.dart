// Карточка на новом месте: сначала видна там, где была, потом доезжает и встаёт точно. Без анимаций — сразу на месте.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/features/common/glide.dart';

void main() {
  Widget list(List<String> order, {bool still = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(children: [for (final id in order) Glide(key: ValueKey(id), child: SizedBox(height: 100, child: Text(id)))]),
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
}
