// Детали меню пары: шапка, крупные быстрые действия и карточки со строками.

import 'package:flutter/material.dart';

import '../../core/bells.dart';
import '../../core/formatting.dart';
import '../../domain/models.dart';
import '../../theme/subject_palette.dart';
import '../../theme/tokens.dart';
import '../common/lesson_widgets.dart' show KindBadge;
import '../common/press_scale.dart';
import '../common/room_plate.dart';
import '../common/surface_card.dart';
import '../common/tint_badge.dart';

bool _large(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) > 1.3;

/// Шапка повторяет карточку, на которую нажали: предмет слева, табличка аудитории справа, только крупнее.
class LessonMenuHeader extends StatelessWidget {
  const LessonMenuHeader({super.key, required this.lesson, required this.name, required this.tone});
  final ResolvedLesson lesson;
  final String name;
  final SubjectTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = _large(context); // табличка уходит под текст, как в карточке
    final plate = lesson.room == null ? null : RoomPlate(room: lesson.room!, tone: tone, size: 32);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.xl, Gap.xs, Gap.xl, Gap.lg),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            KindBadge(lesson.kind, tone: tone),
            const SizedBox(height: Gap.xs),
            Text(name, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gap.xs),
            Text(
              '${dayHeading(lesson.date)}\n${lesson.pair} пара · ${moscowTimeText(lesson.startAt)}–${moscowTimeText(lesson.endAt)}',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            if (large && plate != null) Padding(padding: const EdgeInsets.only(top: Gap.md), child: plate),
          ]),
        ),
        if (!large && plate != null) ...[const SizedBox(width: Gap.md), plate],
      ]),
    );
  }
}

class QuickAction {
  const QuickAction(this.icon, this.title, this.onTap);
  final IconData icon;
  final String title;
  final VoidCallback onTap;
}

/// Самые частые действия: крупные плитки в ряд, при крупном шрифте — друг под другом.
class QuickActions extends StatelessWidget {
  const QuickActions({super.key, required this.actions, required this.tone});
  final List<QuickAction> actions;
  final SubjectTone tone;

  @override
  Widget build(BuildContext context) {
    final column = _large(context);
    final label = Theme.of(context).textTheme.labelLarge;
    Widget tile(QuickAction a) => PressScale(
          scale: 0.96,
          child: SurfaceCard(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: a.onTap,
                child: column
                    ? Padding(
                        padding: const EdgeInsets.all(Gap.md),
                        child: Row(children: [
                          TintBadge(a.icon, tone: tone),
                          const SizedBox(width: Gap.md),
                          Expanded(child: Text(a.title, style: label)),
                        ]),
                      )
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(Gap.xs, 14, Gap.xs, Gap.md),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          TintBadge(a.icon, tone: tone, size: 44),
                          const SizedBox(height: Gap.sm),
                          Text(a.title, textAlign: TextAlign.center, maxLines: 2, style: label?.copyWith(fontSize: 13.5)),
                        ]),
                      ),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.md),
      child: column
          ? Column(children: [for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: Gap.sm), child: tile(a))])
          : IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, a) in actions.indexed) ...[if (i > 0) const SizedBox(width: Gap.sm), Expanded(child: tile(a))],
              ]),
            ),
    );
  }
}

/// Карточка со строками действий; между строками тонкая линия.
class ActionCard extends StatelessWidget {
  const ActionCard({super.key, required this.children, this.header});
  final List<Widget> children;
  final Widget? header;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.md),
        child: SurfaceCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ?header,
            for (final (i, child) in children.indexed) ...[
              if (i > 0) Divider(indent: Gap.lg + 36 + Gap.md, endIndent: Gap.lg, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55)),
              child,
            ],
          ]),
        ),
      );
}

/// Строка: цветная плашка со значком, название и пояснение. Без [onTap] — просто сведения (преподаватель, группы).
class ActionRow extends StatelessWidget {
  const ActionRow({super.key, required this.icon, required this.hue, required this.title, this.subtitle, this.onTap});
  final IconData icon;

  /// Цвет плашки, см. [Hue].
  final int hue;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: 1),
        horizontalTitleGap: Gap.md,
        minLeadingWidth: 36,
        leading: TintBadge.hue(icon, hue, Theme.of(context).brightness, size: 36),
        title: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15.5)),
        subtitle: subtitle == null ? null : Text(subtitle!, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        onTap: onTap,
      );
}
