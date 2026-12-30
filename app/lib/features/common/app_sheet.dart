// Окно снизу, которое вырастает из того, чего коснулись: карточка пары раскрывается в меню, кнопка «Добавить ДЗ» — в окно
// задания, а при закрытии всё складывается обратно на своё место. Так видно, к чему относится окно и куда оно делось.
//
// Устроено так: само окно — обычный showModalBottomSheet (жесты, «назад», чтение с экрана работают как всегда), а превращение
// рисует [_RenderMorph]: он не меняет размеры и раскладку, только показывает окно в другом месте и вырезает из него нужный кусок.
// Поэтому содержимое не пересобирается на каждом кадре. Чего здесь намеренно нет (из-за этого открытие дёргалось):
//  • масштаба у содержимого: буквы под каждый новый размер рисуются заново, а в конце «перещёлкивают» на место;
//  • полупрозрачных слоёв: содержимое проявляется из-под заливки цветом окна;
//  • разных углов: нижние скругления всегда есть, просто у раскрытого окна они за краем экрана.
//
// Если коснулись не [MorphSource], окно потянули пальцем или в системе выключены анимации — оно просто выезжает и уезжает вниз.

import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../../theme/next_design.dart';
import '../../theme/tokens.dart';
import 'surface_card.dart';

const _growTime = Duration(milliseconds: 400);

/// Быстрый отклик и мягкая остановка, но без долгого «доползания» последних пикселей.
const _growCurve = Cubic(0.25, 0.8, 0.3, 1);

/// Превращение чуть дольше обычного выезда: проходит больший путь. Закрытие заметно быстрее.
const _morphMotion = AnimationStyle(
  curve: kSheetCurve,
  duration: _growTime,
  reverseCurve: Curves.easeOutCubic,
  reverseDuration: Duration(milliseconds: 300),
);

/// Окно снизу в едином виде: цвет, скругление, полоска-ручка. [tint] — лёгкий отсвет сверху (цвет предмета).
Future<T?> showAppSheet<T>(BuildContext context, {required WidgetBuilder builder, Color? tint}) {
  final still = MediaQuery.disableAnimationsOf(context);
  final source = still ? null : _MorphSourceState._takeTouched();
  final image = source?._snapshot();
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: source == null ? kSheetMotion : _morphMotion,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false, // ручка своя, внутри окна: она должна расти вместе с ним
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => _SheetFrame(source: source, image: image, tint: tint, child: Builder(builder: builder)),
  );
}

/// То, из чего может вырасти окно: карточка пары, строка недели, кнопка. Запоминает последнее касание, поэтому вызывать
/// [showAppSheet] можно как обычно, ничего не передавая.
class MorphSource extends StatefulWidget {
  const MorphSource({super.key, required this.child, this.radius = Radii.lg + 2, this.color});

  final Widget child;
  final double radius;

  /// Цвет самой карточки или кнопки (по умолчанию — цвет карточек): из него перетекает цвет окна.
  final Color? color;

  @override
  State<MorphSource> createState() => _MorphSourceState();
}

class _MorphSourceState extends State<MorphSource> {
  static _MorphSourceState? _touched;
  static int? _pointer;
  static final Stopwatch _since = Stopwatch();

  /// То, чего только что коснулись (долгое нажатие тоже успевает). Нажали с клавиатуры или из чтения с экрана — null.
  static _MorphSourceState? _takeTouched() {
    final it = _touched;
    _touched = null;
    return it != null && it.mounted && _since.elapsedMilliseconds < 1500 ? it : null;
  }

  final _boundary = GlobalKey();
  bool _hidden = false;

  void _touch(PointerDownEvent event) {
    // Значок внутри карточки узнаёт о касании раньше неё: карточка не должна его перебить
    if (_pointer == event.pointer && _touched != null) return;
    _touched = this;
    _pointer = event.pointer;
    _since
      ..reset()
      ..start();
  }

  @override
  void dispose() {
    if (identical(_touched, this)) _touched = null;
    super.dispose();
  }

  RenderRepaintBoundary? get _box {
    final box = _boundary.currentContext?.findRenderObject();
    return box is RenderRepaintBoundary && box.attached && box.hasSize && !box.size.isEmpty ? box : null;
  }

  /// Место на экране; null — уже не на экране (пару отменили, список прокрутили).
  Rect? _rect() {
    if (!mounted) return null;
    final box = _box;
    if (box == null) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.overlaps(Offset.zero & MediaQuery.sizeOf(context)) ? rect : null;
  }

  /// Снимок: растворяется в первые мгновения, пока под ним проявляется окно.
  ui.Image? _snapshot() {
    try {
      return _box?.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (_) {
      return null; // без снимка окно вырастет из пустой карточки, это тоже нормально
    }
  }

  void _hide(bool value) {
    if (!mounted || _hidden == value) return;
    _hidden = value;
    final object = context.findRenderObject();
    if (object is _RenderHideable) object.hidden = value;
  }

  @override
  Widget build(BuildContext context) => _Hideable(
        hidden: _hidden,
        child: Listener(onPointerDown: _touch, child: RepaintBoundary(key: _boundary, child: widget.child)),
      );
}

/// Не рисует содержимое, пока оно «превратилось» в окно. Место, нажатия и чтение с экрана остаются.
class _Hideable extends SingleChildRenderObjectWidget {
  const _Hideable({required this.hidden, super.child});
  final bool hidden;

  @override
  _RenderHideable createRenderObject(BuildContext context) => _RenderHideable(hidden);

  @override
  void updateRenderObject(BuildContext context, _RenderHideable object) => object.hidden = hidden;
}

class _RenderHideable extends RenderProxyBox {
  _RenderHideable(this._hidden);
  bool _hidden;
  set hidden(bool value) {
    if (value == _hidden) return;
    _hidden = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_hidden) super.paint(context, offset);
  }
}

/// Рамка окна: ручка, отсвет и превращение.
class _SheetFrame extends StatefulWidget {
  const _SheetFrame({required this.source, required this.image, required this.tint, required this.child});
  final _MorphSourceState? source;
  final ui.Image? image;
  final Color? tint;
  final Widget child;

  @override
  State<_SheetFrame> createState() => _SheetFrameState();
}

/// Что сейчас происходит с окном.
enum _Phase { growing, open, folding, sliding }

class _SheetFrameState extends State<_SheetFrame> with SingleTickerProviderStateMixin {
  late final Animation<double> _route;
  late _Phase _phase;
  Rect? _origin;
  double _last = 0;

  /// Свои часы раскрытия. Первый кадр окна тяжёлый (строится всё меню), и обычная анимация за это время ушла бы вперёд:
  /// заминка, а потом прыжок. Эти часы за один кадр не продвигаются дальше, чем на обычный кадр.
  final _grown = ValueNotifier<double>(0);
  late final Ticker _clock = createTicker(_advance);
  Duration _before = Duration.zero;
  int _frames = 0;
  double _foldFrom = 1; // доля раскрытия, с которой начали складывать
  double _foldValue = 1; // и значение анимации в этот миг
  bool _ready = false;
  ColorScheme? _scheme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scheme = Theme.of(context).colorScheme;
    final recolored = _scheme != null && _scheme != scheme;
    _scheme = scheme;
    // В окне выбрали другую тему: снимок карточки остался в прежних цветах, поэтому складывать окно в него нельзя
    if (recolored && _phase != _Phase.sliding) _slide();
    if (_ready) return;
    _ready = true;
    _origin = widget.source?._rect();
    _phase = _origin == null ? _Phase.sliding : _Phase.growing;
    if (_phase == _Phase.growing) {
      widget.source!._hide(true);
      _clock.start();
    }
    _route = ModalRoute.of(context)!.animation!
      ..addListener(_tick)
      ..addStatusListener(_status);
  }

  void _advance(Duration elapsed) {
    final step = (elapsed - _before).inMicroseconds;
    _before = elapsed;
    final most = _frames++ < 4 ? 17000 : 34000;
    _grown.value = math.min(1, _grown.value + math.min(step, most) / _growTime.inMicroseconds);
    if (_grown.value < 1) return;
    _clock.stop();
    if (_phase == _Phase.growing) _phase = _Phase.open;
  }

  @override
  void dispose() {
    _clock.dispose();
    _grown.dispose();
    _route
      ..removeListener(_tick)
      ..removeStatusListener(_status);
    widget.source?._hide(false);
    widget.image?.dispose();
    super.dispose();
  }

  /// Раскрытие от 0 (карточка) до 1 (окно); null — окно стоит или едет само, превращения нет.
  double? _progress() => switch (_phase) {
        _Phase.growing => _growCurve.transform(_grown.value),
        _Phase.folding => _foldFrom * (1 - kSheetCurve.transform((1 - _route.value / _foldValue).clamp(0, 1))),
        _Phase.open || _Phase.sliding => null,
      };

  void _tick() {
    final value = _route.value;
    // Значение пошло назад, а окно никто не закрывал: его потянули пальцем. Дальше оно едет за пальцем, карточка — на месте
    if (_route.status == AnimationStatus.forward && value < _last && _phase != _Phase.sliding) _slide();
    _last = value;
  }

  void _slide() {
    if (_clock.isActive) _clock.stop();
    _phase = _Phase.sliding;
    widget.source?._hide(false);
  }

  void _status(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.completed:
        // Потянули и отпустили: окно вернулось на место
        if (widget.source != null && _phase == _Phase.sliding) _phase = _Phase.open;
      case AnimationStatus.reverse:
        if (_phase != _Phase.open && _phase != _Phase.growing) return;
        final back = widget.source?._rect(); // список под окном мог сдвинуться
        if (back == null) return _slide();
        _foldFrom = _phase == _Phase.open ? 1 : _progress()!;
        _foldValue = _route.value;
        _origin = back;
        _phase = _Phase.folding;
        _clock.stop();
        widget.source!._hide(true);
      case AnimationStatus.dismissed:
        widget.source?._hide(false);
      case AnimationStatus.forward:
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = theme.bottomSheetTheme.backgroundColor ?? scheme.surface;
    final tint = widget.tint;
    return _Morph(
      motion: Listenable.merge([_route, _grown]),
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
      progress: _progress,
      origin: () => _origin!,
      image: widget.image,
      bottom: MediaQuery.sizeOf(context).height,
      color: color,
      sourceColor: widget.source?.widget.color ?? cardColor(scheme),
      sourceRadius: widget.source?.widget.radius ?? 0,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: tint == null
                ? null
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: const Alignment(0, 0.1),
                    colors: [Color.alphaBlend(tint, color), color],
                  ),
          ),
          // Самое высокое окно не доходит до верха: видно, что под ним остался прежний экран
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - MediaQuery.viewPaddingOf(context).top - Gap.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _Handle(),
              Flexible(child: widget.child),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Полоска сверху: за неё окно тянут вниз.
class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Semantics(
        label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        container: true,
        button: true,
        onTap: () => Navigator.of(context).maybePop(),
        child: SizedBox(
          height: 30,
          child: Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.32), borderRadius: BorderRadius.circular(2)),
            ),
          ),
        ),
      );
}

class _Morph extends SingleChildRenderObjectWidget {
  const _Morph({
    required this.motion,
    required this.pixelRatio,
    required this.progress,
    required this.origin,
    required this.image,
    required this.bottom,
    required this.color,
    required this.sourceColor,
    required this.sourceRadius,
    super.child,
  });

  final Listenable motion;
  final double pixelRatio;
  final double? Function() progress;
  final Rect Function() origin;
  final ui.Image? image;

  /// Нижний край экрана: к нему прижато раскрытое окно.
  final double bottom;
  final Color color;
  final Color sourceColor;
  final double sourceRadius;

  @override
  _RenderMorph createRenderObject(BuildContext context) => _RenderMorph(this);

  @override
  void updateRenderObject(BuildContext context, _RenderMorph object) => object.config = this;
}

class _RenderMorph extends RenderProxyBox {
  _RenderMorph(this._config);
  _Morph _config;
  set config(_Morph value) {
    if (attached && value.motion != _config.motion) {
      _config.motion.removeListener(markNeedsPaint);
      value.motion.addListener(markNeedsPaint);
    }
    _config = value;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipRRectLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _config.motion.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _config.motion.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  static double _between(double t, double from, double to) => ((t - from) / (to - from)).clamp(0, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    final t = _config.progress();
    if (t == null || t >= 1) {
      final shape = RRect.fromRectAndRadius(offset & Size(size.width, size.height + Radii.xl), const Radius.circular(Radii.xl));
      context.canvas.drawRRect(shape, Paint()..color = _config.color);
      _clip.layer = context.pushClipRRect(needsCompositing, offset, Offset.zero & size, shape.shift(-offset), super.paint, oldLayer: _clip.layer);
      return;
    }

    // Окно уже едет снизу вверх само, поэтому рисуем его не там, где оно сейчас, а относительно экрана
    final here = localToGlobal(Offset.zero);
    final target = Rect.fromLTWH(here.dx, _config.bottom - size.height, size.width, size.height + Radii.xl);
    final at = Rect.lerp(_config.origin(), target, t)!;
    // Ровно по точкам экрана: иначе буквы и плашки округляются по-разному и дрожат относительно друг друга
    final rect = Rect.fromLTRB(_snap(at.left), _snap(at.top), _snap(at.right), _snap(at.bottom)).shift(offset - here);
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(lerpDouble(_config.sourceRadius, Radii.xl, t)!));
    final fill = Color.lerp(_config.sourceColor, _config.color, _between(t, 0, 0.55))!;

    final shadow = 1 - _between(t, 0, 0.6);
    if (shadow > 0) {
      context.canvas.drawRRect(
        shape.shift(const Offset(0, 6)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.12 * shadow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }
    context.canvas.drawRRect(shape, Paint()..color = fill);

    final seen = Curves.easeOut.transform(_between(t, 0.2, 0.62)); // насколько проявилось содержимое
    // Содержимое сразу в полном размере и по середине растущего окна: растёт только вырез
    final content = Offset(_snap(at.center.dx - size.width / 2), _snap(at.top)) + offset - here;
    _clip.layer = context.pushClipRRect(needsCompositing, Offset.zero, rect, shape, (context, _) {
      if (seen > 0) super.paint(context, content);
      // Вместо полупрозрачного слоя — заливка цветом окна поверх: на вид то же самое, а стоит гораздо дешевле
      if (seen < 1) context.canvas.drawRect(rect, Paint()..color = fill.withValues(alpha: 1 - seen));
      final image = _config.image;
      final left = 1 - _between(t, 0, 0.22); // сколько осталось от карточки
      if (image != null && left > 0) {
        final height = rect.width * image.height / image.width;
        context.canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          rect.topLeft & Size(rect.width, height),
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, left)
            ..filterQuality = FilterQuality.medium,
        );
      }
    }, oldLayer: _clip.layer);
  }

  double _snap(double value) => (value * _config.pixelRatio).roundToDouble() / _config.pixelRatio;
}
