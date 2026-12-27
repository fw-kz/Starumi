import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/pages/player/controller/player_tracks_controller.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/player/track_names.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Takes the place of mpv and remembers what it was told.
class _FakeMpv extends Fake implements NativePlayer {
  final properties = <String, String>{};
  final commands = <List<String>>[];

  @override
  Future<void> setProperty(String property, String value,
          {bool waitForInitialization = true}) async =>
      properties[property] = value;

  /// How often it says that it hasn't chosen a track yet.
  int undecided = 0;

  @override
  Future<String> getProperty(String property,
      {bool waitForInitialization = true}) async {
    if (undecided > 0) {
      undecided--;
      return 'auto';
    }
    return properties[property] ?? 'no';
  }

  @override
  Future<void> command(List<String> command,
          {bool waitForInitialization = true}) async =>
      commands.add(command);
}

class _FakePlayer extends Fake implements Player {
  final mpv = _FakeMpv();
  final tracks = StreamController<Tracks>.broadcast(sync: true);

  @override
  PlatformPlayer? get platform => mpv;

  @override
  PlayerStream get stream => _FakeStream(tracks.stream);
}

class _FakeStream extends Fake implements PlayerStream {
  _FakeStream(this.tracks);

  @override
  final Stream<Tracks> tracks;
}

class _TestPaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _TestPaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  late Directory directory;
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('starumi_subtitles_');
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  final offered = [
    for (final (label, language) in const [
      ('German', 'ger'),
      ('Signs', 'eng'),
      ('Dialogue', 'eng'),
    ])
      ModuleSubtitles(
        address: Uri.parse('http://192.168.1.20/$label.ass'),
        label: label,
        language: language,
      ),
  ];

  /// The label of what is shown, when a video opens that [has] subtitles on.
  Future<List<String>> shown({
    TrackWish wish = const TrackWish(),
    String has = PlayerTracksController.off,
    int undecided = 0,
  }) async {
    await GStorage.putSetting(SettingsKeys.subtitles, wish.encode());
    final player = _FakePlayer();
    final tracks = PlayerTracksController();
    await tracks.prepare(player, offered: offered);
    player.mpv
      ..properties['sid'] = has
      ..undecided = undecided;
    // Nothing can be added before the video is open.
    expect(player.mpv.commands, isEmpty);
    player.tracks.add(const Tracks(audio: [AudioTrack('1', null, null)]));
    await Future<void>.delayed(Duration(milliseconds: 60 * undecided));
    await pumpEventQueue();
    expect(tracks.subtitleId, has);
    expect([for (final command in player.mpv.commands) command[1]],
        [for (final subtitles in offered) '${subtitles.address}']);
    return [
      for (final command in player.mpv.commands)
        if (command[2] == 'select') command[3],
    ];
  }

  test('the first time, those in the language of the phone are shown',
      () async {
    addTearDown(binding.platformDispatcher.clearLocaleTestValue);
    binding.platformDispatcher.localeTestValue = const Locale('en', 'GB');
    expect(await shown(), ['Signs']);
    binding.platformDispatcher.localeTestValue = const Locale('de');
    expect(await shown(), ['German']);
    binding.platformDispatcher.localeTestValue = const Locale('fr');
    expect(await shown(), ['German']);
  });

  test('after that, the ones chosen before', () async {
    const chosen = TrackWish(language: 'eng', title: 'Dialogue');
    expect(await shown(wish: chosen), ['Dialogue']);
    expect(await shown(wish: chosen, has: '1'), ['Dialogue']);
    // From another library, which had another name for them.
    expect(
      await shown(wish: const TrackWish(language: 'de', title: 'Full')),
      ['German'],
    );
  });

  test('none when they are off, or when the video brings its own', () async {
    expect(await shown(wish: const TrackWish.off()), isEmpty);
    expect(await shown(has: '1'), isEmpty);
  });

  test('waits until the player knows whether the video has any', () async {
    expect(await shown(undecided: 3), hasLength(1));
    expect(await shown(undecided: 3, has: '1'), isEmpty);
  });
}
