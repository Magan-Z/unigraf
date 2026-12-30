// Первый запуск: форма → курс → группа → подгруппа → физ-ра. Без регистрации, ~10 секунд.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_state.dart';
import '../../domain/models.dart';
import '../../theme/tokens.dart';
import '../common/brand_mark.dart';
import '../common/illustrations.dart';
import '../common/reveal.dart';
import '../common/sliding_segments.dart';
import '../common/surface_card.dart';
import '../../domain/teacher.dart';
import '../teacher/teacher_picker.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.changing = false});

  /// true — экран открыт из настроек (смена группы), можно вернуться назад.
  final bool changing;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  FormInfo? _form;
  int? _course;
  GroupInfo? _group;
  int? _subgroup;
  late UserRole _role = ref.read(settingsProvider).role; // кто вы: студент или преподаватель

  // Ключи шагов: после выбора список сам подкручивается, чтобы следующий шаг был виден целиком
  final _courseKey = GlobalKey();
  final _groupKey = GlobalKey();
  final _subgroupKey = GlobalKey();
  final _peKey = GlobalKey();

  /// Плавно показывает новый шаг (прокрутка минимальная: только если он ниже края экрана).
  void _reveal(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        duration: Motion.of(context, const Duration(milliseconds: 350)),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Future<void> _finish(PeChoice pe) async {
    await ref
        .read(settingsProvider.notifier)
        .setProfile(UserProfile(formCode: _form!.code, groupId: _group!.id, subgroup: _subgroup ?? 1, pe: pe));
    if (widget.changing && mounted) Navigator.of(context).pop();
  }

  void _afterSubgroup(GroupInfo group) {
    // Если у группы физ-ра делится на юношей и девушек — спрашиваем, иначе готово
    if (!group.hasGenderedPe) _finish(PeChoice.both);
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(indexProvider);
    return Scaffold(
      appBar: widget.changing ? AppBar(title: const Text('Выбор группы')) : null,
      body: SafeArea(
        child: index.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Не удалось загрузить список групп:\n$e', textAlign: TextAlign.center)),
          data: _body,
        ),
      ),
    );
  }

  Widget _body(ScheduleIndex index) {
    final theme = Theme.of(context);
    final form = _form;
    final course = _course;
    final group = _group;

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.xl),
      children: [
        if (!widget.changing) ...[
          const Reveal(index: 0, child: _Welcome()),
          const SizedBox(height: Gap.xl),
          Reveal(
            index: 1,
            child: SlidingSegments<UserRole>(
              proportional: MediaQuery.textScalerOf(context).scale(16) > 22,
              segments: const [Segment(UserRole.student, 'Я студент'), Segment(UserRole.teacher, 'Я преподаватель')],
              selected: _role,
              onChanged: (r) => setState(() => _role = r),
            ),
          ),
          const SizedBox(height: Gap.xl),
          Reveal(
            index: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _role == UserRole.teacher
                        ? 'Найдите себя в списке — это займёт несколько секунд'
                        : 'Выберите свою группу — это займёт несколько секунд',
                    style: theme.textTheme.titleMedium,
                  ),
                  if (_role == UserRole.teacher)
                    Padding(
                      padding: const EdgeInsets.only(top: Gap.xs),
                      child: Text(
                        'Увидите свои пары во всех группах. Чтобы отправлять ДЗ студентам, понадобится код преподавателя (позже, в настройках).',
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.lg),
        ],
        if (!widget.changing && _role == UserRole.teacher)
          TeacherPicker(onPicked: (name) => ref.read(settingsProvider.notifier).setTeacher(name))
        else ...[
          Reveal(
            index: 3,
            child: _Step(
              title: 'Форма обучения',
              choices: [
                for (final f in index.forms)
                  _Choice(
                    f.title,
                    selected: f == form,
                    onTap: () {
                      setState(() {
                        _form = f;
                        _course = null;
                        _group = null;
                        _subgroup = null;
                      });
                      _reveal(_courseKey);
                    },
                  ),
              ],
            ),
          ),
          if (form != null)
            _Step(
              key: _courseKey,
              title: 'Курс',
              choices: [
                for (final c in ({for (final g in form.groups) g.course}.toList()..sort()))
                  _Choice(
                    '$c курс',
                    selected: c == course,
                    onTap: () {
                      setState(() {
                        _course = c;
                        _group = null;
                        _subgroup = null;
                      });
                      _reveal(_groupKey);
                    },
                  ),
              ],
            ),
          if (form != null && course != null)
            _Step(
              key: _groupKey,
              title: 'Группа',
              choices: [
                for (final g in form.groups.where((g) => g.course == course))
                  _Choice(
                    g.title,
                    selected: g == group,
                    onTap: () {
                      setState(() {
                        _group = g;
                        _subgroup = g.subgroups.length == 1 ? 1 : null;
                      });
                      if (g.subgroups.length == 1) _afterSubgroup(g);
                      _reveal(g.subgroups.length == 1 ? _peKey : _subgroupKey);
                    },
                  ),
              ],
            ),
          if (group != null && group.subgroups.length > 1)
            _Step(
              key: _subgroupKey,
              title: 'Подгруппа',
              hint: 'Подгруппа 1 — левый столбец группы в таблице расписания.',
              choices: [
                for (final s in group.subgroups)
                  _Choice(
                    s.label,
                    selected: s.n == _subgroup,
                    onTap: () {
                      setState(() => _subgroup = s.n);
                      _afterSubgroup(group);
                      _reveal(_peKey);
                    },
                  ),
              ],
            ),
          if (group != null && group.hasGenderedPe && _subgroup != null)
            _Step(
              key: _peKey,
              title: 'Физкультура',
              hint: 'У вашей группы физкультура отдельно у юношей и у девушек.',
              choices: [for (final p in PeChoice.values) _Choice(p.title, selected: false, onTap: () => _finish(p))],
            ),
        ],
      ],
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compact = MediaQuery.textScalerOf(context).scale(16) > 22 || MediaQuery.sizeOf(context).height < 700;
    return Column(
      children: [
        Illustration(IllustrationKind.welcome, width: compact ? 144 : 224),
        const SizedBox(height: Gap.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const BrandMark(size: 48),
            const SizedBox(width: Gap.sm),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'UniGraf',
                  style: (compact ? theme.textTheme.headlineMedium : theme.textTheme.displaySmall)?.copyWith(
                    color: scheme.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.md),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            'Расписание всего института в телефоне: пары, аудитории, домашка и напоминания. Без регистрации.',
            textAlign: TextAlign.center,
            style: (compact ? theme.textTheme.bodyMedium : theme.textTheme.bodyLarge)?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _Choice {
  const _Choice(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
}

class _Step extends StatelessWidget {
  const _Step({super.key, required this.title, required this.choices, this.hint});
  final String title;
  final String? hint;
  final List<_Choice> choices;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: SurfaceCard(
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary, letterSpacing: 1.2),
              ),
              const SizedBox(height: Gap.md),
              Wrap(
                spacing: Gap.sm,
                runSpacing: Gap.sm,
                children: [
                  for (final c in choices)
                    ChoiceChip(
                      label: Text(c.label),
                      side: BorderSide.none,
                      backgroundColor: scheme.surfaceContainer,
                      selectedColor: scheme.primary,
                      labelStyle: theme.textTheme.labelLarge?.copyWith(
                        color: c.selected ? scheme.onPrimary : scheme.onSurface,
                      ),
                      selected: c.selected,
                      onSelected: (_) => c.onTap(),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      showCheckmark: false,
                      padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: Gap.sm),
                    ),
                ],
              ),
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.only(top: Gap.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16, color: scheme.onSurfaceVariant),
                      const SizedBox(width: Gap.sm),
                      Expanded(
                        child: Text(hint!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
