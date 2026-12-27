import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/widget/app_tab_bar.dart';
import 'package:kazumi/bean/widget/pane.dart';

void main() {
  testWidgets('a page keeps its text field when the keyboard opens',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: TabBarInset(child: Material(child: TextField())),
    ));
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'https://example.com');
    final before = tester.state(find.byType(EditableText));

    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.reset);
    await tester.pump();

    expect(tester.state(find.byType(EditableText)), same(before));
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue);
    expect(find.text('https://example.com'), findsOneWidget);
  });

  testWidgets('makes way for a sheet from a page inside Settings',
      (tester) async {
    final settings = Object();
    TabBarModel.instance.want(settings, true);
    addTearDown(() => TabBarModel.instance.want(settings, false));
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [TabBarPopupObserver()],
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (context) => TextButton(
            onPressed: () => showPaneSheet(
              context,
              const PanePage(title: 'Add a module', children: []),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    expect(TabBarModel.instance.visible, isTrue);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Add a module'), findsOneWidget);
    expect(TabBarModel.instance.visible, isFalse);

    Navigator.of(tester.element(find.text('Add a module'))).pop();
    await tester.pumpAndSettle();
    expect(TabBarModel.instance.visible, isTrue);
  });
}
