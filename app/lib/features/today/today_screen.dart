// Главный экран «Сегодня»: дата и неделя, полоса дней и карточки пар на тонкой дорожке времени. Идущая пара показана
// один раз, в своей карточке: с отметкой «Идёт сейчас», полоской и отсчётом.
// Дни листаются свайпом, полосой сверху или кнопками ‹ ›. В воскресенье и после последней пары
// открывается ближайший учебный день. Потянуть вниз — проверить обновления расписания.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/app_sheet.dart';
import '../../app_state.dart';
import '../../core/bells.dart';
import '../../core/formatting.dart';
import '../../domain/diff_summary.dart';
import '../../domain/homework.dart';
import '../../domain/lesson_homework.dart';
import '../../domain/models.dart';
import '../../domain/schedule_resolver.dart';
import '../../domain/week_view.dart';
import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import '../common/skeleton.dart';
import '../common/day_strip.dart';
import '../common/empty_state.dart';
import '../common/illustrations.dart';
import '../common/lesson_widgets.dart';
import '../common/reveal.dart';
import '../common/time_rail.dart';
import '../common/widget_promo.dart';
import '../homework/lesson_homework_sheet.dart';
import '../overrides/day_edits.dart';

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> with SingleTickerProviderStateMixin {
  static const _firstPage = 5000; // листаем и назад, и вперёд от «середины»
  final _controller = PageController(initialPage: _firstPage);
  DateTime? _baseDay; // день, который соответствует странице _firstPage
  int _page = _firstPage;

  /// Соседние дни строятся заранее, чтобы при листании страница уже была готова. Включается чуть позже запуска:
  /// первый экран должен появиться как можно раньше.
  bool _neighbours = false;
  Timer? _neighboursTimer;

  /// Где плашка на полосе дней (номер страницы с дробной частью). Листаете пальцем — едет вместе с днём,
  /// нажали на день — едет к нему пружиной.
  late final AnimationController _pill = AnimationController.unbounded(vsync: this, value: _firstPage.toDouble());
  int _flight = 0; // номер текущего перелёта к дню по нажатию; 0 — никуда не летим
  int _flights = 0;

  /// Далёкий день показываем соседней страницей: на время перелёта рядом с ним стоит копия текущего дня,
  /// поэтому дни между ними не мелькают и не строятся зря.
  (int, int)? _standIn; // (страница, чей день на ней показать)

  /// При первом показе сегодняшний день открывается на текущей паре, если она не поместилась на экран.
  bool _focusPending = true;
  bool _takeFocus() {
    final first = _focusPending;
    _focusPending = false;
    return first;
  }

  /// Уже построенные страницы дней: при листании меняется только шапка, а сами дни заново не собираются.
  final Map<int, Widget> _pages = {};
  (DateTime, DateTime, MySchedule)? _pagesFor;

  Widget _pageAt(int page, DateTime today, DateTime now, MySchedule data) {
    final key = (today, now, data);
    if (_pagesFor != key || _pages.length > 12) _pages.clear();
    _pagesFor = key;
    final shown = _standIn?.$1 == page ? _standIn!.$2 : page;
    return _pages[shown] ??= _DayPage(day: _dayFor(shown), today: today, now: now, data: data, takeFocus: _takeFocus);
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_followPage);
    _neighboursTimer = Timer(const Duration(milliseconds: 900), () => setState(() => _neighbours = true));
  }

  @override
  void dispose() {
    _neighboursTimer?.cancel();
    _controller.dispose();
    _pill.dispose();
    super.dispose();
  }

  DateTime _dayFor(int page) => _baseDay!.add(Duration(days: page - _firstPage));

  void _followPage() {
    if (_flight == 0 && _controller.position.haveDimensions) _pill.value = _controller.page!;
  }

  void _goTo(DateTime day) => _flyTo(_firstPage + day.difference(_baseDay!).inDays);

  Future<void> _flyTo(int target) async {
    if (target == _page || !_controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) return _controller.jumpToPage(target);
    final flight = _flight = ++_flights;
    springTo(_pill, target.toDouble());
    final from = _page;
    setState(() {
      _standIn = null; // перелёт поверх перелёта: прежняя копия дня больше не нужна
      if ((target - from).abs() > 1) {
        final near = target > from ? target - 1 : target + 1;
        _standIn = (near, from);
        _page = target;
        _controller.jumpToPage(near);
      }
      _page = target;
    });
    await _controller.animateToPage(target, duration: const Duration(milliseconds: 420), curve: kEaseOutExpo);
    if (!mounted || flight != _flight) return;
    // Перелёт могли остановить пальцем: день и плашка — там, где остановились
    final page = _controller.hasClients ? _controller.page! : target.toDouble();
    if (page != target) springTo(_pill, page);
    setState(() {
      _flight = 0;
      _standIn = null;
      _page = page.round();
    });
  }

  @override
  Widget build(BuildContext context) {
    final my = ref.watch(myScheduleProvider);
    ref.watch(requestedDayProvider); // перестроиться, когда пришёл запрос на день
    return my.when(
      skipLoadingOnReload: true, // пришло обновление: день остаётся на экране, а не сменяется заставкой
      loading: () => const ScheduleSkeleton(),
      error: (e, _) => EmptyState(
        icon: Icons.error_outline_rounded,
        title: 'Не удалось прочитать расписание',
        subtitle: '$e',
      ),
      data: (data) {
        if (data == null) return const SizedBox();
        final now = ref.watch(nowProvider).value ?? ref.read(clockProvider).now();
        final today = moscowToday(now);

        // Первый показ: если сегодня пар нет или они уже кончились — открываем ближайший учебный день
        if (_baseDay == null) {
          final todayLessons = resolve(today, data.index, data.schedule, data.profile, overrides: data.overrides, forcedWeek: data.forcedWeek);
          final over = todayLessons.isEmpty || todayLessons.every((l) => !l.endAt.isAfter(now));
          _baseDay = today;
          if (over) {
            final next = nextStudyDay(today.add(const Duration(days: 1)), data.index, data.schedule, data.profile,
                overrides: data.overrides, forcedWeek: data.forcedWeek);
            if (next != null) {
              _page = _firstPage + next.difference(today).inDays;
              WidgetsBinding.instance.addPostFrameCallback((_) => _controller.jumpToPage(_page));
            }
          }
        }

        // Нажали на уведомление — открываем день из него (и если экран только что построился, и если уже был открыт)
        final requested = ref.read(requestedDayProvider);
        if (requested != null) {
          _flight = 0;
          _standIn = null;
          _page = _firstPage + requested.difference(_baseDay!).inDays;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_controller.hasClients) _controller.jumpToPage(_page);
            ref.read(requestedDayProvider.notifier).clear();
          });
        }

        final shownDay = _dayFor(_page);
        final monday = shownDay.subtract(Duration(days: shownDay.weekday - 1));
        final week = [
          for (var i = 0; i < 7; i++)
            resolve(monday.add(Duration(days: i)), data.index, data.schedule, data.profile, overrides: data.overrides, forcedWeek: data.forcedWeek),
        ];
        final styles = ref.watch(subjectStylesProvider);
        final brightness = Theme.of(context).brightness;

        final shownLessons =
            resolve(shownDay, data.index, data.schedule, data.profile, overrides: data.overrides, forcedWeek: data.forcedWeek);
        final afterSemester = shownDay.isAfter(data.index.semesterEnd);
        final beforeSemester = shownDay.isBefore(data.index.semesterStart);
        final summary = shownLessons.isEmpty
            ? (afterSemester ? 'Семестр закончился' : beforeSemester ? 'Семестр ещё не начался' : 'Свободный день')
            : '${pairCount(shownLessons)} ${plural(pairCount(shownLessons), 'пара', 'пары', 'пар')} · ${moscowTimeText(shownLessons.first.startAt)}–${moscowTimeText(shownLessons.last.endAt)}';

        return Column(
          children: [
            _Header(
              summary: summary,
              day: shownDay,
              week: afterSemester || beforeSemester ? null : data.weekFor(shownDay),
              isToday: shownDay == today,
              onToday: () => _goTo(today),
              onPrevious: () => _flyTo(_page - 1),
              onNext: () => _flyTo(_page + 1),
            ),
            DayStrip(
              selected: shownDay,
              today: today,
              lessonCounts: [for (final day in week) pairCount(day)],
              // По точке на пару; если пару ведут двое, она одна
              lessonColors: [
                for (final day in week) [for (final l in {for (final l in day) l.pair: l}.values) styles.tone(l.subject, brightness).accent],
              ],
              onSelect: _goTo,
              onShiftWeek: (shift) => _goTo(shownDay.add(Duration(days: 7 * shift))),
              position: _pill,
              dayAt: (day) => (_firstPage + day.difference(_baseDay!).inDays).toDouble(),
            ),
            const SizedBox(height: Gap.sm),
            const _UpdateBanner(),
            const _TeacherEmptyHint(),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                allowImplicitScrolling: _neighbours,
                onPageChanged: (p) {
                  if (_flight == 0) setState(() => _page = p); // при перелёте день уже выбран
                },
                itemBuilder: (context, page) => _pageAt(page, today, now, data),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Header extends StatefulWidget {
  const _Header({
    required this.summary,
    required this.day,
    required this.week,
    required this.isToday,
    required this.onToday,
    required this.onPrevious,
    required this.onNext,
  });
  final String summary; // «3 пары · 09:00–14:30»
  final DateTime day;
  final int? week; // null — день вне семестра, номер недели не показываем
  final bool isToday;
  final VoidCallback onToday;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  int _direction = 1;

  @override
  void didUpdateWidget(_Header old) {
    super.didUpdateWidget(old);
    if (old.day != widget.day) _direction = widget.day.isAfter(old.day) ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) {
    final _Header(:summary, :day, :week, :isToday, :onToday, :onPrevious, :onNext) = widget;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.xl, Gap.xs, Gap.sm, Gap.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: Gap.md, vertical: Gap.xs),
                // чуть темнее свечения под ней, чтобы не сливалась
                decoration: BoxDecoration(color: Color.alphaBlend(scheme.primary.withValues(alpha: 0.12), scheme.primaryContainer), borderRadius: BorderRadius.circular(999)),
                child: Text(week == null ? 'Вне семестра' : '$week неделя', style: theme.textTheme.labelMedium?.copyWith(color: scheme.onPrimaryContainer)),
              ),
              const SizedBox(width: Gap.xs),
              // Место под кнопку занято всегда: шапка не прыгает, когда кнопка появляется
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: AnimatedSwitcher(
                    duration: Motion.of(context, const Duration(milliseconds: 240)),
                    switchInCurve: kEaseOutExpo,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(animation), alignment: Alignment.centerLeft, child: child),
                    ),
                    child: isToday
                        ? const SizedBox()
                        : TextButton.icon(
                            onPressed: onToday,
                            style: TextButton.styleFrom(minimumSize: const Size(0, 40), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                            icon: MediaQuery.sizeOf(context).width < 350 ? null : const Icon(Icons.today_rounded, size: 18),
                            label: const Text('Сегодня', maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                  ),
                ),
              ),
            ]),
          ),
          IconButton(tooltip: 'Предыдущий день', onPressed: onPrevious, icon: const Icon(Icons.chevron_left_rounded, size: 28)),
          IconButton(tooltip: 'Следующий день', onPressed: onNext, icon: const Icon(Icons.chevron_right_rounded, size: 28)),
        ]),
        Padding(
          padding: const EdgeInsets.only(right: Gap.md),
          child: LayoutBuilder(builder: (context, box) {
            final titleStyle = _titleStyle(context, box.maxWidth);
            // Дата въезжает с той стороны, куда листаем. Старая гаснет раньше, чем проявится новая: буквы не накладываются
            return AnimatedSwitcher(
              duration: Motion.of(context, const Duration(milliseconds: 300)),
              switchInCurve: const Interval(0.3, 1, curve: kEaseOutExpo),
              switchOutCurve: const Interval(0.65, 1),
              layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(begin: Offset((child.key == ValueKey(day) ? _direction : -_direction) * 0.08, 0), end: Offset.zero).animate(animation),
                  child: child,
                ),
              ),
              child: Column(key: ValueKey(day), crossAxisAlignment: CrossAxisAlignment.start, children: [
                _FixedLine(dayHeading(day), style: titleStyle),
                _FixedLine(summary, style: theme.textTheme.bodyMedium!.copyWith(color: scheme.onSurfaceVariant)),
              ]),
            );
          }),
        ),
      ]),
    );
  }

  /// Размер букв один для всех дней: такой, чтобы поместилась самая длинная дата. Иначе при листании «Воскресенье»
  /// становилось мельче «Среды», а всё, что ниже, подпрыгивало.
  static TextStyle _titleStyle(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.headlineMedium!;
    final scaler = MediaQuery.textScalerOf(context);
    final key = (style.fontFamily, style.fontSize, scaler);
    if (_measured?.$1 != key) {
      var longest = 0.0;
      for (final text in const ['Воскресенье, 28 сентября', 'Понедельник, 28 сентября']) {
        final painter = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1)..layout();
        longest = math.max(longest, painter.width);
        painter.dispose();
      }
      _measured = (key, longest);
    }
    final fit = width / (_measured!.$2 + 2);
    return fit >= 1 ? style : style.copyWith(fontSize: style.fontSize! * fit);
  }

  static (Object, double)? _measured;
}

/// Одна строка постоянной высоты: если текст всё же не влез, он сжимается, а высота остаётся прежней.
class _FixedLine extends StatelessWidget {
  const _FixedLine(this.text, {required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: (MediaQuery.textScalerOf(context).scale(style.fontSize!) * (style.height ?? 1.3)).ceilToDouble(),
        child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(text, maxLines: 1, style: style)),
      );
}

class _DayPage extends ConsumerWidget {
  const _DayPage({required this.day, required this.today, required this.now, required this.data, required this.takeFocus});
  final DateTime day;
  final DateTime today;
  final DateTime now;
  final MySchedule data;
  final ValueGetter<bool> takeFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allHomework = ref.watch(homeworkWithGroupProvider).value ?? const <HomeworkItem>[];
    final lessons = resolve(day, data.index, data.schedule, data.profile, overrides: data.overrides, forcedWeek: data.forcedWeek);
    final theme = Theme.of(context);
    final container = ProviderScope.containerOf(context);
    final editsCount = data.overrides.where((o) => o.appliesOn(day) && (!o.fromGroup || audienceOf(o, data.schedule, data.profile, all: data.overrides) != EditAudience.other)).length;

    // Потянуть вниз — проверить обновления (ошибки сети не показываем, см. АРХИТЕКТУРА.md §7.5)
    Future<void> refresh() async {
      await syncSchedule(container);
    }

    if (lessons.isEmpty) {
      final holiday = data.index.holidays.contains(day);
      final sunday = day.weekday == DateTime.sunday;
      final over = !holiday && day.isAfter(data.index.semesterEnd);
      final notStarted = !holiday && day.isBefore(data.index.semesterStart);
      return RefreshIndicator(
        onRefresh: refresh,
        child: LayoutBuilder(
          builder: (context, constraints) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight), // крупный шрифт: текст прокручивается, а не обрезается
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  EmptyState(
                    illustration: holiday ? IllustrationKind.holiday : IllustrationKind.freeDay,
                    title: holiday
                        ? 'Праздничный день'
                        : over
                            ? 'Семестр закончился'
                            : notStarted
                                ? 'Семестр ещё не начался'
                                : 'Пар нет',
                    subtitle: over
                        ? 'Он шёл до ${dateText(data.index.semesterEnd)}. Новое расписание появится, когда институт его опубликует. '
                            'Зачёты и экзамены, которые добавит староста, будут здесь, а домашние задания остаются во вкладке «ДЗ».'
                        : notStarted
                            ? 'Расписание начнёт действовать ${dateText(data.index.semesterStart)}.'
                            : sunday
                                ? 'Воскресенье — отдыхаем'
                                : 'Можно заняться своими делами',
                    action: ref.watch(isTeacherModeProvider) ? null : _EditsButton(day: day, count: editsCount),
                  ),
                  const SizedBox(height: Gap.md),
                  const _SyncLabel(),
                ]),
              ),
            ],
          ),
        ),
      );
    }

    final isToday = day == today;
    // Текущая пара — идёт сейчас; если не идёт — ближайшая будущая
    ResolvedLesson? current, next;
    if (isToday) {
      for (final l in lessons) {
        if (!now.isBefore(l.startAt) && now.isBefore(l.endAt)) current = l;
      }
      next = lessons.where((l) => l.startAt.isAfter(now)).firstOrNull;
    }
    final focus = current ?? next;
    final children = <Widget>[];
    if (isToday && focus == null) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: Gap.lg),
        child: Reveal(
          index: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.md),
            decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(Radii.md)),
            child: Row(children: [
              Icon(Icons.check_circle_rounded, color: theme.colorScheme.onPrimaryContainer),
              const SizedBox(width: Gap.md),
              Text('На сегодня всё', style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
            ]),
          ),
        ),
      ));
    }

    // Какая часть отрезка времени [from, to] уже прошла: прошлые дни целиком, будущие нисколько
    double dayFill(DateTime from, DateTime to) {
      if (day.isBefore(today)) return 1;
      if (day.isAfter(today)) return 0;
      final total = to.difference(from).inSeconds;
      return total <= 0 ? (now.isBefore(to) ? 0 : 1) : (now.difference(from).inSeconds / total).clamp(0.0, 1.0);
    }

    // Бусинка «сейчас» стоит на том отрезке дорожки, где время ещё не дошло до конца
    var beadPlaced = !isToday;
    bool beadHere(double fill) {
      if (beadPlaced || fill <= 0 || fill >= 1) return false;
      return beadPlaced = true;
    }

    final tick = now.millisecondsSinceEpoch ~/ 60000;
    var focusShown = false;
    for (var i = 0; i < lessons.length; i++) {
      final l = lessons[i];
      final row = children.length;
      if (i > 0) {
        final before = lessons[i - 1];
        final gap = l.startAt.difference(before.endAt);
        final text = before.pair == 2 && l.pair == 3
            ? 'большая перемена'
            : l.pair - before.pair > 1
                ? 'окно ${durationText(gap)}'
                : null;
        if (text != null) {
          final fill = dayFill(before.endAt, l.startAt);
          children.add(Reveal(
            index: i,
            child: TimeRailRow(
              fill: fill,
              bead: beadHere(fill),
              tick: tick,
              order: row,
              child: _GapLabel(icon: before.pair == 2 && l.pair == 3 ? Icons.free_breakfast_rounded : Icons.hourglass_empty_rounded, text: text),
            ),
          ));
        }
      }
      final running = isToday && !now.isBefore(l.startAt) && now.isBefore(l.endAt);
      final past = isToday && !now.isBefore(l.endAt);
      // Если пару ведут двое, отсчёт показываем только на первой из двух карточек
      final focused = !focusShown && focus != null && l.startAt == focus.startAt;
      if (focused) focusShown = true;
      final fill = dayFill(l.startAt, l.endAt);
      final tile = Reveal(
        index: i,
        child: TimeRailRow(
          node: past ? RailNode.past : (running ? RailNode.current : RailNode.future),
          accent: ref.watch(subjectStylesProvider).tone(l.subject, theme.brightness).accent,
          fill: fill,
          reached: fill > 0,
          bead: beadHere(fill),
          tick: tick,
          first: i == 0,
          last: i == lessons.length - 1,
          order: children.length,
          child: LessonTile(
            timeLabel: '${moscowTimeText(l.startAt)}–${moscowTimeText(l.endAt)}',
            subject: l.subject,
            kind: l.kind,
            teacher: l.teacher,
            room: l.room,
            moment: !focused
                ? null
                : LessonMoment(
                    isCurrent: running,
                    status: running ? 'до конца ${durationText(l.endAt.difference(now))}' : 'через ${durationText(l.startAt.difference(now))}',
                    progress: fill,
                  ),
            dimmed: past,
            note: lessonNote(l, now),
            homework: LessonHomework(homeworkForLesson(allHomework, subject: l.subject, day: day, kind: l.kind)),
            onHomework: () => showLessonHomework(context, l),
            withGroups: l.withGroups,
            onLongPress: () => showLessonActions(context, l),
            onTap: () => showLessonActions(context, l),
          ),
        ),
      );
      children.add(focused ? _OpenHere(takeFocus: takeFocus, child: tile) : tile);
    }

    // Подсказка про виджет — внутри списка, а не над ним: так она прокручивается и не отнимает место на узких экранах
    children.add(const WidgetPromo());
    if (!ref.watch(isTeacherModeProvider)) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: Gap.sm),
        child: Center(child: _EditsButton(day: day, count: editsCount)),
      ));
    }
    // «Расписание от 9 октября» — в конце списка, а не отдельной строкой снизу: так она не обрезает карточки пар
    children.add(const Padding(padding: EdgeInsets.only(top: Gap.md), child: Center(child: _SyncLabel())));

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(1500), // весь день готов сразу: до текущей пары можно прокрутить
        key: PageStorageKey(day), // место прокрутки дня не теряется при перелёте к другому дню
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gap.md, Gap.sm, Gap.lg, Gap.xl + MediaQuery.paddingOf(context).bottom),
        children: children,
      ),
    );
  }
}

/// Текущая пара. Если на маленьком экране она не поместилась, день при первом показе открывается сразу на ней.
class _OpenHere extends StatefulWidget {
  const _OpenHere({required this.takeFocus, required this.child});
  final ValueGetter<bool> takeFocus;
  final Widget child;

  @override
  State<_OpenHere> createState() => _OpenHereState();
}

class _OpenHereState extends State<_OpenHere> {
  @override
  void initState() {
    super.initState();
    if (widget.takeFocus()) WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  void _show() {
    if (!mounted) return;
    final position = Scrollable.of(context).position;
    final box = context.findRenderObject()!;
    final viewport = RenderAbstractViewport.of(box);
    final hiddenBelow = viewport.getOffsetToReveal(box, 1).offset + MediaQuery.paddingOf(context).bottom > position.pixels;
    if (!hiddenBelow) return;
    // Чуть ниже верхнего края: видно, что выше есть ещё пары
    position.jumpTo((viewport.getOffsetToReveal(box, 0).offset - 44).clamp(0, position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Подпись промежутка между парами: «большая перемена» или «окно 1 ч 30 мин».
class _GapLabel extends StatelessWidget {
  const _GapLabel({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
      child: Row(children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: Gap.sm),
        Flexible(child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: color))),
      ]),
    );
  }
}

/// «Мои правки (N)» — список правок дня и добавление своей пары.
class _EditsButton extends StatelessWidget {
  const _EditsButton({required this.day, required this.count});
  final DateTime day;
  final int count;

  @override
  Widget build(BuildContext context) => MorphSource(
        radius: Radii.md,
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: FilledButton.tonalIcon(
          onPressed: () => showDayEdits(context, day),
          icon: const Icon(Icons.edit_calendar_rounded, size: 20),
          label: Text(count == 0 ? 'Мои правки' : 'Мои правки ($count)'),
        ),
      );
}

/// «Расписание обновилось: 2 изменения» + список. Остаётся, пока не нажмёте «Понятно».
class _UpdateBanner extends ConsumerWidget {
  const _UpdateBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(updateBannerProvider);
    if (items.isEmpty) return const SizedBox();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.sm),
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.sm, Gap.xs),
      decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(Radii.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.update_rounded, color: scheme.onTertiaryContainer, size: 20),
          const SizedBox(width: Gap.sm),
          Expanded(child: Text(diffHeadline(items.length), style: theme.textTheme.titleSmall?.copyWith(color: scheme.onTertiaryContainer))),
        ]),
        const SizedBox(height: Gap.xs),
        for (final item in items.take(6)) Text(item, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onTertiaryContainer)),
        if (items.length > 6) Text('…и ещё ${items.length - 6}', style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onTertiaryContainer)),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => ref.read(updateBannerProvider.notifier).dismiss(),
            style: TextButton.styleFrom(foregroundColor: scheme.onTertiaryContainer),
            child: const Text('Понятно'),
          ),
        ),
      ]),
    );
  }
}

/// Тихая метка внизу: «обновлено 2 дня назад». Ошибок сети пользователю не показываем.
class _SyncLabel extends ConsumerWidget {
  const _SyncLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fetched = ref.watch(lastFetchedProvider).value;
    final now = ref.watch(nowProvider).value ?? ref.read(clockProvider).now();
    // Пока обновлений с сайта не было, называем дату самого расписания: «Расписание от 9 октября»
    final version = ref.watch(myScheduleProvider).value?.schedule.version;
    final date = scheduleDate(version);
    final text = fetched != null
        ? 'обновлено ${agoText(fetched, now)}'
        : (date == null ? 'расписание из памяти приложения' : 'расписание от ${dateText(date)}');
    return Padding(
      padding: EdgeInsets.zero,
      child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    );
  }
}

/// Преподаватель: в расписании не нашлось ни одной пары (имя записано иначе или в этом семестре занятий нет).
class _TeacherEmptyHint extends ConsumerWidget {
  const _TeacherEmptyHint();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(teacherViewProvider).value;
    if (view == null || !view.isEmpty) return const SizedBox();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.sm),
      padding: const EdgeInsets.all(Gap.lg),
      decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(Radii.lg)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.search_off_rounded, color: scheme.onTertiaryContainer),
        const SizedBox(width: Gap.md),
        Expanded(
          child: Text(
            'В расписании не нашлось ваших пар. Возможно, ваше имя записано иначе: выберите себя ещё раз в «Настройки → Профиль».',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onTertiaryContainer),
          ),
        ),
      ]),
    );
  }
}
