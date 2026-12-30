// Личные правки расписания: действия над парой (нажатие на пару) и список «Мои правки на этот день».
// Объявили небольшое изменение — аудитория другая, пару переставили, отменили — не нужно ждать нового
// файла расписания: можно поправить самому, на один день или на каждую неделю.
// Правки живут только на телефоне. Они учитываются в «Сегодня», «Неделе», виджетах и уведомлениях.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_state.dart';
import '../../core/formatting.dart';
import '../../domain/assessments.dart';
import '../../domain/group_shared.dart';
import '../../domain/models.dart';
import '../../domain/schedule_resolver.dart';
import '../../domain/overrides_text.dart';
import '../../domain/pair_suggestions.dart';
import '../../domain/search.dart' show teacherFullName;
import '../../domain/week_view.dart';
import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import '../../data/remote/shared_api.dart';
import '../../group_actions.dart';
import '../common/lesson_widgets.dart' show KindBadge;
import '../common/room_plate.dart';
import '../common/suggest_field.dart';
import 'announce_dialog.dart';
import '../homework/add_homework_sheet.dart';
import '../settings/subject_style_editor.dart';

/// Подсказки для окон «Изменить пару» и «Своя пара»: из расписания группы и (если уже загружено) всего института.
PairSuggestions _suggestionsFrom(ProviderContainer container) {
  final data = container.read(myScheduleProvider).value;
  if (data == null) return PairSuggestions.empty;
  return PairSuggestions.build(
    own: data.schedule,
    others: container.read(allGroupsProvider).value ?? const [],
    directory: data.index.teachers,
  );
}

/// Окно «Объявить аттестацию / зачёт / экзамен» для нажатой пары. [forGroup] — староста объявляет всей своей подгруппе.
Future<Override?> _askAnnounce(BuildContext context, ProviderContainer container, ResolvedLesson lesson, {required bool forGroup}) {
  final data = container.read(myScheduleProvider).value;
  final ahead = data == null
      ? const <ResolvedLesson>[]
      : sameLessonsAhead(from: lesson, index: data.index, schedule: data.schedule, profile: data.profile, overrides: data.overrides, forcedWeek: data.forcedWeek);
  final options = [lesson, ...ahead];
  // нажали на сегодняшнюю или прошедшую пару — объявление, скорее всего, про следующую; на будущую — про неё саму
  final initial = lesson.date.isAfter(container.read(todayProvider)) || ahead.isEmpty ? 0 : 1;
  String? hint;
  if (forGroup && data != null && data.schedule.subgroups.isNotEmpty) {
    final mine = [for (final s in data.schedule.subgroups) if (s.n == data.profile.subgroup) s.label];
    hint = 'Объявление увидит ${mine.isEmpty ? 'ваша подгруппа' : 'ваша подгруппа (${mine.first})'}. '
        'Чтобы объявить для всей группы, добавьте экзамен через «Добавить пару».';
  }
  return showDialog<Override>(
    context: context,
    builder: (_) => AnnounceDialog(lesson: lesson, options: options, initial: initial, forGroup: forGroup, groupHint: hint),
  );
}

/// Правки действуют на пару целиком (номер пары и предмет), поэтому, если её ведут двое, берём обоих:
/// иначе перенос оставил бы кабинет и преподавателя только нажатой карточки.
ResolvedLesson _withParallel(ProviderContainer container, ResolvedLesson tapped) {
  final data = container.read(myScheduleProvider).value;
  if (data == null) return tapped;
  final day = resolve(tapped.date, data.index, data.schedule, data.profile, overrides: data.overrides, forcedWeek: data.forcedWeek);
  return mergeParallel(day).where((l) => l.pair == tapped.pair && l.subject == tapped.subject && l.kind == tapped.kind).firstOrNull ?? tapped;
}

/// Нажатие на пару: что с ней можно сделать.
Future<void> showLessonActions(BuildContext context, ResolvedLesson tapped) {
  // Меню закрывается раньше, чем заканчивается действие, поэтому всё нужное берём заранее у внешнего контекста
  final container = ProviderScope.containerOf(context);
  final lesson = _withParallel(container, tapped);
  final repo = container.read(overridesRepositoryProvider);
  final overrides = container.read(overridesProvider).value ?? const <Override>[];
  final rulesForThisPair = [for (final o in overrides) if (o.appliesOn(lesson.date) && o.pair == lesson.pair) o];
  final hasRepeatingRule = rulesForThisPair.any((o) => o.repeatWeekly);
  // Полное ФИО преподавателя из справочника института (если там есть), иначе как в расписании
  final directory = container.read(indexProvider).value?.teachers ?? const <String>[];
  // «Токаева А.С., Амирхажиев Н.У.» оставляем как есть: по первой фамилии нашлось бы ФИО только одного
  final teacherName = lesson.teacher == null || lesson.teacher!.contains(',') ? lesson.teacher : teacherFullName(lesson.teacher!, directory);

  Future<void> save(List<Override> items) async {
    for (final o in items) {
      await repo.save(o);
    }
    container.invalidate(overridesProvider);
  }

  // Староста: те же действия, но для всей группы (уходят на сервер и видны всем)
  final isEditor = container.read(isGroupEditorProvider);
  // Преподаватель: пары приходят из расписания групп, личные правки в версии 1 не поддерживаются
  final isTeacher = container.read(isTeacherModeProvider);
  final schedule = container.read(myScheduleProvider).value?.schedule;
  final hasSubgroups = schedule != null && schedule.subgroups.length > 1;
  Future<void> saveForGroup(List<Override> items, {bool whole = true}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await GroupEditorActions(container).saveOverrides(items);
      messenger.showSnackBar(SnackBar(content: Text(whole || !hasSubgroups ? 'Сохранено для всей группы' : 'Сохранено для вашей подгруппы')));
    } on SharedApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> removeGroupEdits() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await GroupEditorActions(container).removeLessonEdits(lesson);
      messenger.showSnackBar(const SnackBar(content: Text('Правка старосты убрана')));
    } on SharedApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  return showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: kSheetMotion,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      void close() => Navigator.of(sheetContext).pop();
      final theme = Theme.of(sheetContext);
      final tone = container.read(subjectStylesProvider).tone(lesson.subject, theme.brightness);
      final plate = lesson.room == null ? null : RoomPlate(room: lesson.room!, tone: tone, size: 28);
      final largeText = MediaQuery.textScalerOf(sheetContext).scale(1) > 1.3; // табличка уходит под текст, как в карточке

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            // Шапка повторяет карточку, на которую нажали: предмет слева, табличка аудитории справа
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.md),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    KindBadge(lesson.kind, tone: tone),
                    const SizedBox(height: 2),
                    Text(lesson.subject, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text('${dayTitle(lesson.date)}, ${lesson.pair} пара', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    if (largeText && plate != null) Padding(padding: const EdgeInsets.only(top: Gap.sm), child: plate),
                  ]),
                ),
                if (!largeText && plate != null) ...[const SizedBox(width: Gap.md), plate],
              ]),
            ),
            if (teacherName != null)
              ListTile(
                leading: Icon(isTeacher ? Icons.groups_rounded : Icons.person_rounded),
                title: Text(teacherName),
                subtitle: Text(isTeacher ? 'Группы' : 'Преподаватель'),
              ),
            if (lesson.withGroups.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.groups_rounded),
                title: Text(lesson.kind == LessonKind.lecture ? 'Лекция вместе с группами' : 'Пара вместе с группами'),
                subtitle: Text(lesson.withGroups.join(', ')),
              ),
            ListTile(
              leading: Icon(isTeacher ? Icons.send_rounded : Icons.assignment_add),
              title: Text(isTeacher ? 'Отправить ДЗ студентам' : 'Добавить ДЗ'),
              onTap: () {
                close();
                showAddHomework(context, subject: lesson.subject);
              },
            ),
            ListTile(
              leading: const Icon(Icons.color_lens_rounded),
              title: const Text('Название и цвет'),
              subtitle: const Text('Своё короткое название и цвет предмета'),
              onTap: () {
                close();
                showSubjectStyleEditor(context, lesson.subject);
              },
            ),
            if (!isTeacher) ...[
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('Изменить'),
              subtitle: const Text('Другая аудитория, преподаватель или заметка'),
              onTap: () async {
                close();
                final suggestions = _suggestionsFrom(container);
                final changed = await showDialog<Override>(context: context, builder: (_) => _ReplaceDialog(lesson: lesson, suggestions: suggestions));
                if (changed != null) await save([changed]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_rounded),
              title: const Text('Перенести'),
              subtitle: const Text('На другую пару или в другой день'),
              onTap: () async {
                close();
                final move = await showDialog<_Move>(context: context, builder: (_) => _MoveDialog(lesson: lesson));
                if (move == null) return;
                // Если пара уже была изменена вами, сначала убираем эти правки (новое место получит её текущие данные)
                await repo.clearPair(lesson.date, lesson.pair);
                await save([
                  Override(
                    date: lesson.date,
                    pair: lesson.pair,
                    type: OverrideType.cancel,
                    repeatWeekly: move.repeat,
                    matchSubject: move.repeat ? lesson.subject : null,
                  ),
                  Override(
                    date: move.date,
                    pair: move.pair,
                    type: OverrideType.add,
                    subject: lesson.subject,
                    teacher: lesson.teacher,
                    room: lesson.room,
                    kind: lesson.kind,
                    note: 'перенесено',
                    repeatWeekly: move.repeat,
                  ),
                ]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.event_busy_rounded),
              title: const Text('Отменить пару'),
              subtitle: const Text('Только у вас, на этот день'),
              onTap: () async {
                close();
                await save([Override(date: lesson.date, pair: lesson.pair, type: OverrideType.cancel)]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat_rounded),
              title: const Text('Отменить каждую неделю'),
              subtitle: Text('С ${dateText(lesson.date)} и далее по каждому дню недели «${weekdayNames[lesson.date.weekday]}»'),
              onTap: () async {
                close();
                await save([
                  Override(date: lesson.date, pair: lesson.pair, type: OverrideType.cancel, repeatWeekly: true, matchSubject: lesson.subject),
                ]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.quiz_rounded),
              title: const Text('Отметить аттестацию или экзамен'),
              subtitle: const Text('Аттестация, зачёт, экзамен — только у вас'),
              onTap: () async {
                close();
                final announced = await _askAnnounce(context, container, lesson, forGroup: false);
                if (announced != null) await save([announced]);
              },
            ),
            if (lesson.isPersonal || rulesForThisPair.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.undo_rounded),
                title: const Text('Вернуть как было'),
                subtitle: hasRepeatingRule ? const Text('Правка действует каждую неделю — она будет убрана для всех недель') : null,
                onTap: () async {
                  close();
                  await repo.clearPair(lesson.date, lesson.pair);
                  for (final rule in rulesForThisPair.where((o) => o.repeatWeekly)) {
                    await repo.delete(rule.id!);
                  }
                  container.invalidate(overridesProvider);
                },
              ),
            if (isEditor)
              _EditorSection(
                lesson: lesson,
                container: container,
                hasSubgroups: hasSubgroups,
                close: close,
                save: saveForGroup,
                removeEdits: removeGroupEdits,
                dialogContext: context,
                suggestions: () => _suggestionsFrom(container),
              ),
            ],
            const SizedBox(height: Gap.sm),
          ]),
        ),
      );
    },
  );
}

/// Действия старосты над парой. Если в группе есть подгруппы, староста выбирает, кому они адресованы:
/// своей подгруппе (правка действует только на пары с этим названием) или всей группе (на любую пару в это время).
class _EditorSection extends StatefulWidget {
  const _EditorSection({
    required this.lesson,
    required this.container,
    required this.hasSubgroups,
    required this.close,
    required this.save,
    required this.removeEdits,
    required this.dialogContext,
    required this.suggestions,
  });

  final ResolvedLesson lesson;
  final ProviderContainer container;
  final bool hasSubgroups;
  final VoidCallback close;
  final Future<void> Function(List<Override> items, {bool whole}) save;
  final Future<void> Function() removeEdits;
  final BuildContext dialogContext;
  final PairSuggestions Function() suggestions;

  @override
  State<_EditorSection> createState() => _EditorSectionState();
}

class _EditorSectionState extends State<_EditorSection> {
  bool _whole = false;

  ResolvedLesson get lesson => widget.lesson;

  /// Правка для всей группы или для всех, если подгрупп нет.
  bool get _forAll => _whole || !widget.hasSubgroups;

  /// Правка «для подгруппы» действует только на пары с этим названием.
  Override _scoped(Override o) => _forAll ? o : o.withMatchSubject(o.matchSubject ?? lesson.subject);

  Future<void> _save(List<Override> items) => widget.save([for (final o in items) _scoped(o)], whole: _forAll);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = _forAll ? 'группы' : 'подгруппы';
    final who = _forAll ? 'у всей группы' : 'у вашей подгруппы';
    final dialogContext = widget.dialogContext;

    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Divider(),
      ListTile(
        dense: true,
        leading: Icon(Icons.groups_rounded, color: theme.colorScheme.primary),
        title: Text(widget.hasSubgroups ? 'Для других студентов (вы староста)' : 'Для всей группы (вы староста)',
            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
      ),
      if (widget.hasSubgroups)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Моя подгруппа', textAlign: TextAlign.center)),
              ButtonSegment(value: true, label: Text('Вся группа', textAlign: TextAlign.center)),
            ],
            selected: {_whole},
            onSelectionChanged: (v) => setState(() => _whole = v.first),
          ),
        ),
      ListTile(
        leading: const Icon(Icons.edit_rounded),
        title: Text('Изменить для $target'),
        subtitle: Text('Аудитория, преподаватель или заметка — $who'),
        onTap: () async {
          widget.close();
          final changed = await showDialog<Override>(context: dialogContext, builder: (_) => _ReplaceDialog(lesson: lesson, suggestions: widget.suggestions()));
          if (changed != null) await _save([changed]);
        },
      ),
      ListTile(
        leading: const Icon(Icons.quiz_rounded),
        title: const Text('Объявить аттестацию, зачёт или экзамен'),
        subtitle: Text(widget.hasSubgroups ? 'Для вашей подгруппы — у всех, кто в ней' : 'У всей группы'),
        onTap: () async {
          widget.close();
          final announced = await _askAnnounce(dialogContext, widget.container, lesson, forGroup: true);
          // название предмета в объявлении уже есть: оно и так относится к подгруппе, у которой этот предмет
          if (announced != null) await widget.save([announced], whole: !widget.hasSubgroups);
        },
      ),
      ListTile(
        leading: const Icon(Icons.drive_file_move_rounded),
        title: Text('Перенести для $target'),
        onTap: () async {
          widget.close();
          final move = await showDialog<_Move>(context: dialogContext, builder: (_) => _MoveDialog(lesson: lesson));
          if (move == null) return;
          await _save([
            Override(
              date: lesson.date,
              pair: lesson.pair,
              type: OverrideType.cancel,
              repeatWeekly: move.repeat,
              matchSubject: move.repeat ? lesson.subject : null,
              // метка связывает отмену с новым местом пары: «убрать правку» возвращает пару на прежнее место
              note: moveMark(move.date, move.pair),
            ),
            Override(
              date: move.date,
              pair: move.pair,
              type: OverrideType.add,
              subject: lesson.subject,
              teacher: lesson.teacher,
              room: lesson.room,
              kind: lesson.kind,
              note: movedNote,
              repeatWeekly: move.repeat,
            ),
          ]);
        },
      ),
      ListTile(
        leading: const Icon(Icons.event_busy_rounded),
        title: Text('Отменить пару для $target'),
        subtitle: Text('На этот день, $who'),
        onTap: () async {
          widget.close();
          await _save([Override(date: lesson.date, pair: lesson.pair, type: OverrideType.cancel)]);
        },
      ),
      ListTile(
        leading: const Icon(Icons.event_repeat_rounded),
        title: Text('Отменить для $target каждую неделю'),
        onTap: () async {
          widget.close();
          await _save([
            Override(date: lesson.date, pair: lesson.pair, type: OverrideType.cancel, repeatWeekly: true, matchSubject: lesson.subject),
          ]);
        },
      ),
      if (lesson.isGroup)
        ListTile(
          leading: const Icon(Icons.undo_rounded),
          title: const Text('Убрать правку старосты'),
          subtitle: const Text('Пара вернётся к расписанию — у всех, кого правка касалась'),
          onTap: () async {
            widget.close();
            await widget.removeEdits();
          },
        ),
    ]);
  }
}

/// «Мои правки на этот день»: список правок (чтобы вернуть отменённую пару) и добавление своей пары.
Future<void> showDayEdits(BuildContext context, DateTime day) {
  return showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: kSheetMotion,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _DayEditsSheet(day: day),
  );
}

class _DayEditsSheet extends ConsumerWidget {
  const _DayEditsSheet({required this.day});
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(overridesProvider).value ?? const [];
    final mine = [for (final o in all) if (o.appliesOn(day)) o];
    // Правки старосты для всей группы: видны всем, убрать их может староста
    final data = ref.watch(myScheduleProvider).value;
    final group = [for (final o in data?.overrides ?? const <Override>[]) if (o.fromGroup && o.appliesOn(day)) o];
    // В группе с подгруппами правки старосты делятся: для вашей подгруппы, для всей группы, для другой подгруппы
    final split = data != null && data.schedule.subgroups.length > 1;
    EditAudience audience(Override o) => split ? audienceOf(o, data.schedule, data.profile, all: group) : EditAudience.group;
    final forMine = [for (final o in group) if (audience(o) == EditAudience.mine) o];
    final forGroup = [for (final o in group) if (audience(o) == EditAudience.group) o];
    final forOther = [for (final o in group) if (audience(o) == EditAudience.other) o];
    final isEditor = ref.watch(isGroupEditorProvider);
    final repo = ref.read(overridesRepositoryProvider);
    final theme = Theme.of(context);

    Future<void> removeGroupEdit(Override o) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await GroupEditorActions.of(context).removeEdit(o.remoteId!);
      } on SharedApiException catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    Widget groupTile(Override o, String caption) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(describeOverride(o)),
          subtitle: Text(o.repeatWeekly ? '$caption · каждую неделю' : caption),
          trailing: isEditor
              ? IconButton(
                  tooltip: 'Убрать правку',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => removeGroupEdit(o),
                )
              : null,
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Мои правки · ${dayTitle(day)}', style: theme.textTheme.titleLarge),
          const SizedBox(height: Gap.sm),
          if (mine.isEmpty && group.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.md),
              child: Text(
                'На этот день правок нет. Изменить, перенести или отменить пару можно нажатием на неё.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          if (split && forMine.isNotEmpty) _EditsHeader('Для вашей подгруппы'),
          for (final o in forMine) groupTile(o, 'Правка старосты для вашей подгруппы'),
          if (split && forGroup.isNotEmpty) _EditsHeader('Для всей группы'),
          for (final o in forGroup) groupTile(o, 'Правка старосты для всей группы'),
          if (split && isEditor && forOther.isNotEmpty) _EditsHeader('Для другой подгруппы'),
          if (isEditor)
            for (final o in forOther) groupTile(o, 'Правка старосты для другой подгруппы — у вас в расписании её не видно'),
          if (split && mine.isNotEmpty && (forMine.isNotEmpty || forGroup.isNotEmpty || (isEditor && forOther.isNotEmpty))) _EditsHeader('Только мои'),
          for (final o in mine)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(describeOverride(o)),
              subtitle: o.repeatWeekly ? const Text('Действует каждую неделю — при удалении уберётся для всех недель') : null,
              trailing: IconButton(
                tooltip: 'Убрать правку',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  await repo.delete(o.id!);
                  ref.invalidate(overridesProvider);
                },
              ),
            ),
          const SizedBox(height: Gap.md),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.add_rounded),
            label: Text(isEditor ? 'Добавить пару' : 'Добавить свою пару'),
            onPressed: () async {
              final suggestions = _suggestionsFrom(ProviderScope.containerOf(context));
              final messenger = ScaffoldMessenger.of(context);
              final actions = GroupEditorActions.of(context);
              final added = await showDialog<_NewPair>(context: context, builder: (_) => _AddPairDialog(day: day, suggestions: suggestions, canShareWithGroup: isEditor));
              if (added == null) return;
              if (!added.forGroup) {
                await repo.save(added.override);
                ref.invalidate(overridesProvider);
                return;
              }
              try {
                await actions.saveOverrides([added.override]);
                messenger.showSnackBar(const SnackBar(content: Text('Сохранено для всей группы')));
              } on SharedApiException catch (e) {
                messenger.showSnackBar(SnackBar(content: Text(e.message)));
              }
            },
          ),
        ]),
      ),
    );
  }
}

/// Подпись блока в списке правок.
class _EditsHeader extends StatelessWidget {
  const _EditsHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Gap.md),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

/// Переключатель «Каждую неделю» с пояснением.
class _RepeatSwitch extends StatelessWidget {
  const _RepeatSwitch({required this.day, required this.value, required this.onChanged});
  final DateTime day;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Каждую неделю'),
      subtitle: Text('С ${dateText(day)} и далее по каждому дню недели «${weekdayNames[day.weekday]}», пока идёт семестр'),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _ReplaceDialog extends StatefulWidget {
  const _ReplaceDialog({required this.lesson, this.suggestions = PairSuggestions.empty});
  final ResolvedLesson lesson;
  final PairSuggestions suggestions;

  @override
  State<_ReplaceDialog> createState() => _ReplaceDialogState();
}

class _ReplaceDialogState extends State<_ReplaceDialog> {
  late final _room = TextEditingController(text: widget.lesson.room ?? '');
  late final _teacher = TextEditingController(text: widget.lesson.teacher ?? '');
  late final _note = TextEditingController(text: widget.lesson.isPersonal ? (widget.lesson.note ?? '') : '');
  bool _repeat = false;

  @override
  void dispose() {
    _room.dispose();
    _teacher.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    return AlertDialog(
      title: const Text('Изменить пару'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SuggestField(controller: _room, label: 'Аудитория', options: widget.suggestions.rooms),
          const SizedBox(height: Gap.md),
          SuggestField(controller: _teacher, label: 'Преподаватель', options: widget.suggestions.teachers),
          const SizedBox(height: Gap.md),
          TextField(controller: _note, decoration: const InputDecoration(labelText: 'Заметка (например, «объявили в чате»)')),
          const SizedBox(height: Gap.sm),
          _RepeatSwitch(day: l.date, value: _repeat, onChanged: (v) => setState(() => _repeat = v)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            Override(
              date: l.date,
              pair: l.pair,
              type: OverrideType.replace,
              // Сохраняем только то, что действительно изменено
              room: _room.text.trim() == (l.room ?? '') ? null : blankToNull(_room.text),
              teacher: _teacher.text.trim() == (l.teacher ?? '') ? null : blankToNull(_teacher.text),
              note: blankToNull(_note.text),
              repeatWeekly: _repeat,
              matchSubject: _repeat ? l.subject : null,
            ),
          ),
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

/// Куда перенести пару.
class _Move {
  const _Move({required this.date, required this.pair, required this.repeat});
  final DateTime date;
  final int pair;
  final bool repeat;
}

class _MoveDialog extends StatefulWidget {
  const _MoveDialog({required this.lesson});
  final ResolvedLesson lesson;

  @override
  State<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<_MoveDialog> {
  late DateTime _date = widget.lesson.date;
  late int _pair = widget.lesson.pair;
  bool _repeat = false;

  bool get _unchanged => _date == widget.lesson.date && _pair == widget.lesson.pair;

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Перенести пару'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.subject, style: theme.textTheme.titleSmall),
          Text('Сейчас: ${dayTitle(l.date)}, ${l.pair} пара', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: Gap.lg),
          Text('Куда', style: theme.textTheme.labelLarge),
          const SizedBox(height: Gap.sm),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_rounded),
            label: Text(dayTitle(_date)),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: l.date.subtract(const Duration(days: 60)),
                lastDate: l.date.add(const Duration(days: 180)),
              );
              if (picked != null) setState(() => _date = DateTime.utc(picked.year, picked.month, picked.day));
            },
          ),
          const SizedBox(height: Gap.md),
          Wrap(spacing: Gap.sm, children: [
            for (var p = 1; p <= 5; p++) ChoiceChip(label: Text('$p пара'), selected: _pair == p, onSelected: (_) => setState(() => _pair = p)),
          ]),
          const SizedBox(height: Gap.sm),
          _RepeatSwitch(day: _date, value: _repeat, onChanged: (v) => setState(() => _repeat = v)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(
          onPressed: _unchanged ? null : () => Navigator.pop(context, _Move(date: _date, pair: _pair, repeat: _repeat)),
          child: const Text('Перенести'),
        ),
      ],
    );
  }
}

/// Новая пара из окна «Своя пара»: сама правка и кому она видна.
class _NewPair {
  const _NewPair(this.override, {required this.forGroup});
  final Override override;
  final bool forGroup;
}

class _AddPairDialog extends StatefulWidget {
  const _AddPairDialog({required this.day, this.suggestions = PairSuggestions.empty, this.canShareWithGroup = false});
  final DateTime day;
  final PairSuggestions suggestions;

  /// Староста может добавить пару всей группе.
  final bool canShareWithGroup;

  @override
  State<_AddPairDialog> createState() => _AddPairDialogState();
}

class _AddPairDialogState extends State<_AddPairDialog> {
  final _subject = TextEditingController();
  final _room = TextEditingController();
  final _teacher = TextEditingController();
  final _note = TextEditingController();
  int _pair = 1;
  LessonKind _kind = LessonKind.practice;
  bool _repeat = false;
  late bool _forGroup = widget.canShareWithGroup;

  @override
  void dispose() {
    _subject.dispose();
    _room.dispose();
    _teacher.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Один раз в неделю повторять экзамен или аттестацию незачем
    final canRepeat = !_kind.isAssessment;
    return AlertDialog(
      title: Text(widget.canShareWithGroup ? 'Новая пара' : 'Своя пара'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Номер пары'),
          const SizedBox(height: Gap.sm),
          Wrap(spacing: Gap.sm, children: [
            for (var p = 1; p <= 5; p++) ChoiceChip(label: Text('$p'), selected: _pair == p, onSelected: (_) => setState(() => _pair = p)),
          ]),
          const SizedBox(height: Gap.md),
          Wrap(spacing: Gap.sm, runSpacing: Gap.xs, children: [
            for (final k in [LessonKind.lecture, LessonKind.practice, ...announceKinds])
              ChoiceChip(label: Text(k.title), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
          ]),
          const SizedBox(height: Gap.md),
          SuggestField(controller: _subject, label: 'Название', options: widget.suggestions.subjects, onChanged: () => setState(() {})),
          const SizedBox(height: Gap.md),
          SuggestField(controller: _room, label: 'Аудитория', options: widget.suggestions.rooms),
          const SizedBox(height: Gap.md),
          SuggestField(controller: _teacher, label: 'Преподаватель', options: widget.suggestions.teachers),
          const SizedBox(height: Gap.md),
          TextField(controller: _note, decoration: const InputDecoration(labelText: 'Заметка')),
          if (canRepeat) ...[
            const SizedBox(height: Gap.sm),
            _RepeatSwitch(day: widget.day, value: _repeat, onChanged: (v) => setState(() => _repeat = v)),
          ],
          if (widget.canShareWithGroup)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Для всей группы'),
              subtitle: Text(_forGroup ? 'Увидят все студенты группы, обе подгруппы' : 'Только у вас на телефоне'),
              value: _forGroup,
              onChanged: (v) => setState(() => _forGroup = v),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(
          onPressed: _subject.text.trim().isEmpty
              ? null
              : () => Navigator.pop(
                    context,
                    _NewPair(
                      Override(
                        date: widget.day,
                        pair: _pair,
                        type: OverrideType.add,
                        subject: _subject.text.trim(),
                        room: blankToNull(_room.text),
                        teacher: blankToNull(_teacher.text),
                        note: blankToNull(_note.text),
                        kind: _kind,
                        repeatWeekly: canRepeat && _repeat,
                      ),
                      forGroup: widget.canShareWithGroup && _forGroup,
                    ),
                  ),
          child: const Text('Добавить'),
        ),
      ],
    );
  }
}
