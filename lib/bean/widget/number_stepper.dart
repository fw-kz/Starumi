import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/widget/symbols.dart';

/// A minus and a plus in one capsule. Holding one goes on counting.
class NumberStepper extends StatefulWidget {
  const NumberStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 9999,
  });

  /// What is counted, for VoiceOver.
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;

  static const size = Size(94, 34);

  @override
  State<NumberStepper> createState() => _NumberStepperState();
}

class _NumberStepperState extends State<NumberStepper> {
  Timer? _held;

  bool _canStep(int by) =>
      widget.value + by >= widget.min && widget.value + by <= widget.max;

  void _step(int by) {
    if (!_canStep(by)) return _release();
    HapticFeedback.selectionClick();
    widget.onChanged(widget.value + by);
  }

  void _hold(int by) {
    _release();
    _step(by);
    _held =
        Timer.periodic(const Duration(milliseconds: 90), (_) => _step(by));
  }

  void _release() {
    _held?.cancel();
    _held = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  Widget _half(IconData icon, int by) {
    final colour = Theme.of(context).colorScheme.onSurface;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _step(by),
        onLongPressStart: (_) => _hold(by),
        onLongPressEnd: (_) => _release(),
        onLongPressCancel: _release,
        child: Center(
          child: SFIcon(
            icon,
            size: 17,
            color: _canStep(by) ? colour : colour.withValues(alpha: 0.3),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.label,
      value: '${widget.value}',
      increasedValue: '${widget.value + 1}',
      decreasedValue: '${widget.value - 1}',
      onIncrease: _canStep(1) ? () => _step(1) : null,
      onDecrease: _canStep(-1) ? () => _step(-1) : null,
      excludeSemantics: true,
      child: Container(
        width: NumberStepper.size.width,
        height: NumberStepper.size.height,
        decoration: ShapeDecoration(
          color: colors.onSurface.withValues(
            alpha: colors.brightness == Brightness.dark ? 0.16 : 0.08,
          ),
          shape: const StadiumBorder(),
        ),
        child: Row(
          children: [
            _half(SF.minus, -1),
            Container(
              width: 1,
              height: 18,
              color: colors.onSurface.withValues(alpha: 0.18),
            ),
            _half(SF.plus, 1),
          ],
        ),
      ),
    );
  }
}
