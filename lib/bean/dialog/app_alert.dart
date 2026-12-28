import 'package:flutter/cupertino.dart' show CupertinoTextField, CupertinoColors;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/press_dim.dart';

/// One button of an [AppAlert].
class AlertAction {
  const AlertAction(
    this.label, {
    required this.onPressed,
    this.isPreferred = false,
    this.isDestructive = false,
  });

  final String label;

  /// Null while it can't be used.
  final VoidCallback? onPressed;

  /// The one that people most likely want. It is filled with the accent.
  final bool isPreferred;

  /// In red, for what can't be undone.
  final bool isDestructive;
}

/// An alert as iOS shows it: the text on the left, and round buttons side by
/// side, or below each other when there are more than two.
class AppAlert extends StatelessWidget {
  const AppAlert({
    super.key,
    required this.title,
    this.message,
    this.content,
    required this.actions,
  });

  final String title;
  final String? message;

  /// Anything else between the text and the buttons.
  final Widget? content;
  final List<AlertAction> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final buttons = [for (final action in actions) _AlertButton(action)];
    // Long words and large type need a line of their own.
    final beside = buttons.length == 2 &&
        actions.every((action) =>
            MediaQuery.textScalerOf(context).scale(action.label.length * 8.6) <
            112);
    return Center(
      child: Padding(
        padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: title,
            child: Material(
              color: dark ? const Color(0xFF2A2A2C) : const Color(0xFFFAFAFA),
              surfaceTintColor: Colors.transparent,
              borderRadius: BorderRadius.circular(34),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(title, style: theme.textTheme.titleMedium),
                    ),
                    if (message case final message?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                        child: Text(
                          message,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                    if (content case final content?)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: content,
                      ),
                    const SizedBox(height: 20),
                    if (beside)
                      Row(
                        spacing: 8,
                        children: [
                          for (final button in buttons)
                            Expanded(child: button),
                        ],
                      )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        // The one to the right is on top here.
                        children: buttons.reversed.toList(),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AlertButton extends StatelessWidget {
  const _AlertButton(this.action);

  final AlertAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = action.onPressed != null;
    final (background, foreground) = action.isPreferred && !action.isDestructive
        ? (colors.primary, colors.onPrimary)
        : (
            colors.onSurface.withValues(alpha: 0.1),
            action.isDestructive
                ? CupertinoColors.systemRed.resolveFrom(context)
                : colors.onSurface,
          );
    return PressDim(
      label: action.label,
      onPressed: action.onPressed,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: ShapeDecoration(
              color: background, shape: const StadiumBorder()),
          child: Text(
            action.label,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: foreground,
              fontWeight:
                  action.isPreferred ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks before something is done. False when people close it.
Future<bool> askFirst(
  BuildContext? context, {
  required String title,
  required String message,
  required String action,
  bool isDestructive = false,
}) async =>
    await KazumiDialog.show<bool>(
      context: context,
      builder: (context) => AppAlert(
        title: title,
        message: message,
        actions: [
          AlertAction('Cancel',
              onPressed: () => Navigator.of(context).pop(false)),
          AlertAction(
            action,
            isPreferred: true,
            isDestructive: isDestructive,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;

/// Asks for a whole number above zero. Null when people close it.
Future<int?> askNumber({
  required String title,
  required int current,
  String? message,
}) =>
    KazumiDialog.show<int>(
      builder: (context) =>
          _NumberAlert(title: title, message: message, current: current),
    );

class _NumberAlert extends StatefulWidget {
  const _NumberAlert(
      {required this.title, required this.message, required this.current});

  final String title;
  final String? message;
  final int current;

  @override
  State<_NumberAlert> createState() => _NumberAlertState();
}

class _NumberAlertState extends State<_NumberAlert> {
  late final _text = TextEditingController(text: '${widget.current}')
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: '${widget.current}'.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _text,
      builder: (context, field) {
        final number = int.tryParse(_text.text) ?? 0;
        return AppAlert(
          title: widget.title,
          message: widget.message,
          content: field,
          actions: [
            AlertAction('Cancel', onPressed: () => Navigator.of(context).pop()),
            AlertAction(
              'Save',
              isPreferred: true,
              onPressed:
                  number > 0 ? () => Navigator.of(context).pop(number) : null,
            ),
          ],
        );
      },
      child: CupertinoTextField(
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(5),
        ],
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        style: theme.textTheme.bodyLarge,
        decoration: BoxDecoration(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(22),
        ),
      ),
    );
  }
}
