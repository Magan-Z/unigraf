// Окно посередине экрана. Появляется, чуть вырастая навстречу (обычное окно Material просто проявляется), уходит быстрее.

import 'package:flutter/material.dart';

import '../../theme/next_design.dart';

Future<T?> showAppDialog<T>({required BuildContext context, required WidgetBuilder builder}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(_AppDialogRoute<T>(
    context: context,
    builder: builder,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierColor: Colors.black54,
    traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
    animationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 280),
      curve: Interval(0, 0.6, curve: Curves.easeOut),
      reverseCurve: Curves.easeOut,
    ),
  ));
}

class _AppDialogRoute<T> extends DialogRoute<T> {
  _AppDialogRoute({required super.context, required super.builder, super.themes, super.barrierColor, super.traversalEdgeBehavior, super.animationStyle});

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 160);

  static final _grow = Tween(begin: 0.92, end: 1.0).chain(CurveTween(curve: kEaseOutExpo));
  static final _shrink = Tween(begin: 0.96, end: 1.0);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) => super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) => Transform.scale(
            scale: (animation.status == AnimationStatus.reverse ? _shrink : _grow).evaluate(animation),
            child: child,
          ),
        ),
      );
}
