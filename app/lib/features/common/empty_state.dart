// Общий вид пустого экрана и подсказок под полем поиска.

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'illustrations.dart';
import 'reveal.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    this.icon,
    this.illustration,
    required this.title,
    this.subtitle,
    this.action,
    this.index = 0,
  }) : assert(icon != null || illustration != null);

  final IconData? icon;
  final IllustrationKind? illustration;
  final String title;
  final String? subtitle;
  final Widget? action;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    final compact = MediaQuery.sizeOf(context).height < 700 || largeText;
    final day = illustration == IllustrationKind.freeDay || illustration == IllustrationKind.holiday;
    final content = Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: Gap.lg, vertical: day || compact ? Gap.sm : Gap.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 368),
          child: Reveal(
            index: index,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (illustration != null)
                  // Рисунок один раз мягко «встаёт» на место: чуть перелетает и успокаивается
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.84, end: 1),
                    duration: Motion.of(context, const Duration(milliseconds: 640)),
                    curve: Curves.easeOutBack,
                    builder: (context, v, child) => Transform.scale(scale: v, alignment: Alignment.bottomCenter, child: child),
                    child: Illustration(
                      illustration!,
                      width: largeText
                          ? 104
                          : compact
                          ? 144
                          : 192,
                    ),
                  )
                else
                  ExcludeSemantics(
                    child: CircleAvatar(
                      radius: 40,
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(icon, size: 40, color: scheme.onPrimaryContainer),
                    ),
                  ),
                const SizedBox(height: Gap.md),
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: largeText
                        ? theme.textTheme.titleMedium
                        : compact
                        ? theme.textTheme.titleLarge
                        : theme.textTheme.headlineSmall,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: Gap.sm),
                  Text(
                    subtitle!,
                    textAlign: TextAlign.center,
                    style: (compact ? theme.textTheme.bodyMedium : theme.textTheme.bodyLarge)?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (action != null) ...[SizedBox(height: compact ? Gap.md : Gap.xl), action!],
              ],
            ),
          ),
        ),
      ),
    );

    // В списке прокруткой управляет сам список. На отдельном экране
    // оставляем место под плавающей панелью и кнопкой добавления ДЗ.
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedHeight) return content;
        final bottom = MediaQuery.paddingOf(context).bottom;
        final inset = bottom > 0 && box.maxHeight > MediaQuery.sizeOf(context).height * 0.8
            ? bottom + (illustration == IllustrationKind.noHomework ? 72 : 0)
            : 0.0;
        return SingleChildScrollView(
          padding: EdgeInsets.only(bottom: inset),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: (box.maxHeight - inset).clamp(0, box.maxHeight)),
            child: content,
          ),
        );
      },
    );
  }
}
