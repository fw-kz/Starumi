import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';

/// Fields as rows of one card, as in Apple's forms.
class FieldCard extends StatelessWidget {
  const FieldCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          filled: false,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          // A red line around a row would cut through the card. The words
          // below the field say what is wrong.
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
        ),
      ),
      child: SplitListGroup(children: children),
    );
  }
}
