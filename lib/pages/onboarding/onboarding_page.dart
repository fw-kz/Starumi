import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/widget/edge_blur.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/bean/widget/tonal_card.dart';
import 'package:kazumi/pages/router.dart';
import 'package:kazumi/services/storage/storage.dart';

/// The terms, before the app is opened for the first time.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  List<String> _terms = const [];
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _loadTerms();
  }

  Future<void> _loadTerms() async {
    final text =
        await rootBundle.loadString('assets/statements/statements.txt');
    if (mounted) setState(() => _terms = text.trim().split('\n'));
  }

  Future<void> _agree() async {
    if (_leaving) return;
    _leaving = true;
    await GStorage.putSetting(SettingsKeys.onboardingCompleted, true);
    if (mounted) context.navigate(startupPage());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: EdgeBlur(
                    top: 14,
                    bottom: 36,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 48, 20, 36),
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ExcludeSemantics(
                            child: StateIcon(SF.wave,
                                size: 58, color: colors.onSurface),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Semantics(
                          header: true,
                          child: Text(
                            'Welcome to Starumi',
                            style: theme.textTheme.headlineLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(height: 28),
                        TonalCard(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final term in _terms)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Text(term,
                                      style: theme.textTheme.bodyLarge
                                          ?.copyWith(height: 1.45)),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                    ),
                    onPressed: _agree,
                    child: const Text('Agree and continue'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
