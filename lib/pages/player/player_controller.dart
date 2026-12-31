import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'dart:typed_data';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mobx/mobx.dart' as mobx;
import 'package:kazumi/services/platform/phone_pip.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/player/external_player.dart';
import 'package:kazumi/pages/player/controller/player_debug_controller.dart';
import 'package:kazumi/pages/player/controller/player_models.dart';
import 'package:kazumi/pages/player/controller/player_seek_controller.dart';
import 'package:kazumi/pages/player/controller/player_aspect_ratio.dart';
import 'package:kazumi/pages/player/controller/player_panel_controller.dart';
import 'package:kazumi/pages/player/controller/player_playback_controller.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/pages/player/controller/player_syncplay_controller.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/shaders/shader_asset_service.dart';
import 'package:kazumi/services/player/audio_controller.dart';
import 'package:kazumi/services/player/colour_look.dart';
import 'package:kazumi/services/player/skip_times.dart';
import 'package:kazumi/utils/async_session.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/utils/private_text.dart';

export 'package:kazumi/pages/player/controller/player_models.dart';

class PlayerController implements Disposable {
  PlayerController(this.shaderAssetService, this.audioController);

  final ShaderAssetService shaderAssetService;
  final AudioController audioController;
  final AsyncSessionOwner _initializations = AsyncSessionOwner();
  Future<void>? _shutdownFuture;
  final PlayerPanelController panel = PlayerPanelController();
  final PlayerDebugController debug = PlayerDebugController();

  late final PlayerPlaybackController playback = PlayerPlaybackController(
    shaderAssetService: shaderAssetService,
    debug: debug,
    videoUrl: () => videoUrl,
    headers: () => headers,
    shownAddress: () => shownAddress,
    shownOf: (text) => isPrivate ? withoutAddresses(text) : text,
    isLocalPlayback: () => isLocalPlayback,
    isPrivate: () => isPrivate,
  );
  late final PlayerSyncPlayController syncplay = PlayerSyncPlayController(
    bangumiId: () => bangumiId,
    currentEpisode: () => currentEpisode,
    playing: () => playback.playing,
    currentPosition: () => playback.currentPosition,
    playerPosition: () => playback.playerPosition,
    duration: () => playback.duration,
    pause: pause,
    play: play,
    seek: seek,
  );
  late final PlayerSeekController seeking = PlayerSeekController(
    playback: playback,
    pause: pause,
    play: play,
    onSeekCompleted: _onSeekCompleted,
  );

  late int bangumiId;
  late int currentEpisode;
  String? coverUrl;
  String videoUrl = '';
  Map<String, String> headers = const {};

  /// See [PlaybackInitParams.isPrivate].
  bool isPrivate = false;

  /// What may be seen of [videoUrl].
  String get shownAddress =>
      isPrivate ? Uri.tryParse(videoUrl)?.host ?? '' : videoUrl;

  String _bangumiName = '';
  String _episodeTitle = '';
  bool isLocalPlayback = false;
  Timer? hideVolumeUITimer;
  Timer? _volumeGestureSyncTimer;
  double? _pendingGestureVolume;

  bool muted = false;
  double _preMuteVolume = 100;

  Future<void> toggleMute() async {
    if (!muted && playback.volume > 0) {
      _preMuteVolume = playback.volume;
      muted = true;
      await setVolume(0);
    } else {
      muted = false;
      await setVolume(_preMuteVolume > 0 ? _preMuteVolume : 100);
    }
  }

  /// 在音量被主动调高（手势 / 按键 / 滚轮）时退出静音状态。
  void _clearMuteIfNeeded(double value) {
    if (muted && value > 0) {
      muted = false;
    }
  }

  void setVolumeDuringGesture(double value) {
    _pendingGestureVolume = value.clamp(0.0, 100.0);
    playback.updateVolume(_pendingGestureVolume!);
    _volumeGestureSyncTimer?.cancel();
    _volumeGestureSyncTimer = Timer(const Duration(milliseconds: 80), () {
      final vol = _pendingGestureVolume;
      if (vol == null) {
        return;
      }
      unawaited(playback.syncVolumeToDevice(vol));
    });
  }

  Future<void> finishVolumeGesture() async {
    _volumeGestureSyncTimer?.cancel();
    _volumeGestureSyncTimer = null;
    final vol = _pendingGestureVolume;
    _pendingGestureVolume = null;
    if (vol != null) {
      playback.volume = vol;
    }
    playback.invalidatePreciseVolume();
    await playback.syncVolumeToDevice(vol);
    final resolved = vol ?? playback.volume;
    _clearMuteIfNeeded(resolved);
  }

  /// Describes [videoUrl], not the episode the page may still be resolving.
  String get mediaTitle =>
      _bangumiName.isEmpty ? _episodeTitle : '$_bangumiName · $_episodeTitle';

  Future<bool> init(PlaybackInitParams params) async {
    if (_initializations.isClosed) {
      return false;
    }
    final initialization = _initializations.begin();

    videoUrl = params.videoUrl;
    headers = params.headers;
    isPrivate = params.isPrivate;
    _bangumiName = params.bangumiName;
    _episodeTitle = params.episodeTitle;
    isLocalPlayback = params.isLocalPlayback;
    bangumiId = params.bangumiId;
    currentEpisode = params.episode;

    KazumiLogger().i(
        'PlayerController: ${params.isLocalPlayback ? "local" : "online"} playback, url: $shownAddress');

    playback.resetForInit();
    debug.playerLogLevel = GStorage.getSetting(SettingsKeys.playerLogLevel);
    playback.playerSpeed = GStorage.getSetting(SettingsKeys.defaultPlaySpeed);
    panel.aspectRatioMode = PlayerAspectRatio.fromStorageValue(
      GStorage.getSetting(SettingsKeys.defaultAspectRatioType),
    );
    panel.colour = ColourLook.decode(_showColours['$bangumiId'] ??
        GStorage.getSetting(SettingsKeys.videoColour));
    skipParts.value = const [];
    playback.showColour(panel.colour);

    playback.buttonSkipTime = GStorage.getSetting(SettingsKeys.buttonSkipTime);
    playback.arrowKeySkipTime =
        GStorage.getSetting(SettingsKeys.arrowKeySkipTime);
    try {
      await _releasePlaybackResources();
    } catch (_) {}
    if (initialization.isStale) {
      return false;
    }

    final Player? player;
    try {
      player = await playback.createVideoController(
        canInstall: () => initialization.isActive,
        offset: params.offset,
        subtitleFolder: params.subtitleFolder,
        subtitles: params.subtitles,
      );
    } catch (e) {
      if (initialization.isStale) {
        return false;
      }
      playback.loading = false;
      KazumiLogger()
          .e('PlayerController: failed to initialize video', error: e);
      return false;
    }
    if (player == null || !_ownsInitialization(initialization, player)) {
      return false;
    }

    if (isDesktop) {
      await playback.setVolume(GStorage.getSetting(SettingsKeys.playerVolume));
    } else {
      await _followSystemVolume(initialization, player);
    }
    if (!_ownsInitialization(initialization, player)) {
      return false;
    }
    await setPlaybackSpeed(playback.playerSpeed);
    if (!_ownsInitialization(initialization, player)) {
      return false;
    }
    KazumiLogger().i('PlayerController: video initialized');
    playback.loading = false;
    if (!isDesktop) unawaited(_followInPip(initialization, player));
    unawaited(_findSkipParts(initialization, player));

    coverUrl = params.coverUrl;

    if (syncplay.syncplayController?.isConnected ?? false) {
      if (syncplay.syncplayController!.currentFileName !=
          "$bangumiId[$currentEpisode]") {
        setSyncPlayPlayingBangumi(
            forceSyncPlaying: true, forceSyncPosition: 0.0);
      }
    }
    return true;
  }

  mobx.ReactionDisposer? _pipState;

  /// Keeps the small window of iOS in step with the player.
  Future<void> _followInPip(AsyncSession initialization, Player player) async {
    final pip = PhonePip.instance;
    if (!pip.isSupported.value) return;
    final handle = await player.handle;
    if (!_ownsInitialization(initialization, player)) return;
    pip
      ..onPlay = ((playing) => unawaited(playing ? play() : pause()))
      ..onSkip = seekBy
      ..onClosed = () => unawaited(pause());
    await pip.attach(handle,
        starts: GStorage.getSetting(SettingsKeys.pipOnLeaving));
    if (!_ownsInitialization(initialization, player)) return;
    _pipState?.call();
    _pipState = mobx.reaction(
      (_) => (
        playback.playing,
        playback.isBuffering,
        playback.duration,
        playback.playerSpeed,
      ),
      (_) => _tellPip(),
      fireImmediately: true,
    );
  }

  void _tellPip() => unawaited(PhonePip.instance.update(
        playing: playback.playing && !playback.isBuffering,
        position: playback.playerPosition,
        duration: playback.playerDuration,
        speed: playback.playerSpeed,
      ));

  /// The opening and the ending, once they are known.
  final skipParts = ValueNotifier<List<SkipPart>>(const []);

  Future<void> _findSkipParts(
      AsyncSession initialization, Player player) async {
    // How long the video is, is only known once it is open.
    for (var tries = 0; playback.playerDuration <= Duration.zero; tries++) {
      if (tries == 120 || !_ownsInitialization(initialization, player)) return;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final length = playback.playerDuration;
    var parts = const <SkipPart>[];
    try {
      parts = SkipTimes.fromChapters(await playback.chapters(), length);
    } catch (e) {
      KazumiLogger().w('PlayerController: no chapters', error: e);
    }
    if (parts.isEmpty) {
      parts = await SkipTimes.lookUp(bangumiId, currentEpisode, length);
    }
    if (_ownsInitialization(initialization, player)) skipParts.value = parts;
  }

  static Map<String, String> get _showColours {
    try {
      return (jsonDecode(GStorage.getSetting(SettingsKeys.showColours)) as Map)
          .cast();
    } catch (_) {
      return const {};
    }
  }

  /// Whether the picture is shown without its colours for a moment, to compare.
  final showsOriginal = ValueNotifier(false);

  /// Whether this show has colours of its own.
  bool get hasOwnColours => _showColours.containsKey('$bangumiId');

  /// Keeps the colours that the picture has now for the next time.
  Future<void> keepColours() => hasOwnColours
      ? _keepColoursOfShow(panel.colour)
      : GStorage.putSetting(SettingsKeys.videoColour, panel.colour.encode());

  /// Without colours of its own, the show gets those of all the others again.
  Future<void> setOwnColours(bool own) async {
    await _keepColoursOfShow(own ? panel.colour : null);
    if (!own) {
      panel.colour =
          ColourLook.decode(GStorage.getSetting(SettingsKeys.videoColour));
    }
  }

  Future<void> _keepColoursOfShow(ColourLook? look) => GStorage.putSetting(
        SettingsKeys.showColours,
        jsonEncode({..._showColours, '$bangumiId': ?look?.encode()}
          ..removeWhere((id, _) => look == null && id == '$bangumiId')),
      );

  bool _ownsInitialization(AsyncSession initialization, Player player) {
    return initialization.isActive && playback.isCurrentPlayer(player);
  }

  Future<void> setShader(SuperResolutionMode mode, {Player? player}) async {
    await playback.setShader(
      mode,
      player: player,
    );
  }

  /// The volume of a phone is the volume of the player, and shows on it.
  Future<void> _followSystemVolume(
      AsyncSession initialization, Player player) async {
    await FlutterVolumeController.getVolume().then((value) {
      playback.volume = (value ?? 0.0) * 100;
    });
    if (!_ownsInitialization(initialization, player)) return;

    await FlutterVolumeController.updateShowSystemUI(false);
    if (!_ownsInitialization(initialization, player)) {
      await FlutterVolumeController.updateShowSystemUI(true);
      return;
    }

    FlutterVolumeController.addListener((volume) {
      if (!_ownsInitialization(initialization, player)) return;
      if (panel.volumeSeeking) {
        return;
      }
      playback.applyExternalVolume(volume * 100);
      if (!panel.volumeSeeking) {
        panel.showVolume = true;
        hideVolumeUITimer?.cancel();
        hideVolumeUITimer = Timer(const Duration(seconds: 1), () {
          panel.showVolume = false;
          hideVolumeUITimer = null;
        });
      }
    }, category: AudioSessionCategory.playback, emitOnStart: false);
  }

  Future<void> setPlaybackSpeed(double playerSpeed) async {
    await playback.setPlaybackSpeed(playerSpeed);
  }

  Future<void> setVolume(double value) async {
    await playback.setVolume(value);
    _clearMuteIfNeeded(value);
  }

  void syncPlaybackState() {
    playback.syncPlaybackState();
  }

  Future<void> playOrPause() async {
    await playback.playOrPause(pause: pause, play: play);
  }

  Future<void> seek(Duration duration, {bool enableSync = true}) =>
      seeking.seekTo(duration, enableSync: enableSync);

  Future<void> seekBy(Duration offset, {bool enableSync = true}) =>
      seeking.seekBy(offset, enableSync: enableSync);

  Future<void> _onSeekCompleted(bool enableSync) async {
    if (!isDesktop) _tellPip();
    if (syncplay.hasSession) {
      setSyncPlayCurrentPosition();
      if (enableSync) {
        await requestSyncPlaySync(doSeek: true);
      }
    }
  }

  Future<void> pause({bool enableSync = true}) async {
    final player = playback.mediaPlayer;
    if (player == null) return;
    try {
      await player.pause();
    } catch (_) {
      return;
    }
    playback.playing = false;
    if (syncplay.hasSession) {
      setSyncPlayCurrentPosition();
      if (enableSync) {
        await requestSyncPlaySync();
      }
    }
  }

  Future<void> play({bool enableSync = true}) async {
    final player = playback.mediaPlayer;
    if (player == null) return;
    try {
      await player.play();
    } catch (_) {
      return;
    }
    playback.playing = true;
    if (syncplay.hasSession) {
      setSyncPlayCurrentPosition();
      if (enableSync) {
        await requestSyncPlaySync();
      }
    }
  }

  @override
  void dispose() {
    beginShutdown();
  }

  /// Starts the idempotent player shutdown without blocking route navigation.
  ///
  /// Native media and audio-session cleanup may finish after the route is
  /// removed. Immediate ownership detachment happens synchronously before this
  /// method returns.
  void beginShutdown() {
    _pipState?.call();
    _pipState = null;
    if (!isDesktop) unawaited(PhonePip.instance.detach());
    _initializations.close();
    if (_shutdownFuture != null) {
      return;
    }
    final shutdown = _shutdownResources();
    _shutdownFuture = shutdown;
    unawaited(
      shutdown.catchError((Object error, StackTrace stackTrace) {
        KazumiLogger().e(
          'PlayerController: failed to dispose asynchronously',
          error: error,
          stackTrace: stackTrace,
        );
      }),
    );
  }

  Future<void> _shutdownResources() async {
    await Future.wait([
      _releasePlaybackResources(),
      syncplay.dispose(),
    ]);
  }

  Future<void> _releasePlaybackResources() async {
    hideVolumeUITimer?.cancel();
    _volumeGestureSyncTimer?.cancel();
    if (!isDesktop) FlutterVolumeController.removeListener();
    await Future.wait([
      audioController.deactivate(),
      playback.stop(),
      _restoreSystemVolumeUi(),
    ]);
  }

  Future<void> _restoreSystemVolumeUi() async {
    if (isDesktop) return;
    try {
      await FlutterVolumeController.updateShowSystemUI(true);
    } catch (error, stackTrace) {
      KazumiLogger().w(
        'PlayerController: failed to restore the system volume UI',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> stop() async {
    _initializations.cancel();
    await _releasePlaybackResources();
  }

  Future<Uint8List?> screenshotPng() => playback.still();

  void setButtonForwardTime(int time) {
    playback.buttonSkipTime = time;
    GStorage.putSetting(SettingsKeys.buttonSkipTime, time);
  }

  void setArrowKeyForwardTime(int time) {
    playback.arrowKeySkipTime = time;
    GStorage.putSetting(SettingsKeys.arrowKeySkipTime, time);
  }

  Future<void> launchExternalPlayer() async {
    KazumiDialog.showToast(message: 'Opening Apple\'s player');
    if (await ExternalPlayer.open(
      videoUrl,
      headers: headers,
      position: playback.playerPosition,
    )) {
      await pause();
    } else {
      KazumiDialog.showToast(
          message: 'Apple\'s player can\'t open this kind of video');
    }
  }

  Future<void> createSyncPlayRoom(String room, String username,
      Future<void> Function(int episode) changeEpisode) async {
    await syncplay.createRoom(
      room,
      username,
      changeEpisode,
    );
  }

  void setSyncPlayCurrentPosition(
      {bool? forceSyncPlaying, double? forceSyncPosition}) {
    syncplay.setCurrentPosition(
      forceSyncPlaying: forceSyncPlaying,
      forceSyncPosition: forceSyncPosition,
    );
  }

  Future<void> setSyncPlayPlayingBangumi(
      {bool? forceSyncPlaying, double? forceSyncPosition}) async {
    await syncplay.setPlayingBangumi(
      forceSyncPlaying: forceSyncPlaying,
      forceSyncPosition: forceSyncPosition,
    );
  }

  Future<void> requestSyncPlaySync({bool? doSeek}) async {
    await syncplay.requestSync(doSeek: doSeek);
  }

  Future<bool> sendSyncPlayChatMessage(String message) =>
      syncplay.sendChatMessage(message);

  Future<void> exitSyncPlayRoom() async {
    await syncplay.exitRoom();
  }
}
