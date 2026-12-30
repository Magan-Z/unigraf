// Вложенные страницы «Настроек»: профиль, цвета и фон, предметы, староста и группа, уведомления, перенос ДЗ, о приложении.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/app_dialog.dart';
import '../../app_state.dart';
import '../../domain/homework.dart';
import '../../domain/models.dart';
import '../../theme/tokens.dart';
import '../../data/remote/shared_api.dart';
import '../../domain/group_shared.dart';
import '../../group_actions.dart';
import 'group_changes_screen.dart';
import 'palette_picker.dart';
import 'settings_widgets.dart';
import 'subjects_screen.dart';
import '../common/brand_mark.dart';
import '../onboarding/onboarding_screen.dart';
import '../../domain/teacher.dart';
import '../../update_check.dart';
import '../teacher/teacher_code_dialog.dart';
import '../teacher/teacher_picker.dart';

/// Разрешены ли уведомления в системе. Перепроверяется, когда возвращаетесь в приложение.
final notificationEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  final listener = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(listener.dispose);
  final gateway = ref.watch(notificationGatewayProvider);
  try {
    await gateway.init();
    return await gateway.areEnabled();
  } catch (_) {
    return false;
  }
});

/// Кто вы: группа, подгруппа, физкультура или режим преподавателя.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final profile = settings.profile;
    final group = profile == null ? null : ref.watch(indexProvider).value?.findGroup(profile.groupId);
    return SettingsPage(title: 'Профиль', children: [
        if (settings.isTeacher)
          SettingsSection(children: [
            SettingsRow(
              icon: Icons.school_rounded,
              title: settings.teacherName ?? 'Преподаватель',
              subtitle: 'Сменить преподавателя (кто вы в списке)',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TeacherPickerScreen())),
            ),
            SettingsRow(
              icon: Icons.groups_rounded,
              title: 'Режим студента',
              subtitle: 'Вернуться к расписанию своей группы',
              onTap: () => notifier.setRole(UserRole.student),
            ),
          ])
        else
        SettingsSection(children: [
          SettingsRow(
            icon: Icons.groups_rounded,
            title: group?.title ?? 'Группа не выбрана',
            subtitle: 'Сменить группу',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OnboardingScreen(changing: true))),
          ),
          if (group != null && group.subgroups.length > 1 && profile != null)
            SettingsRow(
              icon: Icons.person_rounded,
              title: 'Подгруппа',
              value: group.subgroups.firstWhere((s) => s.n == profile.subgroup, orElse: () => group.subgroups.first).label,
              onTap: () async {
                final picked = await chooseSetting<int>(context, 'Подгруппа', {for (final s in group.subgroups) s.n: s.label}, profile.subgroup);
                if (picked != null) notifier.setProfile(profile.copyWith(subgroup: picked));
              },
            ),
          if (group != null && group.hasGenderedPe && profile != null)
            SettingsRow(
              icon: Icons.sports_rounded,
              title: 'Физкультура',
              value: profile.pe.title,
              onTap: () async {
                final picked = await chooseSetting<PeChoice>(context, 'Физкультура', {for (final p in PeChoice.values) p: p.title}, profile.pe);
                if (picked != null) notifier.setProfile(profile.copyWith(pe: picked));
              },
            ),
          SettingsRow(
            icon: Icons.school_rounded,
            title: 'Я преподаватель',
            subtitle: 'Расписание всех ваших групп и отправка ДЗ студентам',
            onTap: () async {
              if (settings.teacherName != null) {
                await notifier.setRole(UserRole.teacher);
              } else {
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TeacherPickerScreen()));
              }
            },
          ),
        ]),

    ]);
  }
}

/// Цветовая тема, чёрный фон и цвета из обоев.
class LookPage extends ConsumerWidget {
  const LookPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return SettingsPage(title: 'Цвета и фон', children: [
        SettingsSection(children: [
          // Цветовая тема: наглядные карточки. Если включены цвета из обоев, они главнее
          if (!settings.useDynamicColor) PalettePicker(selected: settings.palette, amoled: settings.amoled, onSelected: notifier.setPalette),
          SettingsSwitch(
            icon: Icons.contrast_rounded,
            title: 'Чёрный фон',
            subtitle: 'Для тёмной темы: экран OLED экономит заряд, а карточки ярче выделяются',
            value: settings.amoled,
            onChanged: notifier.setAmoled,
          ),
          if (!kIsWeb)
            SettingsSwitch(
            icon: Icons.palette_rounded,
            title: 'Цвета из обоев',
            subtitle: 'Material You, Android 12 и новее. Выключено — фирменные цвета приложения',
            value: settings.useDynamicColor,
            onChanged: notifier.setUseDynamicColor,
          ),
        ]),
    ]);
  }
}

/// Свои названия и цвета предметов.
class SubjectsPage extends ConsumerWidget {
  const SubjectsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return SettingsPage(title: 'Предметы', children: [
        SettingsSection(children: [
          SettingsSwitch(
            icon: Icons.label_rounded,
            title: 'Свои названия и цвета',
            subtitle: 'Сокращайте длинные названия и выбирайте цвет для каждого предмета. Выключено — как в расписании',
            value: settings.customSubjects,
            onChanged: notifier.setCustomSubjects,
          ),
          SettingsRow(
            icon: Icons.color_lens_rounded,
            title: 'Настроить предметы',
            subtitle: settings.isTeacher
                ? 'Название и цвет каждого вашего предмета'
                : 'Название и цвет каждого предмета вашей группы',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SubjectsScreen())),
          ),
        ]),
    ]);
  }
}

/// «Староста и группа» у студента, «Преподаватель» у преподавателя.
class GroupPage extends ConsumerWidget {
  const GroupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final teacher = ref.watch(settingsProvider.select((s) => s.isTeacher));
    return SettingsPage(title: teacher ? 'Преподаватель' : 'Староста и группа', children: [teacher ? const _TeacherSection() : const _StarostaSection()]);
  }
}

/// Напоминания о парах и ДЗ.
class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return SettingsPage(title: 'Уведомления', children: [
        // В браузере (iPhone) запланировать уведомление нельзя — честно говорим об этом и подсказываем замену
        if (kIsWeb)
          const SettingsSection(children: [
            SettingsRow(
              icon: Icons.notifications_off_rounded,
              title: 'Напоминаний в браузере нет',
              subtitle: 'Браузер не умеет ставить напоминания о парах. Чтобы получать оповещения, подпишитесь на календарь: ссылка есть на сайте расписания',
            ),
          ])
        else
          SettingsSection(children: [
            SettingsRow(
              icon: Icons.notifications_rounded,
              title: 'Напоминание перед парой',
              value: settings.notifyBeforeMin == 0 ? 'Выключено' : 'За ${settings.notifyBeforeMin} мин',
              onTap: () async {
                final picked = await chooseSetting<int>(
                  context,
                  'Напоминание перед парой',
                  const {0: 'Выключено', 5: 'За 5 минут', 10: 'За 10 минут', 15: 'За 15 минут', 30: 'За 30 минут'},
                  const [0, 5, 10, 15, 30].contains(settings.notifyBeforeMin) ? settings.notifyBeforeMin : 10,
                );
                if (picked != null) notifier.setNotifyBeforeMin(picked);
              },
            ),
            SettingsSwitch(
              icon: Icons.assignment_late_rounded,
              title: 'Вечером напоминать о ДЗ',
              subtitle: 'В 19:00, если на завтра есть невыполненные задания',
              value: settings.eveningHomeworkReminder,
              onChanged: notifier.setEveningHomeworkReminder,
            ),
            if (ref.watch(notificationEnabledProvider).value == false)
              SettingsRow(
                icon: Icons.notifications_active_rounded,
                title: 'Разрешить уведомления',
                subtitle: 'Если уведомления не приходят — нажмите, чтобы разрешить их в системе',
                onTap: () async {
                  var allowed = false;
                  var opened = false;
                  try {
                    final gateway = ref.read(notificationGatewayProvider);
                    await gateway.init();
                    allowed = await gateway.requestPermission() || await gateway.areEnabled();
                    // Если окно с вопросом Android уже не показывает — сразу открываем страницу уведомлений приложения в настройках телефона
                    if (!allowed) opened = await gateway.openSystemSettings();
                  } catch (_) {}
                  if (!context.mounted) return;
                  ref.invalidate(notificationEnabledProvider);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(allowed
                        ? 'Уведомления разрешены'
                        : opened
                            ? 'Включите «Показывать уведомления» на открывшейся странице'
                            : 'Уведомления запрещены. Включите их в настройках телефона: Приложения → UniGraf → Уведомления'),
                  ));
                },
              ),
          ]),

    ]);
  }
}

/// Экспорт и импорт домашних заданий.
class HomeworkTransferPage extends ConsumerWidget {
  const HomeworkTransferPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsPage(title: 'Перенос ДЗ', children: [
        SettingsSection(children: [
          SettingsRow(
            icon: Icons.upload_rounded,
            title: 'Экспорт ДЗ',
            subtitle: 'Скопировать все ДЗ в буфер обмена — например, чтобы сохранить в заметках или отправить себе',
            onTap: () async {
              final items = await ref.read(homeworkRepositoryProvider).all();
              await Clipboard.setData(ClipboardData(text: exportHomework(items)));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Скопировано ДЗ: ${items.length}')));
            },
          ),
          SettingsRow(
            icon: Icons.download_rounded,
            title: 'Импорт ДЗ',
            subtitle: 'Вставить ДЗ, скопированные раньше (на новом телефоне)',
            onTap: () async {
              final clip = await Clipboard.getData(Clipboard.kTextPlain);
              String message;
              try {
                final added = await ref.read(homeworkRepositoryProvider).importItems(importHomework(clip?.text ?? ''));
                ref.invalidate(homeworkProvider);
                message = 'Добавлено ДЗ: $added';
              } on FormatException catch (e) {
                message = '${e.message}. Сначала скопируйте текст экспорта.';
              }
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
            },
          ),
        ]),
    ]);
  }
}

/// Версии приложения и расписания.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final appVer = ref.watch(appVersionProvider);
    final index = ref.watch(indexProvider).value;
    return SettingsPage(title: 'О приложении', children: [
        SettingsSection(children: [
          Padding(
            padding: const EdgeInsets.all(Gap.lg),
            child: Row(children: [
              const BrandMark(size: 56),
              const SizedBox(width: Gap.lg),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('UniGraf', style: theme.textTheme.titleMedium),
                  const SizedBox(height: Gap.xs),
                  Text(
                    '${appVer.isEmpty ? '' : 'Версия приложения: $appVer\n'}Версия расписания: ${index?.version.substring(0, 10) ?? '—'}\nБез аккаунтов и рекламы: домашка и правки хранятся только на вашем телефоне.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ]),
              ),
            ]),
          ),
        ]),
    ]);
  }
}

/// Выключатель правок старосты, ввод кода и управление для самого старосты.
class _StarostaSection extends ConsumerWidget {
  const _StarostaSection();

  Future<void> _enterCode(BuildContext context, WidgetRef ref) async {
    final container = ProviderScope.containerOf(context);
    final session = await showAppDialog<EditorSession>(context: context, builder: (_) => _CodeDialog(container: container));
    if (session == null || !context.mounted) return;
    await syncGroupShared(container);
    if (!context.mounted) return;
    final groupId = ref.read(settingsProvider).profile?.groupId;
    final title = ref.read(indexProvider).value?.findGroup(session.groupId)?.title ?? session.groupId;
    final other = groupId != session.groupId ? ' Чтобы редактировать, выберите эту группу в «Профиле».' : '';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Вы староста группы $title.$other')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final editor = ref.watch(editorProvider);
    final title = editor == null ? null : (ref.watch(indexProvider).value?.findGroup(editor.groupId)?.title ?? editor.groupId);

    return SettingsSection(children: [
      SettingsSwitch(
        icon: Icons.groups_rounded,
        title: 'Правки и ДЗ старосты',
        subtitle: 'Показывать то, что староста поменял и задал для всей группы',
        value: settings.showGroupData,
        onChanged: notifier.setShowGroupData,
      ),
      if (editor == null)
        SettingsRow(
          icon: Icons.admin_panel_settings_rounded,
          title: 'Я староста',
          subtitle: 'Ввести код, который вам выдали для вашей группы',
          onTap: () => _enterCode(context, ref),
        )
      else ...[
        SettingsRow(
          icon: Icons.verified_rounded,
          title: 'Вы староста: $title',
          subtitle: 'Нажмите на пару на экране «Сегодня» — там действия «Для всей группы». ДЗ для всех — в окне «Добавить ДЗ»',
        ),
        SettingsRow(
          icon: Icons.edit_note_rounded,
          title: 'Изменения для группы',
          subtitle: 'Что вы поменяли и задали для всех; можно удалить',
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GroupChangesScreen())),
        ),
        SettingsRow(
          icon: Icons.logout_rounded,
          title: 'Выйти из режима старосты',
          subtitle: 'На этом телефоне. Код можно будет ввести снова только после того, как его выдадут заново',
          onTap: () async {
            final ok = await showAppDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Выйти из режима старосты?'),
                content: const Text('Правки и ДЗ группы останутся, но менять их с этого телефона больше нельзя. Тот же код второй раз ввести не получится — понадобится новый.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Выйти')),
                ],
              ),
            );
            if (ok == true) await ref.read(editorProvider.notifier).clear();
          },
        ),
      ],
    ]);
  }
}

/// Окно ввода кода старосты.
class _CodeDialog extends StatefulWidget {
  const _CodeDialog({required this.container});
  final ProviderContainer container;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_code.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await GroupEditorActions.redeem(widget.container, _code.text);
      if (mounted) Navigator.of(context).pop(session);
    } on SharedApiException catch (e) {
      if (mounted) setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Код старосты'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Введите код, который вам выдали для вашей группы.'),
        const SizedBox(height: Gap.md),
        TextField(
          controller: _code,
          autofocus: true,
          enabled: !_busy,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: 'Код', errorText: _error, errorMaxLines: 3),
        ),
      ]),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Проверяем…' : 'Подтвердить')),
      ],
    );
  }
}

/// «Преподаватель»: ввод кода (чтобы отправлять ДЗ студентам) и выход из режима отправки.
class _TeacherSection extends ConsumerWidget {
  const _TeacherSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(teacherSessionProvider);
    final titles = {for (final f in ref.watch(indexProvider).value?.forms ?? const <FormInfo>[]) for (final g in f.groups) g.id: g.title};
    return SettingsSection(children: [
      if (session == null)
        SettingsRow(
          icon: Icons.vpn_key_rounded,
          title: 'Ввести код преподавателя',
          subtitle: 'С кодом можно отправлять ДЗ студентам. Код выдаёт автор приложения (unigraf95@gmail.com)',
          onTap: () async {
            final got = await showTeacherCodeDialog(context);
            if (got == null || !context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Код принят: ${got.teacher}. Вкладка «ДЗ» теперь отправляет задания студентам')));
          },
        )
      else ...[
        SettingsRow(
          icon: Icons.verified_rounded,
          title: 'Код принят: ${session.teacher}',
          subtitle: 'Групп, которым можно отправлять ДЗ: ${session.groups.length}'
              '${session.groups.isEmpty ? '' : ' (${session.groups.take(4).map((g) => titles[g] ?? g).join(', ')}${session.groups.length > 4 ? '…' : ''})'}',
        ),
        SettingsRow(
          icon: Icons.logout_rounded,
          title: 'Выйти из режима отправки',
          subtitle: 'На этом телефоне. Отправленные ДЗ останутся у студентов. Тот же код второй раз ввести не получится',
          onTap: () async {
            final ok = await showAppDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Выйти из режима отправки?'),
                content: const Text('Отправленные ДЗ останутся у студентов, но отправлять и менять их с этого телефона больше нельзя. Тот же код второй раз ввести не получится: понадобится новый.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Выйти')),
                ],
              ),
            );
            if (ok == true) await ref.read(teacherSessionProvider.notifier).clear();
          },
        ),
      ],
    ]);
  }
}
