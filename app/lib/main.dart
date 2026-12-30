import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'config.dart';
import 'data/remote/shared_api.dart';
import 'domain/teacher.dart';
import 'background/background_sync.dart';
import 'features/common/theme_reveal.dart';
import 'features/home_shell.dart';
import 'features/update_banner.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'theme/app_theme.dart';
import 'theme/next_design.dart' show kTestBadge;
import 'update_check.dart';
import 'usage_ping.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // В браузере доступность Flutter по умолчанию выключена, пока человек не нажмёт скрытую кнопку «Enable accessibility».
  // Включать её сразу для всех рискованно (в тестовой версии из-за этого значки на карточках перестали нажиматься),
  // поэтому сейчас она включается только по адресу …/app/?a11y=1; решение по умолчанию — после проверки на iPhone с VoiceOver.
  if (kIsWeb && Uri.base.queryParameters['a11y'] == '1') SemanticsBinding.instance.ensureSemantics();
  // У тестовой веб-версии свои настройки: она лежит на том же сайте, что и обычная (см. connection_web.dart)
  if (kIsWeb && kTestBadge) SharedPreferences.setPrefix('unigraf-next.');
  final prefs = await SharedPreferences.getInstance();
  // Раз в ~6 часов проверяет обновления, даже когда приложение закрыто (только Android; в браузере такого нет)
  if (!kIsWeb) registerBackgroundSync();
  runApp(ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: const UniGrafApp(),
  ));
  // Анонимный счётчик пользователей: в фоне, через несколько секунд, чтобы не отнимать время у запуска
  if (sharedApiUrl.isNotEmpty) {
    Future<void>.delayed(
      const Duration(seconds: 4),
      () => sendUsagePing(prefs: prefs, api: SharedApi(sharedApiUrl, sharedApiKey), now: DateTime.now()),
    );
  }
}

/// Проверочный режим веб-версии: адрес …/app/?scroll=ios включает «айфоновскую» прокрутку (длинный плавный разгон
/// и отскок на краях) вместо «андроидовской». В браузере Flutter сам считает разгон списка, поэтому ощущение
/// от прокрутки отличается от системного; это позволяет сравнить два варианта на телефоне.
final bool _iosScroll = kIsWeb && Uri.base.queryParameters['scroll'] == 'ios';

class _IosScrollBehavior extends MaterialScrollBehavior {
  const _IosScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics();
}

class UniGrafApp extends ConsumerWidget {
  const UniGrafApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    // Версия приложения устарела настолько, что пользоваться ею нельзя — только экран «Нужно обновить»
    final updateRequired = ref.watch(updateStatusProvider) == UpdateStatus.required;
    // Если выбранной группы больше нет в расписании (например, новый семестр) — снова предлагаем выбрать группу
    final index = ref.watch(indexProvider).value;
    final profile = settings.profile;
    final needsOnboarding = settings.role == UserRole.teacher
        ? settings.teacherName == null
        : profile == null || (index != null && index.findGroup(profile.groupId) == null);

    // По умолчанию — фирменные цвета; в настройках можно включить цвета из обоев (Material You, Android 12+)
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        ThemeData theme(Brightness b, ColorScheme? dynamic) => buildTheme(
              resolveScheme(
                brightness: b,
                dynamicScheme: settings.useDynamicColor ? dynamic : null,
                palette: settings.palette,
                amoled: settings.amoled,
              ),
            );
        return MaterialApp(
          title: 'UniGraf',
          debugShowCheckedModeBanner: false,
          scrollBehavior: _iosScroll ? const _IosScrollBehavior() : null,
          themeMode: settings.themeMode,
          theme: theme(Brightness.light, lightDynamic),
          darkTheme: theme(Brightness.dark, darkDynamic),
          themeAnimationStyle: AnimationStyle.noAnimation, // переход между темами показывает ThemeReveal
          builder: (context, child) => ThemeReveal(child: UpdateWatcher(child: child ?? const SizedBox.shrink())),
          home: updateRequired ? const UpdateRequiredScreen() : (needsOnboarding ? const OnboardingScreen() : const HomeShell()),
        );
      },
    );
  }
}
