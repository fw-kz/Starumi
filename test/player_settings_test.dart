import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    directory = await Directory.systemTemp.createTemp('starumi_player_');
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('VideoToolbox replaces the decoder an older version stored', () async {
    await Hive.box('setting').put('hardwareDecoder', 'auto-safe');

    expect(GStorage.getSetting(SettingsKeys.hardwareDecoder), 'videotoolbox');
    expect(hardwareDecodersList.keys.first, 'videotoolbox');

    await GStorage.putSetting(SettingsKeys.hardwareDecoder, 'auto-copy');
    expect(GStorage.getSetting(SettingsKeys.hardwareDecoder), 'auto-copy');
  });

  test('every upscaling level cleans up first and draws outlines last', () {
    for (final mode in SuperResolutionMode.values) {
      if (!mode.isOn) {
        expect(mode.shaders, isEmpty);
        continue;
      }
      expect(mode.shaders.first, 'Starumi_Clean.glsl');
      expect(
          mode.shaders.last,
          switch (mode) {
            SuperResolutionMode.ultra => 'Starumi_Finish_Ultra.glsl',
            SuperResolutionMode.quality => 'Starumi_Finish.glsl',
            _ => 'Starumi_Outlines.glsl',
          });
      for (final shader in mode.shaders) {
        expect(File('assets/shaders/$shader').existsSync(), isTrue,
            reason: shader);
      }
      // mpv shows a solid blue when a step reads what no step before it made.
      var made = false;
      for (final shader in mode.shaders) {
        final text = File('assets/shaders/$shader').readAsStringSync();
        final uses = text.indexOf('//!BIND STARUMI_EDGES');
        final makes = text.indexOf('//!SAVE STARUMI_EDGES');
        made = made || (makes >= 0 && (uses < 0 || makes < uses));
        expect(uses < 0 || made, isTrue, reason: shader);
        // A graphics chip takes 16 inputs, one of which is the place.
        for (final step in text.split('//!DESC').skip(1)) {
          expect('//!BIND'.allMatches(step).length, lessThan(16),
              reason: shader);
        }
      }
    }
  });

  test('only a computer gets the strongest level', () {
    final before = isDesktop;
    addTearDown(() => isDesktop = before);
    isDesktop = false;
    expect(SuperResolutionMode.offered,
        isNot(contains(SuperResolutionMode.ultra)));
    expect(SuperResolutionMode.fromStorageValue(5), SuperResolutionMode.quality);
    isDesktop = true;
    expect(SuperResolutionMode.offered.last, SuperResolutionMode.ultra);
    expect(SuperResolutionMode.fromStorageValue(5), SuperResolutionMode.ultra);
  });
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}
