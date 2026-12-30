import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'main.dart';

/// Space kept free for the cash at the top and at the bottom of the screen.
const riderSpace = 140.0;

/// Cash waits at the top and bottom of the screen. As [pull] goes from 0 to 1 a
/// helmeted rider appears in the middle and hauls it in from both sides.
class CashRidersPainter extends CustomPainter {
  CashRidersPainter({required this.sway, required this.pull}) : super(repaint: Listenable.merge([sway, pull]));

  /// Repeats from 0 to 1 and back while waiting.
  final Animation<double> sway;
  final Animation<double> pull;

  /// The rider's size, and where the two raised and lowered hands are.
  static const _scale = 1.5;
  static const _upperHand = Offset(36, -58), _lowerHand = Offset(-36, 40);

  @override
  void paint(Canvas canvas, Size size) {
    final swing = Curves.easeInOut.transform(sway.value) * 2 - 1;
    final t = pull.value;
    final middle = size.center(Offset.zero);

    final appear = const Interval(0, .25, curve: Curves.easeOutBack).transform(t);
    final reach = const Interval(.15, .4, curve: Curves.easeOut).transform(t);
    final haul = const Interval(.38, .82, curve: Curves.easeInOutCubic).transform(t);
    final burst = const Interval(.8, 1, curve: Curves.easeOutBack).transform(t);

    final sides = [
      (waiting: Offset(size.width / 2 + swing * 14, 66), hand: middle + _upperHand * _scale),
      (waiting: Offset(size.width / 2 - swing * 14, size.height - 66), hand: middle + _lowerHand * _scale),
    ];

    // Cables shoot from the rider's hands out to the cash.
    if (reach > 0 && burst == 0) {
      for (final side in sides) {
        final end = Offset.lerp(side.waiting, side.hand, haul)!;
        canvas.drawLine(side.hand, Offset.lerp(side.hand, end, reach)!, _stroke(accent, 3));
      }
    }

    if (appear > 0) _rider(canvas, middle, _scale * appear);

    if (burst == 0) {
      for (final (index, side) in sides.indexed) {
        for (var i = 0; i < 5; i++) {
          // Later notes set off a little after the first.
          final along = ((haul - i * .08) / (1 - i * .08)).clamp(0.0, 1.0);
          final spread = Offset((i - 2) * 42, math.sin(sway.value * math.pi + i * 1.7) * 7) * (1 - along);
          final tilt = (i - 2) * .2 + swing * .1 + along * (index == 0 ? -2 : 2);
          _note(canvas, Offset.lerp(side.waiting, side.hand, along)! + spread, tilt, 1);
        }
      }
    } else {
      // The collected cash fans out around the rider.
      for (var i = 0; i < 9; i++) {
        final angle = i / 9 * math.pi * 2;
        final out = Offset(math.cos(angle), math.sin(angle)) * (125 * burst);
        _note(canvas, middle + out, angle + burst * 2, 1.1);
      }
      _coin(canvas, middle + const Offset(0, 8), 30 * burst);
    }
  }

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  Paint _fill(Color color) => Paint()..color = color;

  /// A rider centred on [at], one arm reaching up and the other down.
  void _rider(Canvas canvas, Offset at, double scale) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(scale);
    const suit = Color(0xFF2B5797);

    // Legs and boots.
    for (final x in [-11.0, 11.0]) {
      canvas.drawLine(Offset(x * .6, 22), Offset(x * 1.4, 48), _stroke(suit, 11));
      canvas.drawCircle(Offset(x * 1.4, 51), 7, _fill(primary));
    }
    // Arms and gloves.
    canvas.drawLine(const Offset(13, -6), _upperHand, _stroke(suit, 9));
    canvas.drawLine(const Offset(-13, -4), _lowerHand, _stroke(suit, 9));
    canvas.drawCircle(_upperHand, 7, _fill(primary));
    canvas.drawCircle(_lowerHand, 7, _fill(primary));
    // Jacket with a stripe.
    final body = RRect.fromRectAndRadius(const Rect.fromLTRB(-17, -12, 17, 28), const Radius.circular(12));
    canvas.drawRRect(body, _fill(suit));
    canvas.drawRect(const Rect.fromLTRB(-17, 2, 17, 9), _fill(primary));
    // Helmet, visor and chin guard.
    canvas.drawCircle(const Offset(0, -32), 22, _fill(primary));
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-16, -40, 16, -26), const Radius.circular(7)), _fill(navy));
    canvas.drawLine(const Offset(-10, -36), const Offset(-3, -36), _stroke(Colors.white70, 2.5));
    canvas.drawRect(const Rect.fromLTRB(-4, -54, 4, -44), _fill(accent));
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-10, -21, 10, -14), const Radius.circular(3)), _fill(navy));
    canvas.restore();
  }

  void _note(Canvas canvas, Offset at, double angle, double scale) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(angle);
    canvas.scale(scale);
    final note = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 46, height: 25), const Radius.circular(4));
    canvas.drawRRect(note, _fill(green));
    canvas.drawRRect(note.deflate(3), _stroke(Colors.white70, 1.2));
    _rupee(canvas, 13, Colors.white);
    canvas.restore();
  }

  void _coin(Canvas canvas, Offset at, double radius) {
    if (radius <= 0) return;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.drawCircle(Offset.zero, radius, _fill(accent));
    canvas.drawCircle(Offset.zero, radius * .78, _stroke(primary, 3));
    _rupee(canvas, radius * .8, navy);
    canvas.restore();
  }

  void _rupee(Canvas canvas, double size, Color color) {
    final text = TextPainter(
      text: TextSpan(text: 'रु', style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    text.dispose();
  }

  @override
  bool shouldRepaint(CashRidersPainter old) => old.sway != sway || old.pull != pull;
}
