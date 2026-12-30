// Элемент столбца, который переезжает на новое место плавно, а не прыжком. Задание отметили или удалили, и остальные
// карточки съезжаются сами. Ставится прямым потомком Column и обязательно с ключом, чтобы его можно было узнать
// на новом месте.

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import '../../theme/next_design.dart';

class Glide extends StatefulWidget {
  const Glide({required Key super.key, required this.child});
  final Widget child;

  @override
  State<Glide> createState() => _GlideState();
}

class _GlideState extends State<Glide> with SingleTickerProviderStateMixin {
  /// На сколько точек элемент ещё не доехал до своего места.
  late final AnimationController _shift = AnimationController.unbounded(vsync: this, value: 0);

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _GlideBox(shift: _shift, enabled: !MediaQuery.disableAnimationsOf(context), child: widget.child);
}

class _GlideBox extends SingleChildRenderObjectWidget {
  const _GlideBox({required this.shift, required this.enabled, required super.child});
  final AnimationController shift;
  final bool enabled;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlide(shift, enabled);

  @override
  void updateRenderObject(BuildContext context, _RenderGlide renderObject) => renderObject.enabled = enabled;
}

class _RenderGlide extends RenderProxyBox {
  _RenderGlide(this._controller, this.enabled);
  final AnimationController _controller;
  bool enabled;

  double? _top; // где элемент стоял в столбце в прошлый раз
  double? _width;
  double? _jump; // сдвиг, с которого начнётся движение (до запуска анимации в конце кадра)

  double get _shift => _jump ?? _controller.value;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(markNeedsPaint);
    _controller.addStatusListener(_onStatus);
  }

  @override
  void detach() {
    _controller.removeListener(markNeedsPaint);
    _controller.removeStatusListener(_onStatus);
    super.detach();
  }

  // Доехали: скринридеру нужно новое место карточки
  void _onStatus(AnimationStatus status) {
    if (!status.isAnimating) markNeedsSemanticsUpdate();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Новое место известно только здесь: столбец уже расставил всех. Рисуем пока на старом и пускаем пружину
    final top = (parentData! as BoxParentData).offset.dy;
    final moved = _top != null && _top != top && _width == size.width;
    if (moved && enabled) {
      final first = _jump == null;
      _jump = _top! + _shift - top;
      if (first) WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
    _top = top;
    _width = size.width;
    super.paint(context, offset.translate(0, _shift));
  }

  void _start() {
    final from = _jump;
    _jump = null;
    if (from == null || !attached) return;
    final velocity = _controller.isAnimating ? _controller.velocity : 0.0;
    _controller.value = from;
    _controller.animateWith(SpringSimulation(kGlideSpring, from, 0, velocity, snapToEnd: true));
  }

  // Нажатие достаётся той карточке, которую человек видит под пальцем, даже если она ещё едет
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
        offset: Offset(0, _shift),
        position: position,
        hitTest: (result, position) => super.hitTest(result, position: position),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.translateByDouble(0, _shift, 0, 1);
}
