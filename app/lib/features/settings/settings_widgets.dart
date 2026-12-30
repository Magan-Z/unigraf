// Общие детали «Настроек»: белая карточка со строками, строка с переключателем, выбор из списка и вложенная страница.

import 'package:flutter/material.dart';

import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import '../common/reveal.dart';
import '../common/surface_card.dart';

/// Нижнее окно со списком вариантов (радиокнопки). Возвращает выбранное значение или null.
Future<T?> chooseSetting<T>(BuildContext context, String title, Map<T, String> options, T current) {
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: kSheetMotion,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.sm),
            child: Text(title, style: Theme.of(sheetContext).textTheme.titleLarge),
          ),
          RadioGroup<T>(
            groupValue: current,
            onChanged: (v) => Navigator.of(sheetContext).pop(v),
            child: Column(children: [
              for (final entry in options.entries) RadioListTile<T>(value: entry.key, title: Text(entry.value)),
            ]),
          ),
          const SizedBox(height: Gap.sm),
        ]),
      ),
    ),
  );
}

/// Вложенная страница настроек: заголовок со стрелкой «назад» и содержимое.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  static Future<void> open(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView(
          padding: EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl + MediaQuery.paddingOf(context).bottom),
          children: [for (final (i, child) in children.indexed) Reveal(index: i, child: child)],
        ),
      );
}

/// Раздел: белая карточка со строками, сверху при желании подпись.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.sm, Gap.xs, Gap.sm, Gap.sm),
            child: Text(title!, style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        SurfaceCard(
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(indent: Gap.lg + 40 + Gap.md, endIndent: Gap.lg, color: scheme.outlineVariant.withValues(alpha: 0.6)),
              children[i],
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Плашка со значком слева — единый «ключ» всех строк.
class _IconBadge extends StatelessWidget {
  const _IconBadge(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(Radii.sm)),
        child: Icon(icon, size: 22, color: scheme.onPrimaryContainer),
      ),
    );
  }
}

/// Строка настройки. [value] — текущее значение: справа, а при крупном шрифте под названием, чтобы не сжимать его.
class SettingsRow extends StatelessWidget {
  const SettingsRow({super.key, required this.icon, required this.title, this.subtitle, this.value, this.onTap});
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.md),
          child: Row(children: [
            _IconBadge(icon),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontSize: 16)),
                if (value != null && large) Padding(padding: const EdgeInsets.only(top: 2), child: Text(value!, style: valueStyle)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
              ]),
            ),
            if (value != null && !large) ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Padding(padding: const EdgeInsets.only(left: Gap.sm), child: Text(value!, textAlign: TextAlign.end, style: valueStyle)),
              ),
            if (onTap != null) Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}


class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({super.key, required this.icon, required this.title, this.subtitle, required this.value, required this.onChanged});
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: InkWell(
        onTap: () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.md),
            child: Row(children: [
              _IconBadge(icon),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: theme.textTheme.titleSmall?.copyWith(fontSize: 16)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ),
                ]),
              ),
              const SizedBox(width: Gap.sm),
              Switch(value: value, onChanged: onChanged),
            ]),
          ),
        ),
      ),
    );
  }
}
