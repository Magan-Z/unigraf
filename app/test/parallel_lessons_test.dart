// Два преподавателя одного предмета в одной паре (иностранный язык у математиков и физиков).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unigraf/domain/assessments.dart';
import 'package:unigraf/domain/models.dart';
import 'package:unigraf/domain/notification_plan.dart';
import 'package:unigraf/domain/schedule_resolver.dart';
import 'package:unigraf/domain/widget_snapshot.dart';

void main() {
  final index = ScheduleIndex.fromJson(jsonDecode(File('test/fixtures/index.json').readAsStringSync()) as Map<String, dynamic>);
  Map<String, dynamic> lesson(String teacher, String room, {int pair = 1}) => {
        'weekday': 1,
        'pair': pair,
        'week': 0,
        'subgroups': [1],
        'kind': 'practice',
        'subject': 'Иностранный язык',
        'teacher': teacher,
        'room': room,
        'tags': <String>[],
        'raw': 'Иностранный язык',
      };
  final schedule = GroupSchedule.fromJson({
    'schemaVersion': 1,
    'version': 'test',
    'group': {
      'id': 'ofo-m-26',
      'title': 'М-26',
      'form': 'ofo',
      'course': 1,
      'subgroups': [
        {'n': 1, 'label': 'Подгруппа 1'},
      ],
    },
    'lessons': [lesson('Токаева А.С.', '3-11'), lesson('Амирхажиев Н.У.', '4-07'), lesson('Токаева А.С.', '3-12', pair: 2)],
  });
  const profile = UserProfile(formCode: 'ofo', groupId: 'ofo-m-26', subgroup: 1);
  final monday = DateTime.utc(2026, 10, 5);

  test('в списке дня остаются обе карточки, а пар считается две', () {
    final lessons = resolve(monday, index, schedule, profile);
    expect(lessons, hasLength(3));
    expect(pairCount(lessons), 2);
  });

  test('где место на одну запись, кабинеты и преподаватели называются вместе', () {
    final merged = mergeParallel(resolve(monday, index, schedule, profile));
    expect([for (final l in merged) (l.pair, l.teacher, l.room)], [
      (1, 'Токаева А.С., Амирхажиев Н.У.', '3-11, 4-07'),
      (2, 'Токаева А.С.', '3-12'),
    ]);
  });

  test('напоминание одно и с обоими кабинетами', () {
    final plan = planNotifications(
      now: DateTime.utc(2026, 10, 5, 3),
      index: index,
      schedule: schedule,
      profile: profile,
      homework: const [],
      notifyBeforeMin: 10,
      eveningReminder: false,
    );
    final first = plan.first;
    expect(first.title, 'Иностранный язык → 3-11, 4-07');
    expect(first.body, 'Токаева А.С., Амирхажиев Н.У. · через 10 мин');
    expect(plan.map((n) => n.id).toSet(), hasLength(plan.length));
  });

  test('в списке для аттестации каждая дата один раз', () {
    final from = mergeParallel(resolve(monday, index, schedule, profile)).first;
    final ahead = sameLessonsAhead(from: from, index: index, schedule: schedule, profile: profile);
    final keys = [for (final l in ahead) (l.date, l.pair)];
    expect(keys, hasLength(4));
    expect(keys.toSet(), hasLength(4));
  });

  test('виджет получает одну строку на пару', () {
    final snapshot = buildWidgetSnapshot(now: DateTime.utc(2026, 10, 5, 3), index: index, schedule: schedule, profile: profile, homework: const []);
    final day = (snapshot['days'] as List).first as Map<String, dynamic>;
    expect([for (final l in day['lessons'] as List) (l as Map)['room']], ['3-11, 4-07', '3-12']);
  });
}
