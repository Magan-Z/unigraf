// «Настройки»: сверху карточка «кто вы», ниже тема и цвет, затем строки с текущими значениями;
// редкие действия — на вложенных страницах (settings_pages.dart).

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_state.dart';
import '../../config.dart';
import '../../core/formatting.dart';
import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import '../../update_check.dart';
import '../common/press_scale.dart';
import '../common/reveal.dart';
import '../common/sliding_segments.dart';
import '../common/widget_picker.dart';
import '../update_banner.dart';
import 'palette_picker.dart';
import 'settings_pages.dart';
import 'settings_widgets.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final index = ref.watch(indexProvider).value;
    final today = ref.watch(todayProvider);
    final fetched = ref.watch(lastFetchedProvider).value;
    final now = ref.watch(nowProvider).value ?? ref.read(clockProvider).now();
    final theme = Theme.of(context);
    final appVer = ref.watch(appVersionProvider);
    final updateInfo = ref.watch(updateInfoProvider);
    // новая версия есть, даже если плашку на главном экране уже закрыли
    final newVersion = updateInfo != null && computeUpdateStatus(current: appVer, info: updateInfo) != UpdateStatus.none ? updateInfo.latest : null;
    final autoWeek = index == null ? null : (today.difference(index.weekAnchor).inDays / 7).floor() % 2 + 1;
    final notifyDenied = !kIsWeb && ref.watch(notificationEnabledProvider).value == false;

    void open(Widget page) => SettingsPage.open(context, page);

    final sections = <Widget>[
      if (kTestBadge) const _TestNote(),
      const _ProfileCard(),
      if (newVersion != null)
        SettingsSection(children: [
          SettingsRow(
            icon: Icons.system_update_rounded,
            title: 'Доступна версия $newVersion',
            subtitle: 'Нажмите, чтобы скачать. Настройки и ДЗ сохранятся',
            onTap: () => openUpdateDownload(context, ref),
          ),
        ]),
      // Тема и цвет — сразу на экране: видно, что выбрано, и меняется одним касанием
      SettingsSection(title: 'Тема и цвет', children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.md, Gap.md, Gap.md, 0),
            child: SlidingSegments<ThemeMode>(
              segments: const [
                Segment(ThemeMode.system, 'Системная'),
                Segment(ThemeMode.light, 'Светлая'),
                Segment(ThemeMode.dark, 'Тёмная'),
              ],
              selected: settings.themeMode,
              onChanged: notifier.setThemeMode,
            ),
          ),
          // Если включены цвета из обоев, они главнее: выбирать палитру незачем
          if (settings.useDynamicColor)
            const SizedBox(height: Gap.md)
          else
            PalettePicker(selected: settings.palette, amoled: settings.amoled, onSelected: notifier.setPalette),
        ]),
        SettingsSwitch(
          icon: Icons.contrast_rounded,
          title: 'Чёрный фон',
          subtitle: 'Для тёмной темы: экран OLED экономит заряд',
          value: settings.amoled,
          onChanged: notifier.setAmoled,
        ),
        if (!kIsWeb)
          SettingsSwitch(
            icon: Icons.palette_rounded,
            title: 'Цвета из обоев',
            subtitle: 'Material You, Android 12 и новее',
            value: settings.useDynamicColor,
            onChanged: notifier.setUseDynamicColor,
          ),
      ]),
      SettingsSection(children: [
        SettingsRow(icon: Icons.menu_book_rounded, title: 'Предметы', value: settings.customSubjects ? null : 'как в расписании', onTap: () => open(const SubjectsPage())),
        if (sharedApiUrl.isNotEmpty) ...(settings.isTeacher ? teacherRows(context, ref) : starostaRows(context, ref)),
        SettingsRow(
          icon: Icons.calendar_month_rounded,
          title: 'Номер недели',
          value: settings.forcedWeek == null ? 'Авто${autoWeek == null ? '' : ' · $autoWeek'}' : '${settings.forcedWeek} неделя',
            onTap: () async {
              final picked = await chooseSetting<int>(context, 'Номер недели', const {0: 'Авто', 1: '1 неделя', 2: '2 неделя'}, settings.forcedWeek ?? 0);
              if (picked != null) notifier.setForcedWeek(picked == 0 ? null : picked);
            },
        ),
      ]),
      SettingsSection(children: [
        SettingsRow(
          icon: Icons.notifications_rounded,
          title: 'Уведомления',
          value: kIsWeb
              ? 'нет в браузере'
              : notifyDenied
                  ? 'не разрешены'
                  : settings.notifyBeforeMin == 0
                      ? (settings.eveningHomeworkReminder ? 'только о ДЗ' : 'выключены')
                      : 'за ${settings.notifyBeforeMin} мин',
          onTap: () => open(const NotificationsPage()),
        ),
        if (!kIsWeb) SettingsRow(icon: Icons.widgets_rounded, title: 'Добавить виджет', onTap: () => showWidgetPicker(context)),
      ]),
      SettingsSection(children: [
        SettingsRow(
          icon: Icons.sync_rounded,
          title: 'Обновить расписание',
          subtitle: fetched == null ? 'Показано расписание от ${_scheduleDateText(ref)}' : 'Обновлено ${agoText(fetched, now)}',
            onTap: () async {
              final result = await syncSchedule(ProviderScope.containerOf(context));
              if (!context.mounted) return;
              final text = result.error != null ? 'Нет связи с сервером — работаем с сохранённым расписанием' : 'Расписание актуально';
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
            },
        ),
        SettingsRow(icon: Icons.import_export_rounded, title: 'Перенос ДЗ', onTap: () => open(const HomeworkTransferPage())),
        SettingsRow(icon: Icons.info_rounded, title: 'О приложении', value: appVer.isEmpty ? null : appVer, onTap: () => open(const AboutPage())),
      ]),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.lg + MediaQuery.paddingOf(context).bottom),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.xs, 0, Gap.xs, Gap.lg),
          child: Text('Настройки', style: theme.textTheme.headlineMedium),
        ),
        for (final (i, section) in sections.indexed) Reveal(index: i, child: section),
      ],
    );
  }
}

/// «9 октября» — дата показанного расписания (из его версии); если не разобрать — «из памяти приложения».
String _scheduleDateText(WidgetRef ref) {
  final date = scheduleDate(ref.watch(myScheduleProvider).value?.schedule.version);
  return date == null ? 'из памяти приложения' : dateText(date);
}

/// Кто вы: группа и подгруппа или имя преподавателя.
class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final profile = settings.profile;
    final group = profile == null ? null : ref.watch(indexProvider).value?.findGroup(profile.groupId);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = settings.isTeacher ? settings.teacherName ?? 'Преподаватель' : group?.title ?? 'Группа не выбрана';
    final details = settings.isTeacher
        ? 'режим преподавателя'
        : [
            if (group != null && profile != null && group.subgroups.length > 1) 'подгруппа ${profile.subgroup}',
            if (group != null && profile != null && group.hasGenderedPe) 'физ-ра: ${profile.pe.title.toLowerCase()}',
          ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.lg),
      child: PressScale(
        child: Material(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(Radii.lg + 2),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => SettingsPage.open(context, const ProfilePage()),
            child: Padding(
              padding: const EdgeInsets.all(Gap.lg),
              child: Row(children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(Radii.md)),
                  child: Icon(settings.isTeacher ? Icons.school_rounded : Icons.groups_rounded, size: 30, color: scheme.onPrimary),
                ),
                const SizedBox(width: Gap.lg),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: theme.textTheme.titleLarge?.copyWith(color: scheme.onPrimaryContainer)),
                    if (details.isNotEmpty) Text(details, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onPrimaryContainer)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: scheme.onPrimaryContainer),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Тестовая сборка: понятно, что это пробная версия, и где обычная.
class _TestNote extends StatelessWidget {
  const _TestNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: Gap.lg),
      padding: const EdgeInsets.all(Gap.lg),
      decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(Radii.lg)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.science_rounded, color: scheme.onTertiaryContainer),
        const SizedBox(width: Gap.md),
        Expanded(
          child: Text(
            'Тестовая версия: здесь пробуются новый вид и анимации. Обычная версия открывается по адресу без «-next».',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onTertiaryContainer),
          ),
        ),
      ]),
    );
  }
}
