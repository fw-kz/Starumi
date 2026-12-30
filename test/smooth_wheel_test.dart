import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/platform/smooth_wheel.dart';

void main() {
  Offset run(WheelGlide glide, List<double> steps, [int frames = 240]) {
    var sum = Offset.zero;
    for (var i = 0; i < frames && glide.isMoving; i++) {
      final step = glide.advance(1 / 60);
      steps.add(step.dy);
      sum += step;
    }
    return sum;
  }

  test('ends exactly where the notches lead', () {
    final glide = WheelGlide()..add(const Offset(0, 100));
    final steps = <double>[];
    expect(run(glide, steps).dy, moreOrLessEquals(100, epsilon: 0.001));
    expect(glide.isMoving, isFalse);
    expect(steps.length, inInclusiveRange(15, 45));
  });

  test('starts and stops softly, and never goes back', () {
    final glide = WheelGlide()..add(const Offset(0, 300));
    final steps = <double>[];
    run(glide, steps);
    final fastest = steps.reduce((a, b) => a > b ? a : b);
    expect(steps.first, lessThan(fastest * 0.6));
    expect(steps.last, lessThan(1));
    expect(steps.every((step) => step >= 0), isTrue);
  });

  test('more notches carry on from the speed it has', () {
    final glide = WheelGlide()..add(const Offset(0, 100));
    final before = [for (var i = 0; i < 6; i++) glide.advance(1 / 60).dy];
    glide.add(const Offset(0, 100));
    final steps = <double>[];
    final rest = run(glide, steps).dy;
    expect(before.reduce((a, b) => a + b) + rest,
        moreOrLessEquals(200, epsilon: 0.001));
    expect((steps.first - before.last).abs(), lessThan(before.last));
  });

  test('turned the other way, it goes back at once', () {
    final glide = WheelGlide()..add(const Offset(0, 500));
    for (var i = 0; i < 5; i++) {
      glide.advance(1 / 60);
    }
    glide.add(const Offset(0, -100));
    final steps = <double>[];
    run(glide, steps);
    expect(steps.where((step) => step < 0), isNotEmpty);
    expect(steps.reduce((a, b) => a + b), lessThan(0));
  });
}
