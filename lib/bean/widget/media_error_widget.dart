import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/error_widget.dart';
import 'package:kazumi/bean/widget/pane.dart';

class MediaErrorWidget extends StatelessWidget {
  const MediaErrorWidget({
    super.key,
    required this.title,
    required this.errMsg,
    required this.icon,
    this.actions = const [],
  });

  final String title;
  final String errMsg;
  final IconData icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    // Media surfaces stay black regardless of the app theme.
    final theme = paneTheme(Theme.of(context));
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          secondaryContainer: const Color(0x33FFFFFF),
          onSecondaryContainer: Colors.white,
        ),
      ),
      child: GeneralErrorWidget(
        title: title,
        errMsg: errMsg,
        icon: icon,
        actions: actions,
        compact: true,
      ),
    );
  }
}
