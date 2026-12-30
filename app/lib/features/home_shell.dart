// Нижняя панель: «Сегодня» · «Неделя» · «ДЗ» · «Поиск» · «Настройки».

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_outputs.dart';
import '../app_state.dart';
import '../core/bells.dart' show moscowToday;
import '../domain/notification_plan.dart';
import '../theme/next_design.dart';
import '../theme/tokens.dart';
import '../usage_ping.dart';
import 'common/ambient_glow.dart';
import 'common/glass_nav_bar.dart';
import 'update_banner.dart';
import '../widget_bridge/deep_links.dart';
import 'homework/add_homework_sheet.dart';
import 'homework/homework_screen.dart';
import 'teacher/teacher_homework_screen.dart';
import 'search/search_screen.dart';
import 'settings/settings_pages.dart' show notificationEnabledProvider;
import 'settings/settings_screen.dart';
import 'today/today_screen.dart';
import 'week/week_screen.dart';
import 'common/app_sheet.dart';

// Живёт до закрытия приложения, даже если пользователь сменил группу.
final _notificationPromptShown = Provider((ref) => ValueNotifier(false));

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _tab = 0;

  /// При смене вкладки новый экран въезжает с той стороны, где стоит его вкладка.
  late final AnimationController _swap = AnimationController(vsync: this, duration: const Duration(milliseconds: 300), value: 1);
  int _side = 1; // +1 — новая вкладка правее прежней, −1 — левее

  /// Какие вкладки уже построены. При запуске строится только «Сегодня», остальные — по одной, когда приложение
  /// свободно (или сразу, если на вкладку нажали). «Поиск» ждёт нажатия: ему нужны расписания всех групп.
  final Set<int> _built = {0};
  Timer? _warmUp;

  void _warmUpTabs() {
    const order = [4, 1, 2];
    final next = order.where((i) => !_built.contains(i)).firstOrNull;
    if (next == null) return;
    _warmUp = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      // Идёт анимация или прокрутка: ждём, чтобы подготовка сама не дала рывка
      if (SchedulerBinding.instance.transientCallbackCount == 0) setState(() => _built.add(next));
      _warmUpTabs();
    });
  }

  void _show(int i) => setState(() {
        _tab = i;
        _built.add(i);
      });

  void _pick(int i) {
    if (i == _tab) return;
    _side = i > _tab ? 1 : -1;
    _show(i);
    if (!MediaQuery.disableAnimationsOf(context)) _swap.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Расписание уже показано из кэша — обновления проверяем фоном и молча
    WidgetsBinding.instance.addPostFrameCallback(
      (_) {
        syncSchedule(ProviderScope.containerOf(context));
        syncGroupShared(ProviderScope.containerOf(context)); // правки и ДЗ старосты
      },
    );

    // Виджеты и уведомления: после любого изменения (расписание, ДЗ, правки, профиль, настройки) пересобираем
    ref.listenManual(
      myScheduleProvider,
      (_, _) => _scheduleRefresh(),
      fireImmediately: true,
    );
    ref.listenManual(homeworkWithGroupProvider, (_, _) => _scheduleRefresh());
    ref.listenManual(settingsProvider, (_, _) => _scheduleRefresh());
    ref.listenManual(subjectStyleMapProvider, (_, _) => _scheduleRefresh()); // свои названия предметов попадают в виджеты и уведомления
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _askNotificationPermissionOnce(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _warmUpTabs());

    // Ссылки с виджета («+ ДЗ»)
    final links = ref.read(linkChannelProvider);
    links.listen(_openLink);
    links.initialLink().then(_openLink);

    // Значок ДЗ на паре → «Открыть в ДЗ»: переключаем вкладку главного экрана
    ref.listenManual(requestedTabProvider, (_, tab) {
      if (tab == null || !mounted) return;
      _pick(tab);
      ref.read(requestedTabProvider.notifier).clear();
    });
    // Нажатие на уведомление: пара → её день на «Сегодня», напоминание о ДЗ → вкладка «ДЗ»
    final gateway = ref.read(notificationGatewayProvider);
    _tapSub = gateway.taps.listen(_openNotification);
    gateway.launchPayload().then(_openNotification).catchError((_) {});
  }

  StreamSubscription<String>? _tapSub;

  void _openNotification(String? payload) {
    if (payload == null || !mounted) return;
    if (payload == homeworkPayload) {
      _show(2);
      return;
    }
    final day = parseDayPayload(payload);
    if (day == null) return;
    _show(0);
    ref.read(requestedDayProvider.notifier).request(day);
  }

  void _openLink(String? link) {
    final action = parseAnyLink(link);
    if (action == null || !mounted) return;
    switch (action) {
      case AddHomeworkLink():
        _show(2); // вкладка «ДЗ»
        showAddHomework(context, subject: action.subject);
      case OpenHomeworkLink():
        _show(2);
      case OpenTabLink():
        _show(action.tab);
      case OpenTomorrowLink():
        _show(0);
        ref.read(requestedDayProvider.notifier).request(moscowToday(ref.read(clockProvider).now()).add(const Duration(days: 1)));
    }
  }

  Timer? _debounce;

  /// Изменения часто приходят пачкой (расписание, ДЗ, настройки) — пересобираем один раз.
  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _refreshOutputs);
  }

  Future<void> _refreshOutputs() async {
    if (!mounted) return;
    try {
      await refreshOutputs(ProviderScope.containerOf(context));
    } catch (_) {
      // Виджеты и уведомления — удобство: сбой не должен мешать приложению
    }
  }

  Future<void> _askNotificationPermissionOnce() async {
    if (kIsWeb || !mounted) return;
    final prefs = ref.read(sharedPreferencesProvider);
    // в прошлых версиях хранился флаг «спрашивали»: считаем его одним вопросом
    final asked = prefs.getInt('notificationAskCount') ?? ((prefs.getBool('notificationPermissionAsked') ?? false) ? 1 : 0);
    if (asked >= 2) return;
    try {
      final gateway = ref.read(notificationGatewayProvider);
      await gateway.init();
      if (await gateway.areEnabled()) return;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final shown = ref.read(_notificationPromptShown);
      if (shown.value) return;
      final settings = ref.read(settingsProvider);
      final minutes = settings.notifyBeforeMin;
      if (minutes == 0 && !settings.eveningHomeworkReminder) return;
      shown.value = true;
      final answer = showAppSheet<bool>(
        context,
        builder: (context) => SafeArea(child: SingleChildScrollView(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(minutes == 0
                ? 'Напоминать вечером о ДЗ на завтра?'
                : 'Напомнить за $minutes минут до пары и подсказать аудиторию?',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Gap.lg),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Разрешить')),
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Позже')),
          ]),
        )),
      );
      await prefs.setInt('notificationAskCount', asked + 1);
      if (await answer != true || !mounted) return;
      await gateway.requestPermission();
      if (mounted) ref.invalidate(notificationEnabledProvider);
    } catch (_) {}
    _scheduleRefresh();
  }

  @override
  void dispose() {
    _swap.dispose();
    _debounce?.cancel();
    _warmUp?.cancel();
    _tapSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(nowProvider); // пока приложение было свёрнуто, таймер мог стоять
      syncSchedule(ProviderScope.containerOf(context));
      syncGroupShared(ProviderScope.containerOf(context));
      // приложение могло висеть в памяти несколько дней — отмечаем новый день (раз в сутки, молча)
      sendUsagePing(prefs: ref.read(sharedPreferencesProvider), api: ref.read(sharedApiProvider), now: ref.read(clockProvider).now());
      _scheduleRefresh(); // наступил новый день — снимок и уведомления «7 дней вперёд» сдвигаются
    }
  }

  @override
  Widget build(BuildContext context) {
    // У преподавателя вкладка «ДЗ» — отправка заданий студентам
    final teacher = ref.watch(isTeacherModeProvider);
    final pages = [
      const TodayScreen(),
      const WeekScreen(),
      teacher ? const TeacherHomeworkScreen() : const HomeworkScreen(),
      const SearchScreen(),
      const SettingsScreen(),
    ];
    // Невидимые вкладки «спят»: TickerMode останавливает их анимации, а Riverpod по нему же не пересобирает их,
    // пока вкладку не откроют
    final stack = IndexedStack(index: _tab, children: [
      for (final (i, page) in pages.indexed) TickerMode(enabled: i == _tab, child: _built.contains(i) ? page : const SizedBox.shrink()),
    ]);
    return Scaffold(
      extendBody: true, // содержимое уходит под стеклянную панель; экраны добавляют снизу отступ на её высоту
      body: Stack(children: [
        Positioned(left: 0, right: 0, top: 0, child: AmbientGlow(visible: _tab == 0)),
        SafeArea(
          bottom: false,
          child: Column(children: [
            const UpdateBanner(), // «Вышла новая версия» (только если на сайте есть новее)
            Expanded(
              child: FadeTransition(
                opacity: Tween(begin: 0.2, end: 1.0).animate(CurvedAnimation(parent: _swap, curve: const Interval(0, 0.6, curve: Curves.easeOut))),
                child: AnimatedBuilder(
                  animation: _swap,
                  builder: (context, child) => Transform.translate(offset: Offset(28 * _side * (1 - kEaseOutExpo.transform(_swap.value)), 0), child: child),
                  child: stack,
                ),
              ),
            ),
          ]),
        ),
      ]),
      bottomNavigationBar: GlassNavBar(
        index: _tab,
        onSelect: _pick,
        items: const [
          GlassNavItem(Icons.today_outlined, Icons.today, 'Сегодня', motion: NavMotion.page),
          GlassNavItem(Icons.calendar_view_week_outlined, Icons.calendar_view_week, 'Неделя', motion: NavMotion.squeeze),
          GlassNavItem(Icons.assignment_outlined, Icons.assignment, 'ДЗ', motion: NavMotion.tilt),
          GlassNavItem(Icons.search, Icons.search, 'Поиск', motion: NavMotion.look),
          GlassNavItem(Icons.settings_outlined, Icons.settings, 'Настройки', motion: NavMotion.turn),
        ],
      ),
    );
  }
}
