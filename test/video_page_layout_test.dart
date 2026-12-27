import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/video/video_page_layout.dart';

void main() {
  testWidgets('the list lies under the player and is drawn before it',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final drawn = <String>[];

    Widget part(String name) => SizedBox.expand(
          key: ValueKey(name),
          child: CustomPaint(painter: _Noted(name, drawn)),
        );
    Widget page({bool fullscreen = false}) => MaterialApp(
          home: VideoPageLayout(
            fullscreen: fullscreen,
            playerBuilder: (_) => _Player(child: part('picture')),
            tabs: part('list'),
            pane: const SizedBox(),
          ),
        );

    await tester.pumpWidget(page());
    expect(drawn, ['list', 'picture']);
    expect(tester.getRect(find.byKey(const ValueKey('picture'))),
        const Rect.fromLTWH(0, 0, 400, 225));
    expect(tester.getRect(find.byKey(const ValueKey('list'))),
        const Rect.fromLTWH(0, 225, 400, 575));

    // The video goes on playing in full screen and on the way back.
    final player = tester.state(find.byType(_Player));
    await tester.pumpWidget(page(fullscreen: true));
    expect(tester.state(find.byType(_Player)), same(player));
    expect(find.byKey(const ValueKey('list')), findsNothing);
    expect(tester.getRect(find.byKey(const ValueKey('picture'))),
        const Rect.fromLTWH(0, 0, 400, 800));
    await tester.pumpWidget(page());
    expect(tester.state(find.byType(_Player)), same(player));
  });
}

class _Player extends StatefulWidget {
  const _Player({required this.child});

  final Widget child;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  @override
  Widget build(BuildContext context) => widget.child;
}

class _Noted extends CustomPainter {
  const _Noted(this.name, this.drawn);

  final String name;
  final List<String> drawn;

  @override
  void paint(Canvas canvas, Size size) => drawn.add(name);

  @override
  bool shouldRepaint(_Noted oldDelegate) => false;
}
