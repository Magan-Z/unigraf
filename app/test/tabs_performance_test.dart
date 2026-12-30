// Плавность: скрытые вкладки спят, время обновляется по минутам. Если это сломать, экраны снова начнут работать впустую.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/app_state.dart';
import 'package:unigraf/core/clock.dart';

class _FakeClock implements Clock {
  _FakeClock(this.read);
  final DateTime Function() read;
  @override
  DateTime now() => read();
}

void main() {
  test('время приходит в начале каждой минуты, а без слушателей таймер стоит', () {
    fakeAsync((async) {
      final start = DateTime.utc(2026, 10, 27, 7, 0, 40);
      final container = ProviderContainer(overrides: [clockProvider.overrideWithValue(_FakeClock(() => start.add(async.elapsed)))]);
      final got = <DateTime>[];
      final sub = container.listen(nowProvider, (_, v) {
        if (v.value != null) got.add(v.value!);
      }, fireImmediately: true);
      async.flushMicrotasks();
      expect(got.map((t) => t.minute), [0]);
      async.elapse(const Duration(seconds: 19));
      expect(got.length, 1);
      async.elapse(const Duration(seconds: 2)); // 07:01:01
      expect(got.last.minute, 1);
      async.elapse(const Duration(minutes: 3));
      expect(got.map((t) => t.minute), [0, 1, 2, 3, 4]);

      sub.pause(); // вкладку закрыли
      async.elapse(const Duration(hours: 2));
      expect(got.length, 5);
      expect(async.pendingTimers, isEmpty);
      sub.resume(); // вернулись: сразу свежее время, одно обновление, а не 120
      async.flushMicrotasks();
      expect(got.length, 6);
      expect((got.last.hour, got.last.minute), (9, 4));
      container.dispose();
    });
  });
}
