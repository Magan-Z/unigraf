// «Табличка на двери»: номер аудитории на мягком фоне цвета предмета. Это главный элемент карточки,
// поэтому читается с первого взгляда. Нестандартные места («3 корпус», «читальный зал») пишутся мельче.

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/subject_palette.dart';
import '../../theme/tokens.dart';

class RoomPlate extends StatelessWidget {
  const RoomPlate({super.key, required this.room, required this.tone, this.size = 24, this.pop = false});

  final String room;
  final SubjectTone tone;

  /// Размер цифр. Для длинных названий уменьшается сам.
  final double size;

  /// true — при появлении табличка «выскакивает» (небольшой рывок вперёд): так подчёркивается, что аудитория изменена.
  final bool pop;

  @override
  Widget build(BuildContext context) {
    final isPlainNumber = room.length <= 6;
    final fontSize = isPlainNumber ? size : size * 0.62;
    // Предел ширины растёт вместе со шрифтом: при крупном «3 корпус» обрезался до «3 корп…»
    final plate = ConstrainedBox(
      constraints: BoxConstraints(minWidth: 60, maxWidth: isPlainNumber ? double.infinity : MediaQuery.textScalerOf(context).scale(110)),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isPlainNumber ? Gap.md : Gap.sm, vertical: 9),
        decoration: BoxDecoration(color: tone.container, borderRadius: BorderRadius.circular(Radii.md - 2)),
        child: Text(
          room,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: roomTextStyle(fontSize, color: tone.strong),
        ),
      ),
    );
    final duration = Motion.of(context, const Duration(milliseconds: 520));
    if (!pop || duration == Duration.zero) return plate;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.82, end: 1),
      duration: duration,
      curve: Curves.easeOutBack,
      child: plate,
      builder: (context, v, child) => Transform.scale(scale: v, child: child),
    );
  }
}

