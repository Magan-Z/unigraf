// Движение: кривые, пружины и время анимаций, общие для всех экранов. Правила простые:
//  • то, что появляется, быстро стартует и мягко останавливается (kEaseOutExpo);
//  • то, что переезжает за пальцем или по нажатию, движется пружиной: её можно перехватить на полпути;
//  • ничего не крутится бесконечно: на экране расписания это только тратило бы батарею.

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// Пометка «Тестовый вид» в настройках: только у специальной тестовой сборки (NEXT_BADGE=true).
const bool kTestBadge = bool.fromEnvironment('NEXT_BADGE');

/// Уверенное торможение (быстрый старт, очень мягкая остановка): для появления элементов.
const Curve kEaseOutExpo = Cubic(0.16, 1, 0.3, 1);

/// Как выезжают окна снизу в iOS: сразу откликаются и долго, мягко доезжают.
const Curve kSheetCurve = Cubic(0.32, 0.72, 0, 1);
const AnimationStyle kSheetMotion = AnimationStyle(
  curve: kSheetCurve,
  duration: Duration(milliseconds: 380),
  reverseCurve: Curves.easeOutCubic,
  reverseDuration: Duration(milliseconds: 220),
);

/// Пружина выделения (линза в нижней панели, кружок дня): лёгкий, едва заметный перелёт.
final SpringDescription kGlideSpring = SpringDescription.withDurationAndBounce(duration: const Duration(milliseconds: 420), bounce: 0.18);

/// Пружина «за пальцем»: догоняет палец без отскока.
final SpringDescription kFollowSpring = SpringDescription.withDurationAndBounce(duration: const Duration(milliseconds: 180));

/// Едет к [target] пружиной из текущего места и с текущей скоростью, поэтому перехват на полпути не даёт рывка.
void springTo(AnimationController controller, double target, {SpringDescription? spring}) {
  controller.animateWith(SpringSimulation(spring ?? kGlideSpring, controller.value, target, controller.velocity, snapToEnd: true));
}
