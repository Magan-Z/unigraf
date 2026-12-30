// Полоса дней недели: Пн … Вс. Выбранный день отмечает плашка, которая едет за листанием дней; сегодняшний обведён,
// точка под числом — в этот день есть пары. Касание выбирает день, свайп по полосе листает неделю.

import 'package:flutter/material.dart';

import '../../core/formatting.dart';
import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import 'press_scale.dart';

class DayStrip extends StatefulWidget {
  const DayStrip({
    super.key,
    required this.selected,
    required this.today,
    required this.lessonCounts,
    required this.onSelect,
    required this.onShiftWeek,
    required this.position,
    required this.dayAt,
  });

  final DateTime selected;
  final DateTime today;

  /// Сколько пар в каждый из 7 дней недели (понедельник … воскресенье).
  final List<int> lessonCounts;
  final ValueChanged<DateTime> onSelect;

  /// −1 — предыдущая неделя, +1 — следующая.
  final ValueChanged<int> onShiftWeek;

  /// Где плашка: номер дня с дробной частью (пока день листают пальцем, она едет вместе с ним).
  final Animation<double> position;

  /// Номер дня по дате, в тех же единицах, что и [position].
  final double Function(DateTime day) dayAt;

  @override
  State<DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<DayStrip> {
  int _direction = 1; // куда ушла неделя: +1 вперёд, −1 назад
  double _dragged = 0; // сколько прошёл палец по полосе

  static DateTime _monday(DateTime day) => day.subtract(Duration(days: day.weekday - 1));

  @override
  void didUpdateWidget(DayStrip old) {
    super.didUpdateWidget(old);
    final was = _monday(old.selected), now = _monday(widget.selected);
    if (was != now) _direction = now.isAfter(was) ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) {
    final monday = _monday(widget.selected);
    final duration = Motion.of(context, const Duration(milliseconds: 320));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Неделю листает и быстрый взмах, и медленное движение, если палец прошёл заметное расстояние
      onHorizontalDragStart: (_) => _dragged = 0,
      onHorizontalDragUpdate: (details) => _dragged += details.primaryDelta ?? 0,
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        final side = v.abs() > 200 ? v : (_dragged.abs() > 72 ? _dragged : 0);
        if (side != 0) widget.onShiftWeek(side < 0 ? 1 : -1);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.md),
        // Новая неделя въезжает с той стороны, куда листаем, прежняя уходит в другую
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: kEaseOutExpo,
          switchOutCurve: Curves.easeOut,
          transitionBuilder: (child, animation) {
            final from = (child.key == ValueKey(monday) ? _direction : -_direction) * 0.18;
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(position: Tween(begin: Offset(from, 0), end: Offset.zero).animate(animation), child: child),
            );
          },
          child: _Week(key: ValueKey(monday), monday: monday, start: widget.dayAt(monday), strip: widget),
        ),
      ),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({super.key, required this.monday, required this.start, required this.strip});
  final DateTime monday;
  final double start;
  final DayStrip strip;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: _DayCell(
              day: monday.add(Duration(days: i)),
              index: start + i,
              position: strip.position,
              isSelected: monday.add(Duration(days: i)) == strip.selected,
              isToday: monday.add(Duration(days: i)) == strip.today,
              count: strip.lessonCounts[i],
              onTap: () => strip.onSelect(monday.add(Duration(days: i))),
            ),
          ),
      ]);
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.index,
    required this.position,
    required this.isSelected,
    required this.isToday,
    required this.count,
    required this.onTap,
  });
  final DateTime day;
  final double index;
  final Animation<double> position;
  final bool isSelected;
  final bool isToday;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSunday = day.weekday == DateTime.sunday;

    return Semantics(
      button: true,
      selected: isSelected,
      onTap: onTap,
      label: '${weekdayTitles[day.weekday]}, ${dateText(day)}${isToday ? ', сегодня' : ''}, '
          '${count == 0 ? 'пар нет' : '$count ${plural(count, 'пара', 'пары', 'пар')}'}',
      child: ExcludeSemantics(
        child: PressScale(
          scale: 0.92,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(Radii.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.xs),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(weekdayShort[day.weekday],
                    style: theme.textTheme.labelSmall?.copyWith(color: isSunday ? scheme.onSurfaceVariant.withValues(alpha: 0.7) : scheme.onSurfaceVariant)),
                const SizedBox(height: Gap.xs),
                _number(scheme, theme),
                const SizedBox(height: Gap.xs),
                // Точка: в этот день есть пары (не только цветом — ещё и в подписи для скринридера)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: count > 0 ? scheme.tertiary : Colors.transparent),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Число дня. Плашка общая на всю неделю, но каждая ячейка рисует только свой кусочек: сдвиг считается от [position].
  /// Под плашкой лежит вторая, светлая копия числа: оно меняет цвет ровно там, где плашка его накрыла.
  Widget _number(ColorScheme scheme, ThemeData theme) {
    Widget number(Color color) => Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: Text('${day.day}', maxLines: 1, softWrap: false, style: theme.textTheme.titleMedium?.copyWith(color: color))),
        );
    final plain = number(isToday ? scheme.primary : scheme.onSurface);
    final covered = ColoredBox(color: scheme.primary, child: number(scheme.onPrimary));
    return SizedBox(
      height: 42,
      child: AnimatedBuilder(
        animation: position,
        builder: (context, _) {
          final shift = position.value - index;
          return Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
            if (isToday)
              Center(
                child: Container(
                  width: _pillSize,
                  height: _pillSize,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(_pillRadius), border: Border.all(color: scheme.primary, width: 2)),
                ),
              ),
            if (shift != 0) plain,
            // Соседние кусочки плашки чуть заходят друг на друга, иначе на стыке ячеек виден шов
            if (shift.abs() < 1)
              Positioned(left: -_overlap, right: -_overlap, top: 0, bottom: 0, child: ClipRRect(clipper: _PillClipper(shift), child: covered)),
          ]);
        },
      ),
    );
  }
}

const _pillSize = 40.0;
const _pillRadius = Radii.md - 2;
const _overlap = 0.5;

/// Вырез по форме плашки, сдвинутой на [shift] ячеек от середины. За край ячейки она не выйдет: там кончается сама заливка.
class _PillClipper extends CustomClipper<RRect> {
  const _PillClipper(this.shift);
  final double shift;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
        Rect.fromCenter(center: size.center(Offset(shift * (size.width - 2 * _overlap), 0)), width: _pillSize, height: _pillSize),
        const Radius.circular(_pillRadius),
      );

  @override
  bool shouldReclip(_PillClipper old) => old.shift != shift;
}
