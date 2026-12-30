// Карточка задания: круглая отметка, предмет, текст, срок и файлы. Общая для своих ДЗ, ДЗ старосты и преподавателей.
// Отметили «сделано»: галочка хлопает, разлетаются искры, по предмету проезжает зачёркивание, и только потом задание
// уходит в «Выполнено» — видно, что именно произошло.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/next_design.dart';
import '../../theme/subject_palette.dart';
import '../../theme/tokens.dart';
import '../common/surface_card.dart';
import '../common/word_fit_text.dart';

class HomeworkCard extends StatefulWidget {
  const HomeworkCard({
    super.key,
    required this.subject,
    required this.tone,
    required this.text,
    required this.due,
    required this.done,
    required this.onToggle,
    this.tags = const [],
    this.files,
    this.action,
  });

  final String subject;
  final SubjectTone tone;
  final String text;
  final String due; // «к 14 октября · практика»
  final bool done;

  /// Записать отметку. Вызывается, когда анимация уже показала, что произошло.
  final VoidCallback onToggle;
  final List<Widget> tags;
  final Widget? files;
  final Widget? action;

  @override
  State<HomeworkCard> createState() => _HomeworkCardState();
}

class _HomeworkCardState extends State<HomeworkCard> with SingleTickerProviderStateMixin {
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 620), value: 1);
  bool? _pending; // отметка уже на экране, но ещё не записана

  bool get _done => _pending ?? widget.done;

  @override
  void didUpdateWidget(HomeworkCard old) {
    super.didUpdateWidget(old);
    if (old.done != widget.done) _pending = null;
  }

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_pending != null) return;
    final done = !widget.done;
    done ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
    final save = widget.onToggle;
    if (MediaQuery.disableAnimationsOf(context)) return save();
    setState(() => _pending = done);
    if (done) _burst.forward(from: 0);
    // Запись не зависит от того, остался ли экран открытым
    Future<void>.delayed(Duration(milliseconds: done ? 480 : 160), save);
  }

  static final _pop = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.28).chain(CurveTween(curve: Curves.easeOut)), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 1.28, end: 1.0).chain(CurveTween(curve: Curves.easeOutBack)), weight: 75),
  ]);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tone = widget.tone;
    final muted = scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: SurfaceCard(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(left: Gap.xs, top: 2),
            child: Semantics(
              label: _done ? 'Выполнено. Нажмите, чтобы вернуть' : 'Отметить выполненным',
              child: CustomPaint(
                painter: _SparksPainter(_burst, [tone.accent, scheme.tertiary, scheme.primary]),
                child: ScaleTransition(
                  scale: _pop.animate(_burst),
                  child: Checkbox(
                    value: _done,
                    shape: const CircleBorder(),
                    side: BorderSide(color: tone.accent, width: 2),
                    activeColor: tone.accent,
                    onChanged: (_) => _toggle(),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(0, 14, widget.action == null ? Gap.lg : Gap.xs, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _StrikeText(widget.subject, done: _done, style: theme.textTheme.titleSmall?.copyWith(color: _done ? muted : tone.strong)),
                const SizedBox(height: Gap.xs),
                AnimatedDefaultTextStyle(
                  duration: Motion.of(context, Motion.base),
                  style: theme.textTheme.bodyLarge!.copyWith(color: _done ? muted : scheme.onSurface),
                  child: Text(widget.text),
                ),
                const SizedBox(height: Gap.sm),
                Wrap(spacing: 6, runSpacing: Gap.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Icon(Icons.event_rounded, size: 16, color: muted),
                  Text(widget.due, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                  ...widget.tags,
                ]),
                ?widget.files,
              ]),
            ),
          ),
          ?widget.action,
        ]),
      ),
    );
  }
}

/// Маленькая метка в карточке задания: «от старосты», «для БИ-25-1».
class HomeworkTag extends StatelessWidget {
  const HomeworkTag(this.text, {super.key, required this.background, required this.color});
  final String text;
  final Color background;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: 2),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color)),
      );
}

/// Текст, по которому слева направо проезжает зачёркивание.
class _StrikeText extends StatelessWidget {
  const _StrikeText(this.text, {required this.done, this.style});
  final String text;
  final bool done;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final struck = WordFitText(text, style: style?.copyWith(decoration: TextDecoration.lineThrough, decorationThickness: 2));
    final plain = WordFitText(text, style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: done ? 1 : 0),
      duration: Motion.of(context, const Duration(milliseconds: 340)),
      curve: Curves.easeInOutCubic,
      builder: (context, t, _) {
        if (t == 0) return plain;
        if (t == 1) return struck;
        return Stack(children: [plain, ClipRect(clipper: _LeftPart(t), child: struck)]);
      },
    );
  }
}

class _LeftPart extends CustomClipper<Rect> {
  const _LeftPart(this.part);
  final double part;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * part, size.height);

  @override
  bool shouldReclip(_LeftPart old) => old.part != part;
}

/// Искры вокруг отметки: восемь точек разлетаются и гаснут.
class _SparksPainter extends CustomPainter {
  _SparksPainter(this.progress, this.colors) : super(repaint: progress);
  final Animation<double> progress;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t == 0 || t == 1) return;
    final center = size.center(Offset.zero);
    final far = 12 + 14 * kEaseOutExpo.transform(t);
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4 + 0.35;
      final radius = (i.isEven ? 2.8 : 2.0) * (1 - t);
      canvas.drawCircle(center + Offset(math.cos(angle), math.sin(angle)) * (i.isEven ? far : far * 0.82), radius, Paint()..color = colors[i % colors.length]);
    }
  }

  @override
  bool shouldRepaint(_SparksPainter old) => false;
}
