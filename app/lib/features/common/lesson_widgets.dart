// Карточка пары: название, тип, преподаватель и «табличка» с аудиторией. Цвета — по предмету.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_state.dart';
import '../../core/bells.dart';
import '../../core/formatting.dart';
import '../../domain/assessments.dart';
import '../../domain/lesson_homework.dart';
import '../../domain/models.dart';
import '../../theme/next_design.dart';
import '../../theme/subject_palette.dart';
import '../../theme/tokens.dart';
import 'app_sheet.dart';
import 'homework_badge.dart';
import 'press_scale.dart';
import 'room_plate.dart';
import 'surface_card.dart';
import 'word_fit_text.dart';

/// Тип занятия («Лекция» / «Практика») цветом предмета. Смысл несёт слово, а не цвет.
class KindBadge extends StatelessWidget {
  const KindBadge(this.kind, {super.key, this.tone});
  final LessonKind kind;
  final SubjectTone? tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Аттестация, зачёт и экзамен заметны сразу: яркая метка с значком, цвет предмета не нужен
    if (kind.isAssessment) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: 3),
        decoration: BoxDecoration(color: scheme.error, borderRadius: BorderRadius.circular(Radii.sm - 4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.quiz_rounded, size: 15, color: scheme.onError),
          const SizedBox(width: Gap.xs),
          Flexible(child: Text(kind.title, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onError, fontWeight: FontWeight.w700))),
        ]),
      );
    }
    return Text(
      kind.title,
      style: theme.textTheme.labelMedium?.copyWith(fontSize: 13, color: tone?.strong ?? scheme.onSurfaceVariant, fontWeight: FontWeight.w700, letterSpacing: 0),
    );
  }
}

/// Поля внутри карточки пары.
const double _pad = Gap.lg;

/// Что с парой прямо сейчас: идёт (с полоской и отсчётом) или она ближайшая.
class LessonMoment {
  const LessonMoment({required this.isCurrent, required this.status, this.progress = 0});
  final bool isCurrent;

  /// «до конца 39 мин» или «через 25 минут».
  final String status;
  final double progress;
}

/// Карточка пары для «Сегодня» и «Поиска». [timeLabel] — время первой строкой, [moment] — отметка «Идёт сейчас» или «Дальше».
class LessonTile extends ConsumerWidget {
  const LessonTile({
    super.key,
    required this.subject,
    required this.kind,
    this.timeLabel,
    this.teacher,
    this.room,
    this.moment,
    this.dimmed = false,
    this.note,
    this.homework = LessonHomework.none,
    this.onHomework,
    this.footer,
    this.withGroups = const [],
    this.onLongPress,
    this.onTap,
  });

  final String? timeLabel;
  final String subject;
  final LessonKind kind;
  final String? teacher;
  final String? room;
  final LessonMoment? moment;
  final bool dimmed;
  final String? note;
  /// ДЗ к этой паре (из трёх источников): на карточке рисуется значок-закладка.
  final LessonHomework homework;

  /// Нажатие на значок ДЗ (откроется окно со списком заданий).
  final VoidCallback? onHomework;
  final String? footer; // дополнительная строка внизу (например, список групп в поиске)
  final List<String> withGroups; // группы, с которыми объединена лекция (на карточке — значок с числом)
  final VoidCallback? onLongPress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Свои название и цвет предмета (если пользователь их задал в настройках)
    final styles = ref.watch(subjectStylesProvider);
    final tone = styles.tone(subject, theme.brightness);
    final current = moment?.isCurrent ?? false;
    final variant = scheme.onSurfaceVariant;

    final time = Wrap(spacing: Gap.sm, runSpacing: Gap.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (timeLabel != null)
        Text(timeLabel!, style: theme.textTheme.titleSmall?.copyWith(color: current ? scheme.onSurface : variant, letterSpacing: 0)),
      if (moment != null) FittedBox(fit: BoxFit.scaleDown, child: _MomentPill(isCurrent: current)),
    ]);
    final about = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      WordFitText(styles.name(subject), style: (current ? theme.textTheme.titleLarge : theme.textTheme.titleMedium)?.copyWith(color: scheme.onSurface)),
      const SizedBox(height: 5),
      Wrap(spacing: 6, runSpacing: Gap.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
        KindBadge(kind, tone: tone),
        if (teacher != null) Text(teacher!, style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5, color: scheme.onSurface)),
        if (withGroups.isNotEmpty)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.groups_rounded, size: 16, color: variant),
            const SizedBox(width: 2),
            Text('+${withGroups.length}', style: theme.textTheme.labelMedium?.copyWith(color: variant)),
          ]),
      ]),
    ]);

    final body = LayoutBuilder(builder: (context, box) {
      final plate = room == null
          ? null
          : ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.45),
              child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: RoomPlate(room: room!, tone: tone, size: current ? 28 : 24, pop: note != null)),
            );
      // Место под значок ДЗ в правом верхнем углу карточки
      final badge = homework.isEmpty ? 0.0 : HomeworkBadge.reserved - _pad;
      // При крупном шрифте или в узкой карточке табличка уходит под текст, а не сжимает его
      if (MediaQuery.textScalerOf(context).scale(1) > 1.3 || box.maxWidth < 210) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: badge > 0 ? HomeworkBadge.size : 0),
            child: Padding(padding: EdgeInsets.only(right: badge), child: time),
          ),
          const SizedBox(height: 6),
          about,
          if (plate != null) Padding(padding: const EdgeInsets.only(top: Gap.sm), child: plate),
        ]);
      }
      return Row(crossAxisAlignment: homework.isEmpty ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: plate == null ? badge : 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [time, const SizedBox(height: 6), about]),
          ),
        ),
        if (plate != null) ...[
          const SizedBox(width: Gap.md),
          Padding(padding: EdgeInsets.only(top: homework.isEmpty ? 0 : HomeworkBadge.size + 2), child: plate),
        ],
      ]);
    });

    final card = SurfaceCard(
      lifted: current,
      tint: current ? tone.accent : null,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(_pad, 13, _pad, 13),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            body,
            if (moment != null) _MomentLine(moment: moment!, tone: tone),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: Gap.sm),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.edit_note_rounded, size: 16, color: tone.strong),
                  const SizedBox(width: Gap.xs),
                  Flexible(child: Text(note!, style: theme.textTheme.bodySmall?.copyWith(color: tone.strong))),
                ]),
              ),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.only(top: Gap.sm),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.groups_rounded, size: 16, color: variant),
                  const SizedBox(width: Gap.xs),
                  Flexible(child: Text(footer!, style: theme.textTheme.bodySmall?.copyWith(color: variant))),
                ]),
              ),
          ]),
        ),
      ),
    );

    final tile = Semantics(
      container: true,
      label: joinSentences(
        '${moment == null ? '' : moment!.isCurrent ? 'Сейчас: ' : 'Дальше: '}${timeLabel != null ? '$timeLabel, ' : ''}$subject, ${kind.title}'
        '${room != null ? ', аудитория $room' : ''}${teacher != null ? ', $teacher' : ''}',
        [
          ?moment?.status,
          if (withGroups.isNotEmpty) 'Вместе с группами: ${withGroups.join(', ')}',
          if (!homework.isEmpty) homework.allDone ? 'Домашнее задание выполнено' : 'Есть домашнее задание: ${homework.open}',
          ?note,
          ?footer,
        ],
      ),
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressHint: onLongPress == null ? null : 'Действия с парой',
      child: ExcludeSemantics(
        // Прошедшая пара приглушается цветом фона поверх карточки: на вид как Opacity 0.55, но без отдельного слоя
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.base),
          foregroundDecoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: dimmed ? 0.3 : 0),
            borderRadius: BorderRadius.circular(Radii.lg + 2),
          ),
          child: PressScale(child: note != null ? _AttentionGlow(color: scheme.tertiary, radius: Radii.lg + 2, child: card) : card),
        ),
      ),
    );

    // Значок ДЗ лежит поверх карточки отдельным слоем (не внутри неё): у него своё нажатие и своя подпись для читалки,
    // а в веб-версии с включённой доступностью нажатие не уходит в саму карточку.
    if (homework.isEmpty || onHomework == null) return onTap == null ? tile : MorphSource(child: tile);
    final stack = Stack(fit: StackFit.passthrough, children: [
      tile,
      Positioned(
        top: HomeworkBadge.top,
        right: HomeworkBadge.right,
        child: HomeworkBadge(homework: homework, onPressed: onHomework!),
      ),
    ]);
    return MorphSource(child: stack);
  }
}

/// «Идёт сейчас» / «Дальше».
class _MomentPill extends StatelessWidget {
  const _MomentPill({required this.isCurrent});
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (bg, fg) = isCurrent ? (scheme.tertiaryContainer, scheme.onTertiaryContainer) : (scheme.primaryContainer, scheme.onPrimaryContainer);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (isCurrent) ...[
          Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.tertiary)),
          const SizedBox(width: 6),
        ],
        Text(isCurrent ? 'Идёт сейчас' : 'Дальше', style: theme.textTheme.labelMedium?.copyWith(color: fg, letterSpacing: 0)),
      ]),
    );
  }
}

/// Низ карточки: у идущей пары полоска и «до конца 39 мин», у ближайшей только «через 25 минут».
class _MomentLine extends StatelessWidget {
  const _MomentLine({required this.moment, required this.tone});
  final LessonMoment moment;
  final SubjectTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: Gap.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (moment.isCurrent) ...[
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: moment.progress),
            duration: Motion.of(context, const Duration(milliseconds: 700)),
            curve: kEaseOutExpo,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 6,
              borderRadius: BorderRadius.circular(999),
              color: tone.accent,
              backgroundColor: tone.accent.withValues(alpha: 0.16),
            ),
          ),
          const SizedBox(height: 7),
        ],
        // Минута сменилась: прежняя подпись уходит вверх, новая поднимается снизу
        ClipRect(
          child: AnimatedSwitcher(
            duration: Motion.of(context, const Duration(milliseconds: 280)),
            switchInCurve: kEaseOutExpo,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(begin: Offset(0, child.key == ValueKey(moment.status) ? 0.6 : -0.6), end: Offset.zero).animate(animation),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
            child: Text(moment.status, key: ValueKey(moment.status), style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        ),
      ]),
    );
  }
}

/// Подпись под парой: заметка из правки или «изменено вами» / «изменено старостой в 14:20».
/// Время показывается по Москве; если правка сделана не сегодня — с датой («9 октября в 14:20»).
String? lessonNote(ResolvedLesson l, DateTime now) {
  final note = visibleNote(l.kind, l.note);
  if (note != null) return note;
  if (l.isPersonal) return 'изменено вами';
  if (!l.isGroup) return null;
  final at = l.groupChangedAt;
  if (at == null) return 'изменено старостой';
  final sameDay = moscowToday(at) == moscowToday(now);
  return 'изменено старостой ${sameDay ? '' : '${dateText(moscowToday(at))} '}в ${moscowTimeText(at)}';
}

/// Изменённая пара (староста или вы) при появлении на секунду «вспыхивает» янтарным и затихает:
/// взгляд сам находит, что в расписании не как обычно. Дальше остаётся только подпись «изменено…».
class _AttentionGlow extends StatelessWidget {
  const _AttentionGlow({required this.color, required this.radius, required this.child});
  final Color color;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, const Duration(milliseconds: 1600));
    if (duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: duration,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, v, child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          // тень со смещением и размытием (не «ореол»): светится снизу, как подсвеченная плитка
          boxShadow: v < 0.01 ? null : [BoxShadow(color: color.withValues(alpha: 0.55 * v), blurRadius: 22 * v, offset: Offset(0, 6 * v), spreadRadius: 1.5 * v)],
        ),
        child: child,
      ),
    );
  }
}
