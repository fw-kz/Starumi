import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/player/controller/player_models.dart';
import 'package:kazumi/pages/player/controller/player_panel_controller.dart';
import 'package:kazumi/pages/player/pane/episodes_pane.dart';
import 'package:kazumi/pages/player/pane/player_pane_host.dart';
import 'package:kazumi/pages/player/pane/stream_pane.dart';
import 'package:kazumi/pages/player/player_hud.dart';
import 'package:kazumi/pages/player/player_progress_bar.dart';
import 'package:kazumi/pages/videos/playable_episode.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/player/colour_look.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/fake_modules.dart';

Future<void> _pump(WidgetTester tester, Widget child,
    {Size size = const Size(400, 400)}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

/// Counts its taps, to see whether it is still the same one.
class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => setState(() => _taps++),
        child: Text('tapped $_taps'),
      );
}

void main() {
  late Directory directory;

  // The panes wear the accent colour from the settings.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    directory = await Directory.systemTemp.createTemp('starumi_panes_');
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  group('a pane', () {
    testWidgets('keeps the page before as it was left', (tester) async {
      var closed = 0;
      await _pump(
        tester,
        PaneNavigator(
          onClose: () => closed++,
          child: Builder(
            builder: (context) => PanePage(
              title: 'First',
              children: [
                const _Counter(),
                PaneRow(
                  title: 'More',
                  leadsOn: true,
                  onPressed: () => PaneNavigator.of(context)
                      .push(const PanePage(title: 'Second', children: [])),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Back'), findsNothing);
      await tester.tap(find.text('tapped 0'));
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('First'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsNothing);
      expect(find.text('tapped 1'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Close'));
      expect(closed, 1);
    });

    testWidgets('closes with a tap beside it', (tester) async {
      final panel = PlayerPanelController();
      await _pump(
        tester,
        PlayerPaneHost(
          panel: panel,
          builder: (pane) => PanePage(title: pane.name, children: const []),
        ),
        size: const Size(900, 430),
      );
      panel.pane = PlayerPane.speed;
      await tester.pumpAndSettle();
      expect(find.text('speed'), findsOneWidget);
      await tester.tapAt(const Offset(100, 100));
      await tester.pumpAndSettle();
      expect(panel.pane, isNull);
      expect(find.text('speed'), findsNothing);
    });

    testWidgets('is forgotten when the player goes away', (tester) async {
      final panel = PlayerPanelController();
      await _pump(
        tester,
        PlayerPaneHost(
          panel: panel,
          builder: (pane) => PanePage(title: pane.name, children: const []),
        ),
        size: const Size(900, 430),
      );
      panel.pane = PlayerPane.episodes;
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(panel.pane, isNull);
    });
  });

  /// As it is after somebody has added it.
  AddedModule added(String name) {
    final found = foundModule(name);
    return AddedModule(found.module, found.script);
  }

  testWidgets('the streams of a module are there to choose from',
      (tester) async {
    final streams = [
      for (final name in ['SUB 1080p', '', 'DUB'])
        ModuleStream(address: Uri.parse('https://a.example/$name'), name: name),
    ];
    final chosen = <Object>[];
    await _pump(
      tester,
      PaneNavigator(
        onClose: () => chosen.add('closed'),
        child: StreamPane(
          video: ModuleVideo(added('Site'), streams, streams.first),
          onChosen: chosen.add,
        ),
      ),
    );
    expect(find.text('Site'), findsOneWidget);
    expect(find.text('Stream 2'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('SUB 1080p')),
      isSemantics(isSelected: true),
    );
    await tester.tap(find.text('DUB'));
    expect(chosen, ['closed', streams.last]);
  });

  group('the episodes', () {
    PlayableEpisode video(int episode,
            {int status = DownloadStatus.completed}) =>
        PlayableEpisode(
          episode,
          video: ShowVideo(
            'own_1',
            DownloadEpisode(episode, '', 0, status, 0.4, 0, 0, '', '', '',
                null, '', 0, ''),
          ),
        );

    Future<List<Object>> open(
      WidgetTester tester,
      List<PlayableEpisode> episodes, {
      required int playing,
      Map<int, String> names = const {},
    }) async {
      final chosen = <Object>[];
      await _pump(
        tester,
        PaneNavigator(
          onClose: () {},
          child: EpisodesPane(
            title: 'A show',
            episodes: episodes,
            nameOf: (episode) => names[episode] ?? '',
            playing: playing,
            onSelected: chosen.add,
            onAdd: () => chosen.add('add'),
          ),
        ),
        size: const Size(348, 400),
      );
      return chosen;
    }

    testWidgets('open at the one that plays', (tester) async {
      final chosen = await open(
        tester,
        [for (var i = 1; i <= 24; i++) video(i)],
        playing: 15,
        names: {16: 'The Way Back'},
      );
      expect(find.text('24 videos').hitTestable(), findsNothing);
      expect(find.text('Episode 15').hitTestable(), findsOneWidget);
      expect(find.text('Playing'), findsOneWidget);
      await tester.tap(find.text('16. The Way Back'));
      expect(chosen, [16]);
    });

    testWidgets('come fifty at a time', (tester) async {
      final chosen = await open(
          tester, [for (var i = 1; i <= 120; i++) video(i)],
          playing: 2);
      expect(find.text('Episode 2').hitTestable(), findsOneWidget);
      await tester.tap(find.textContaining('51'));
      await tester.pumpAndSettle();
      expect(find.text('Playing'), findsNothing);
      await tester.tap(find.text('Episode 51'));
      expect(chosen, [51]);
    });

    testWidgets('are the ones with a video, whatever their numbers',
        (tester) async {
      final chosen = await open(
        tester,
        [
          video(3),
          video(7, status: DownloadStatus.linked),
          video(12, status: DownloadStatus.downloading),
          PlayableEpisode(13, module: added('Site')),
        ],
        playing: 7,
      );
      expect(find.text('4 videos'), findsOneWidget);
      expect(find.text('Episode 4'), findsNothing);
      expect(find.text('40%'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Plays from a link')),
          findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Add videos'));
      await tester.tap(find.text('Episode 12'));
      expect(chosen, ['add', 12]);
    });
  });

  testWidgets('a slider moves with the finger from wherever it was put down',
      (tester) async {
    final values = <double>[];
    var ended = 0;
    var value = 1.0;
    await _pump(
      tester,
      Center(
        child: StatefulBuilder(
          builder: (context, setState) => PaneSlider(
            title: 'Speed',
            value: value,
            min: 0.5,
            max: 3,
            step: 0.05,
            rest: 1,
            label: speedLabel,
            onChanged: (next) => setState(() {
              value = next;
              values.add(next);
            }),
            onChangeEnd: () => ended++,
          ),
        ),
      ),
    );
    // Put down far from the thumb, which stays where it is.
    final finger = await tester
        .startGesture(tester.getCenter(find.byType(PaneSlider)));
    await tester.pump();
    expect(values, isEmpty);
    await finger.moveBy(const Offset(65, 0));
    await tester.pump();
    // The track is 326 points long and stands for 2.5.
    expect(value, closeTo(1.5, 0.051));
    expect(find.text(speedLabel(value)), findsOneWidget);
    // Close to normal speed it stops at exactly that.
    await finger.moveBy(const Offset(-61, 0));
    await tester.pump();
    expect(value, 1);
    await finger.up();
    expect(ended, 1);
  });

  testWidgets('the timeline follows the finger and seeks when it lifts',
      (tester) async {
    final calls = <String>[];
    await _pump(
      tester,
      Center(
        child: PlayerProgressBar(
          progress: const Duration(minutes: 5),
          buffered: const Duration(minutes: 6),
          total: const Duration(minutes: 20),
          onDragStart: () => calls.add('start'),
          onDragUpdate: (at) => calls.add('at ${at.inMinutes}'),
          onDragEnd: (cancelled) => calls.add('end $cancelled'),
          onSeek: (at) => calls.add('seek'),
        ),
      ),
    );
    expect(find.text('5:00'), findsOneWidget);
    final centre = tester.getCenter(find.byType(PlayerProgressBar));
    final finger = await tester.startGesture(centre);
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(calls.first, 'start');
    expect(calls.last, anyOf('at 9', 'at 10'));
    await finger.up();
    expect(calls.last, 'end false');
    expect(calls, isNot(contains('seek')));
  });

  test('times and speeds are written as Apple does', () {
    expect(clock(const Duration(seconds: 65)), '1:05');
    expect(clock(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(speedLabel(1), '1×');
    expect(speedLabel(1.25), '1.25×');
    expect(speedLabel(1.5), '1.5×');
  });

  group('a colour look', () {
    test('is stored with everything that was changed', () {
      for (final preset in ColourPreset.values) {
        final look = preset.look.copyWith(
          strength: 60,
          grade: preset.grade
              .set(ColourControl.warmth, 50)
              .setBand(ColourBand.blue, BandControl.hue, -20)
              .setCurve(ColourChannel.red, 2, 61),
        );
        expect(ColourLook.decode(look.encode()), look);
        expect(look.isAdjusted, isTrue);
        expect(look.reset(), preset.look);
        expect(ColourLook.decode(preset.look.encode()).isAdjusted, isFalse);
      }
    });

    test('is the original for anything it can\'t read', () {
      for (final text in ['', 'nothing 1 2', '{}', '[1]', '{"source":"a"}']) {
        expect(ColourLook.decode(text).isOriginal, isTrue, reason: text);
      }
      // As it was stored until 0.9.
      expect(ColourLook.decode('vivid 0 24 44 0'), ColourPreset.vivid.look);
    });

    test('leaves the picture alone only as the original', () {
      expect(ColourPreset.original.look.isOriginal, isTrue);
      for (final preset in ColourPreset.values.skip(1)) {
        expect(preset.look.isOriginal, isFalse);
        expect(preset.look.copyWith(strength: 0).isOriginal, isTrue);
      }
    });

    test('from before there was a control for skin still opens', () {
      final now = ColourPreset.night.grade.toJson();
      final before = [...now]..removeAt(ColourControl.skin.index);
      final read = ColourGrade.fromJson(before)!;
      expect(read[ColourControl.skin], 0);
      expect(read.set(ColourControl.skin, now[ColourControl.skin.index]),
          ColourPreset.night.grade);
      // One of the app's own, as an older version of it stored it.
      final look = ColourLook.decode(
          '{"source":"night","base":$before,"strength":80}');
      expect(look, ColourPreset.night.look.copyWith(strength: 80));
    });

    test('of one\'s own is stored with its name', () {
      final own = OwnLook(
          id: 'own1', name: 'Rainy “day”', grade: ColourPreset.night.grade);
      final again = OwnLook.decodeAll(OwnLook.encodeAll([own])).single;
      expect((again.id, again.name, again.grade),
          (own.id, own.name, own.grade));
      expect(OwnLook.decodeAll('nonsense'), isEmpty);
    });
  });

  group('what becomes of a colour', () {
    List<double> of(ColourGrade grade, List<double> colour,
        [int strength = 100]) {
      final out = [...colour];
      ColourMaths(grade, strength).apply(out);
      return out;
    }

    const some = [
      [0.0, 0.0, 0.0],
      [1.0, 1.0, 1.0],
      [0.5, 0.5, 0.5],
      [0.9, 0.7, 0.6],
      [0.1, 0.3, 0.9],
      [1.0, 0.0, 0.0],
    ];

    test('is nothing without a change', () {
      for (final colour in some) {
        for (final (i, value) in of(ColourGrade.none, colour).indexed) {
          expect(value, closeTo(colour[i], 0.002));
        }
      }
    });

    test('is always something the screen can show', () {
      for (final preset in ColourPreset.values) {
        for (final colour in some) {
          for (final value in of(preset.grade, colour)) {
            expect(value, inInclusiveRange(0, 1));
          }
        }
      }
      for (final control in ColourControl.values) {
        for (final value in [control.min, ColourGrade.range]) {
          for (final colour in some) {
            expect(of(ColourGrade({control: value}), colour),
                everyElement(inInclusiveRange(0, 1)));
          }
        }
      }
    });

    test('never makes a darker grey brighter than a lighter one', () {
      final grades = [
        for (final preset in ColourPreset.values) preset.grade,
        for (final control in ColourControl.light)
          for (final value in [control.min, ColourGrade.range])
            ColourGrade({control: value}),
      ];
      for (final grade in grades) {
        var before = -1.0;
        for (var i = 0; i <= 64; i++) {
          final [r, g, b] = of(grade, List.filled(3, i / 64));
          final light = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          expect(light, greaterThanOrEqualTo(before - 0.003),
              reason: '${grade.toJson()} at $i');
          before = light;
        }
      }
    });

    test('only touches the band that was changed', () {
      final grade =
          ColourGrade.none.setBand(ColourBand.blue, BandControl.saturation, -100);
      final [r, g, b] = of(grade, [0.1, 0.25, 0.9]);
      expect(b - r, lessThan(0.25));
      for (final (i, value) in of(grade, [0.9, 0.6, 0.45]).indexed) {
        expect(value, closeTo([0.9, 0.6, 0.45][i], 0.01));
      }
    });

    test('leaves brown skin its shade', () {
      final grade = ColourGrade(const {ColourControl.skin: 100});
      for (final skin in const [
        [0.55, 0.36, 0.25],
        [0.40, 0.26, 0.19],
        [0.63, 0.44, 0.32],
      ]) {
        for (final (i, value) in of(grade, skin).indexed) {
          expect(value, closeTo(skin[i], 0.015));
        }
      }
      // And makes pale skin creamier.
      expect(of(grade, [0.98, 0.84, 0.72])[2], greaterThan(0.76));
    });

    test('is halfway with half the strength', () {
      const colour = [0.8, 0.5, 0.4];
      final whole = of(ColourPreset.vivid.grade, colour);
      final half = of(ColourPreset.vivid.grade, colour, 50);
      for (var i = 0; i < 3; i++) {
        expect(half[i], closeTo((colour[i] + whole[i]) / 2, 0.001));
      }
    });
  });
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}
