// ignore_for_file: library_private_types_in_public_api

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/painting.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/pages/player/controller/player_debug_controller.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/pages/player/controller/player_tracks_controller.dart';
import 'package:kazumi/bean/widget/coloured.dart';
import 'package:kazumi/services/player/cinema_bars.dart';
import 'package:kazumi/services/player/colour_look.dart';
import 'package:kazumi/services/player/colour_steps.dart';
import 'package:kazumi/services/modules/module_client.dart'
    show ModuleSubtitles;
import 'package:kazumi/services/shaders/shader_asset_service.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/network/proxy_utils.dart';
import 'package:kazumi/services/player/playback_cache_policy.dart';
import 'package:kazumi/services/player/player_error_mapper.dart';
import 'package:kazumi/services/player/upscaled_size.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:mobx/mobx.dart';
import 'package:kazumi/utils/media.dart';
import 'package:kazumi/utils/platform.dart';

part 'player_playback_controller.g.dart';

class PlayerPlaybackController = _PlayerPlaybackController
    with _$PlayerPlaybackController;

final class _OwnedPlayer {
  _OwnedPlayer(this.player);

  final Player player;
  Future<void>? _disposeFuture;

  Future<void> dispose() {
    return _disposeFuture ??= _dispose();
  }

  Future<void> _dispose() async {
    try {
      await player.dispose();
    } catch (error, stackTrace) {
      KazumiLogger().e(
        'PlayerPlaybackController: failed to dispose media player',
        error: error,
        stackTrace: stackTrace,
      );
      try {
        await player.stop();
      } catch (_) {}
    }
  }
}

abstract class _PlayerPlaybackController with Store {
  _PlayerPlaybackController({
    required this.shaderAssetService,
    required this.debug,
    required this.videoUrl,
    required this.headers,
    required this.shownAddress,
    required this.shownOf,
    required this.isLocalPlayback,
    required this.isPrivate,
  });

  final ShaderAssetService shaderAssetService;
  final PlayerDebugController debug;
  final String Function() videoUrl;
  final Map<String, String> Function() headers;

  /// The address as it may be shown and logged.
  final String Function() shownAddress;

  /// The same for whatever the player says, null for what may not be seen.
  final String? Function(String text) shownOf;
  final bool Function() isLocalPlayback;

  /// Whether it comes from a module.
  final bool Function() isPrivate;
  late final PlaybackCachePolicy cachePolicy = PlaybackCachePolicy(
    isLocalPlayback: isLocalPlayback,
    currentPlayer: () => mediaPlayer,
  );

  /// Its sound and subtitles.
  final tracks = PlayerTracksController();

  _OwnedPlayer? _ownedPlayer;
  Player? get mediaPlayer => _ownedPlayer?.player;
  VideoController? videoController;

  /// Where the video is shown, in pixels of the screen, and how it fills that.
  Size _shown = Size.zero;
  BoxFit _shownFit = BoxFit.contain;

  /// What the video is drawn at while it is upscaled, and the size it had then.
  Size? _upscaled;
  Size _upscaledFrom = Size.zero;
  bool _redrawn = false;

  /// The colours of the picture, which the player draws below the subtitles.
  ColourLook _colour = ColourLook.original;
  late final ColourSteps _colourSteps =
      ColourSteps(shaderAssetService.shadersDirectory);

  /// The step for [_drawnColour], null for the original.
  String? _colourStep;
  ColourLook _drawnColour = ColourLook.original;
  bool _isRough = false;
  bool _isColouring = false;
  Timer? _fineTimer;

  /// How much of the height each black bar covers, 0 without them.
  final bars = ValueNotifier<double>(0);
  Timer? _drawTimer;
  Timer? _paceTimer;
  Timer? _pictureTimer;
  StreamSubscription<VideoParams>? _videoParams;

  bool hAenable = true;
  late String hardwareDecoder;
  bool autoPlay = true;
  bool playerDebugMode = false;
  int buttonSkipTime = 80;
  int arrowKeySkipTime = 10;

  /// 历史记录传入的 offset
  int startOffset = 0;

  /// 当前超分辨率模式
  @observable
  SuperResolutionMode superResolutionMode = SuperResolutionMode.off;

  @observable
  double volume = -1;

  /// 手势调节时的精确音量，避免 UI 节流导致累计误差
  double preciseVolume = -1;

  @observable
  bool loading = true;
  @observable
  bool playing = false;
  @observable
  bool isBuffering = true;
  @observable
  bool completed = false;

  /// Why the video can't be played, in words for the screen.
  @observable
  String? failure;
  @observable
  Duration currentPosition = Duration.zero;
  @observable
  Duration buffer = Duration.zero;
  @observable
  Duration duration = Duration.zero;
  @observable
  double playerSpeed = 1.0;

  bool isCurrentPlayer(Player player) {
    return identical(mediaPlayer, player);
  }

  Future<Player?> _discardIfNotCurrent(_OwnedPlayer candidate) async {
    if (identical(_ownedPlayer, candidate)) {
      return candidate.player;
    }
    await candidate.dispose();
    return null;
  }

  Future<void> _cancelDebugInfo() async {
    try {
      await debug.cancel();
    } catch (_) {}
  }

  @action
  void resetForInit() {
    playing = false;
    loading = true;
    isBuffering = true;
    currentPosition = Duration.zero;
    buffer = Duration.zero;
    duration = Duration.zero;
    completed = false;
    failure = null;
    startOffset = 0;
  }

  /// 本次会话是否从距结尾 [nearEndWatchedThreshold] 以内的位置起播。
  /// 这样的"播放完成"并非真正看完，应从头重播而非切下一集
  bool get resumedNearEnd {
    if (startOffset <= 0 || duration <= Duration.zero) {
      return false;
    }
    return Duration(seconds: startOffset) >= duration - nearEndWatchedThreshold;
  }

  /// 从头重播当前视频。[startOffset] 在重播落地后才归零，
  /// 避免自动连播在此期间抢先触发
  Future<void> restartFromBeginning() async {
    final player = mediaPlayer;
    if (player == null) {
      return;
    }
    try {
      await player.seek(Duration.zero);
      if (!isCurrentPlayer(player)) {
        return;
      }
      await player.play();
      startOffset = 0;
    } catch (e) {
      KazumiLogger()
          .w('PlayerController: failed to restart from beginning', error: e);
    }
  }

  bool get playerPlaying {
    try {
      return mediaPlayer?.state.playing ?? false;
    } catch (_) {
      return false;
    }
  }

  bool get playerBuffering {
    try {
      return mediaPlayer?.state.buffering ?? false;
    } catch (_) {
      return false;
    }
  }

  bool get playerCompleted {
    try {
      return mediaPlayer?.state.completed ?? false;
    } catch (_) {
      return false;
    }
  }

  double get playerVolume {
    try {
      return mediaPlayer?.state.volume ?? volume;
    } catch (_) {
      return volume;
    }
  }

  Duration get playerPosition {
    try {
      return mediaPlayer?.state.position ?? currentPosition;
    } catch (_) {
      return currentPosition;
    }
  }

  Duration get playerBuffer {
    try {
      return mediaPlayer?.state.buffer ?? buffer;
    } catch (_) {
      return buffer;
    }
  }

  Duration get playerDuration {
    try {
      return mediaPlayer?.state.duration ?? duration;
    } catch (_) {
      return duration;
    }
  }

  Future<Player?> createVideoController({
    required bool Function() canInstall,
    int offset = 0,
    String? subtitleFolder,
    List<ModuleSubtitles> subtitles = const [],
  }) async {
    startOffset = offset;
    superResolutionMode = SuperResolutionMode.fromStorageValue(
      GStorage.getSetting(SettingsKeys.defaultSuperResolutionMode),
    );
    hAenable = GStorage.getSetting(SettingsKeys.hAenable);
    hardwareDecoder = chosenDecoder();
    autoPlay = GStorage.getSetting(SettingsKeys.autoPlay);
    playerDebugMode = GStorage.getSetting(SettingsKeys.playerDebugMode);

    if (!canInstall()) {
      return null;
    }
    final candidate = _OwnedPlayer(
      Player(
        configuration: PlayerConfiguration(
          bufferSize: cachePolicy.bufferSize,
          osc: false,
          logLevel: MPVLogLevel.values[debug.playerLogLevel],
          // mpv draws the subtitles, in the style and the places they ask for.
          libass: true,
        ),
      ),
    );
    final player = candidate.player;
    if (!canInstall()) {
      await candidate.dispose();
      return null;
    }
    _ownedPlayer = candidate;
    cachePolicy.startWatching();

    try {
      debug.playerLog.clear();
      await debug.setup(
        player,
        isCurrentPlayer: isCurrentPlayer,
        playerDebugMode: playerDebugMode,
        shownOf: shownOf,
      );
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }

      var pp = player.platform as NativePlayer;
      // media-kit 默认启用硬盘作为双重缓存，这可以维持大缓存的前提下减轻内存压力
      // media-kit 内部硬盘缓存目录按照 Linux 配置，这导致该功能在其他平台上被损坏
      // 该设置可以在所有平台上正确启用双重缓存
      await pp.setProperty("demuxer-cache-dir", await getPlayerTempPath());
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }
      await pp.setProperty(
          "gpu-shader-cache-dir", await getPlayerShaderCachePath());
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }
      await cachePolicy.apply();
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }
      if (isLocalPlayback()) {
        // It would copy the whole file to another place on the phone.
        await pp.setProperty('cache', 'no');
      } else {
        // Many sites name the parts of a video like pictures or pages, or give
        // them no ending at all. Newer versions of FFmpeg refuse those.
        await pp.command(
            ['change-list', 'demuxer-lavf-o', 'append', 'extension_picky=0']);
        // The five seconds of media_kit are short for a phone out and about.
        await pp.setProperty('network-timeout', '15');
      }
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }
      await pp.setProperty("af", "scaletempo2=max-speed=8");
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }
      final bool proxyEnable = GStorage.getSetting(SettingsKeys.proxyEnable);
      if (proxyEnable) {
        final String proxyUrl = GStorage.getSetting(SettingsKeys.proxyUrl);
        final formattedProxy = ProxyUtils.getFormattedProxyUrl(proxyUrl);
        if (formattedProxy != null) {
          await pp.setProperty("http-proxy", formattedProxy);
          if (!isCurrentPlayer(player)) {
            return await _discardIfNotCurrent(candidate);
          }
          KazumiLogger().i('Player: HTTP proxy set to $formattedProxy');
        }
      }

      await player.setAudioTrack(
        AudioTrack.auto(),
      );
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }

      videoController ??= VideoController(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hAenable,
          hwdec: hAenable ? hardwareDecoder : 'no',
        ),
      );
      player.setPlaylistMode(PlaylistMode.none);
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }

      // The frame always has the shape of the video, give or take a pixel.
      await pp.setProperty('keepaspect', 'no');
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }
      _forgetDrawnSize();
      _videoParams = player.stream.videoParams.listen((_) {
        // media_kit has answered with the video's own size by then.
        _drawAsShownAfter(const Duration(milliseconds: 50));
      });

      bool showPlayerError = GStorage.getSetting(SettingsKeys.showPlayerError);
      player.stream.error.listen((event) {
        if (!isCurrentPlayer(player)) return;
        final reason = PlayerErrorMapper.whyNotOpened(
          event,
          isFile: isLocalPlayback(),
          isFromServer: isPrivate(),
        );
        final shown = shownOf(event) ?? 'about what the server is told';
        // Once it is open, a part that is missing doesn't end it.
        if (reason != null && player.state.tracks.video.length <= 2) {
          failure = reason;
        } else if (showPlayerError) {
          KazumiDialog.showToast(
              message: 'Player error $shown ${shownAddress()}',
              duration: const Duration(seconds: 5),
              showActionButton: true);
        }
        KazumiLogger().e(
            'PlayerController: Player intent error ${shownAddress()}',
            error: shown);
      });

      if (drawsColours && _drawnColour != _colour) {
        await _writeColour(_colour, rough: false);
      }
      if (superResolutionMode != SuperResolutionMode.off ||
          _colourStep != null) {
        await setShader(superResolutionMode, player: player);
        if (!isCurrentPlayer(player)) {
          return await _discardIfNotCurrent(candidate);
        }
      }

      await tracks.prepare(player,
          subtitleFolder: subtitleFolder, offered: subtitles);
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }

      await player.open(
        Media(
          videoUrl(),
          httpHeaders: headers().isEmpty ? null : headers(),
          start: Duration(seconds: offset),
        ),
        play: autoPlay,
      );
      if (!isCurrentPlayer(player)) {
        return await _discardIfNotCurrent(candidate);
      }

      _expectPicture(player);

      if (cachePolicy.networkAutomatic) {
        KazumiDialog.showToast(message: 'Low memory mode turned on for mobile data. You can turn it off in Playback settings');
      }

      return player;
    } catch (error, stackTrace) {
      if (identical(_ownedPlayer, candidate)) {
        cachePolicy.stopWatching();
        tracks.release();
        _forgetDrawnSize();
        _ownedPlayer = null;
        videoController = null;
      }
      await candidate.dispose();
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// A server can keep the player waiting for ever without an error.
  void _expectPicture(Player player) {
    _pictureTimer?.cancel();
    if (!isPrivate()) return;
    _pictureTimer = Timer(const Duration(seconds: 30), () {
      if (!isCurrentPlayer(player) || failure != null) return;
      if (videoSize.isEmpty && playerPosition <= Duration.zero) {
        failure = PlayerErrorMapper.wentQuiet;
      }
    });
  }

  /// This computer couldn't keep up with drawing in 4K.
  bool _tooSlowFor4K = false;

  bool _in4K(SuperResolutionMode mode) =>
      mode == SuperResolutionMode.ultra && !_tooSlowFor4K;

  /// Whether the player can draw the colours itself. Without the graphics chip
  /// it can't, and the app has to colour the whole picture afterwards.
  bool get drawsColours => hAenable;

  /// Shows the picture in the colours of [look]. A slider calls this with every
  /// step it passes, so only the latest one counts.
  void showColour(ColourLook look) {
    if (look == _colour) return;
    // The next change so soon is a slider on its way.
    final rough = _fineTimer?.isActive ?? false;
    _colour = look;
    _fineTimer?.cancel();
    _fineTimer = Timer(const Duration(milliseconds: 220), () {
      if (_isRough) unawaited(_drawColour(rough: false));
    });
    unawaited(_drawColour(rough: rough));
  }

  Future<void> _drawColour({required bool rough}) async {
    if (_isColouring || !drawsColours) return;
    _isColouring = true;
    try {
      do {
        final look = _colour;
        await _writeColour(look, rough: rough);
        final player = mediaPlayer;
        if (player == null) return;
        await _applySteps(player, superResolutionMode);
      } while (_drawnColour != _colour);
    } catch (e) {
      KazumiLogger().w('PlayerController: failed to colour', error: e);
    } finally {
      _isColouring = false;
    }
  }

  Future<void> _writeColour(ColourLook look, {required bool rough}) async {
    _colourStep =
        look.isOriginal ? null : await _colourSteps.write(look, rough: rough);
    _drawnColour = look;
    _isRough = rough && !look.isOriginal;
  }

  /// Everything that is done to the picture: upscaling, colours and bars.
  Future<void> _applySteps(Player player, SuperResolutionMode mode) async {
    final steps = [
      if (mode.isOn) ...mode.shaders,
      ?_colourStep,
      if (bars.value > 0) 'Starumi_Bars.glsl',
    ];
    final mpv = player.platform as NativePlayer;
    await mpv.command(steps.isEmpty
        ? ['change-list', 'glsl-shaders', 'clr', '']
        : [
            'change-list',
            'glsl-shaders',
            'set',
            buildShadersAbsolutePath(
                shaderAssetService.shadersDirectory.path, steps),
          ]);
  }

  /// The bars belong to Ultra, and can be turned off.
  void _measureBars(SuperResolutionMode mode) {
    bars.value = drawsColours &&
            mode == SuperResolutionMode.ultra &&
            GStorage.getSetting(SettingsKeys.cinemaBars)
        ? CinemaBars.partOf(videoSize)
        : 0;
    tracks.bars = bars.value;
  }

  /// Whether the video isn't as wide as in the cinema already.
  bool get canHaveBars => drawsColours && CinemaBars.partOf(videoSize) > 0;

  Future<void> setCinemaBars(bool on) async {
    await GStorage.putSetting(SettingsKeys.cinemaBars, on);
    final player = mediaPlayer;
    if (player == null) return;
    _measureBars(superResolutionMode);
    await _applySteps(player, superResolutionMode);
  }

  Future<void> setShader(SuperResolutionMode mode, {Player? player}) async {
    // Chosen by hand, so it may try again. The next episode doesn't.
    if (player == null) _tooSlowFor4K = false;
    final currentPlayer = player ?? mediaPlayer;
    if (currentPlayer == null) return;
    try {
      var pp = currentPlayer.platform as NativePlayer;
      await pp.waitForPlayerInitialization;
      await pp.waitForVideoControllerInitializationIfAttached;
      if (!identical(mediaPlayer, currentPlayer)) {
        return;
      }
      // The size comes first: only a change of shaders redraws a paused picture.
      await _drawAsShown(mode);
      if (!identical(mediaPlayer, currentPlayer)) {
        return;
      }
      _measureBars(mode);
      await _applySteps(currentPlayer, mode);
      superResolutionMode = mode;
      _watchPace(mode);
    } catch (e) {
      KazumiLogger().w('PlayerController: failed to set shader', error: e);
    }
  }

  /// Goes down a level when the graphics card can't keep up with the strongest,
  /// so that the video stays smooth.
  void _watchPace(SuperResolutionMode mode) {
    _paceTimer?.cancel();
    _paceTimer = null;
    if (mode != SuperResolutionMode.ultra) return;
    const pause = Duration(seconds: 4);
    int? before;
    var slow = 0;
    _paceTimer = Timer.periodic(pause, (timer) async {
      final player = mediaPlayer;
      if (player == null || superResolutionMode != mode) {
        timer.cancel();
        return;
      }
      // The first frames take long, as the steps have to be prepared.
      if (!playing || isBuffering || _upscaled == null) {
        before = null;
        return;
      }
      int dropped;
      try {
        dropped = int.parse(await (player.platform as NativePlayer)
            .getProperty('frame-drop-count'));
      } catch (_) {
        return;
      }
      if (!isCurrentPlayer(player) || !timer.isActive) return;
      final last = before;
      before = dropped;
      if (last == null) return;
      // One in ten of a usual video.
      slow = dropped - last > pause.inSeconds * 2.4 * playerSpeed ? slow + 1 : 0;
      if (slow < 2) return;
      if (!_tooSlowFor4K) {
        _tooSlowFor4K = true;
        slow = 0;
        before = null;
        final from = _upscaled;
        _drawAsShownAfter(Duration.zero);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        // A screen in 4K leaves nothing to save.
        if (_upscaled != from) {
          KazumiDialog.showToast(
              message:
                  '4K is too much for this computer, so Ultra now draws at the size of your screen');
          return;
        }
      }
      if (!timer.isActive) return;
      timer.cancel();
      await setShader(SuperResolutionMode.quality);
      KazumiDialog.showToast(
          message: 'Ultra is too much for this computer, so upscaling is now on Quality');
    });
  }

  /// The size each frame is drawn at, as the player reports it.
  Size? get drawnSize {
    final size = videoController?.rect.value?.size;
    return size == null || size.isEmpty ? null : size;
  }

  /// The size of the video itself.
  Size get videoSize {
    final VideoParams? params;
    try {
      params = mediaPlayer?.state.videoParams;
    } catch (_) {
      return Size.zero;
    }
    final size = Size(
      (params?.dw ?? 0).toDouble(),
      (params?.dh ?? 0).toDouble(),
    );
    final turned = params?.rotate == 90 || params?.rotate == 270;
    return turned ? size.flipped : size;
  }

  /// The view that shows the video calls this with every size it gets.
  void showVideoIn(Size shown, BoxFit fit) {
    if (shown == _shown && fit == _shownFit) {
      return;
    }
    _shown = shown;
    _shownFit = fit;
    // Turning the phone passes through several sizes.
    _drawAsShownAfter(const Duration(milliseconds: 300));
  }

  void _drawAsShownAfter(Duration delay) {
    _drawTimer?.cancel();
    _drawTimer = Timer(delay, () async {
      try {
        await _drawAsShown(superResolutionMode);
        final before = bars.value;
        _measureBars(superResolutionMode);
        final player = mediaPlayer;
        if (bars.value != before && player != null) {
          await _applySteps(player, superResolutionMode);
        }
      } catch (e) {
        KazumiLogger()
            .w('PlayerController: failed to resize the picture', error: e);
      }
    });
  }

  /// Draws the video as large as it is shown while [mode] is on, and at its own
  /// size otherwise.
  Future<void> _drawAsShown(SuperResolutionMode mode) async {
    final player = mediaPlayer;
    final controller = videoController;
    final video = videoSize;
    if (player == null || controller == null || video.isEmpty) {
      return;
    }
    // Without hardware decoding the frames never reach the graphics chip, and
    // the shaders don't run.
    final size = hAenable && mode.isOn
        ? upscaledSize(
            video: video,
            shown: _shown,
            fit: _shownFit,
            in4K: _in4K(mode),
          )
        : null;
    if (size == _upscaled && (size == null || video == _upscaledFrom)) {
      return;
    }
    // When the video changes size, media_kit goes back to that size but still
    // believes in ours, and wouldn't pass the same one on again.
    if (size == null || size == _upscaled) {
      await controller.setSize();
    }
    _upscaled = size;
    _upscaledFrom = video;
    if (size != null) {
      await controller.setSize(
        width: size.width.toInt(),
        height: size.height.toInt(),
      );
    }
    if (isCurrentPlayer(player) && !player.state.playing) {
      // A paused picture is only drawn again when a setting changes. The video
      // fills the frame, so this one makes no difference to it.
      _redrawn = !_redrawn;
      await (player.platform as NativePlayer)
          .setProperty('video-align-x', _redrawn ? '0.1' : '0');
    }
  }

  /// What upscaling does to the video that is playing, in one line, or null
  /// when there is nothing to tell. [screen] is the whole screen, in pixels.
  Future<String?> describeUpscaling(Size screen) async {
    final video = videoSize;
    if (!superResolutionMode.isOn || video.isEmpty) {
      return null;
    }
    if (!hAenable) {
      return 'Upscaling needs hardware decoding, which is off in Playback settings';
    }
    final wanted = _upscaled;
    if (wanted == null) {
      final fullScreen = upscaledSize(
        video: video,
        shown: Size(screen.longestSide, screen.shortestSide),
        fit: _shownFit,
        in4K: _in4K(superResolutionMode),
      );
      return fullScreen == null
          ? superResolutionMode.offersMore
              ? 'This video already has as many pixels as your screen. Ultra draws it in 4K'
              : 'This video already has as many pixels as your screen'
          : 'Upscaling starts when you go full screen';
    }
    // The player reports the new size with the next frame it draws.
    for (var i = 0; i < 20 && drawnSize != wanted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return drawnSize == wanted
        ? 'Upscaled from ${pixels(video)} to ${is4K(wanted) ? '4K, ' : ''}${pixels(wanted)}'
        : null;
  }

  void _forgetDrawnSize() {
    _paceTimer?.cancel();
    _paceTimer = null;
    _drawTimer?.cancel();
    _drawTimer = null;
    unawaited(_videoParams?.cancel());
    _videoParams = null;
    _upscaled = null;
    _upscaledFrom = Size.zero;
  }

  Future<void> setPlaybackSpeed(double playerSpeed) async {
    this.playerSpeed = playerSpeed;
    try {
      mediaPlayer!.setRate(playerSpeed);
    } catch (e) {
      KazumiLogger()
          .e('PlayerController: failed to set playback speed', error: e);
    }
  }

  Future<void> setVolume(double value) async {
    updateVolume(value);
    await syncVolumeToDevice(preciseVolume >= 0 ? preciseVolume : volume);
  }

  @action
  void updateVolume(double value) {
    value = value.clamp(0.0, 100.0);
    preciseVolume = value;
    if (volume.toInt() == value.toInt()) {
      return;
    }
    volume = value;
  }

  /// 外部来源（硬件键、系统面板等）变更音量时同步，并清除手势缓存
  @action
  void applyExternalVolume(double value) {
    value = value.clamp(0.0, 100.0);
    preciseVolume = -1;
    volume = value;
  }

  void invalidatePreciseVolume() {
    preciseVolume = -1;
  }

  Future<void> syncVolumeToDevice([double? value]) async {
    final vol = (value ?? volume).clamp(0.0, 100.0);
    if (isDesktop) {
      // Other programs play too, so the volume of the computer stays as it is.
      await mediaPlayer?.setVolume(vol);
      if (vol > 0) await GStorage.putSetting(SettingsKeys.playerVolume, vol);
      return;
    }
    try {
      await FlutterVolumeController.setVolume(vol / 100);
    } catch (_) {}
  }

  @action
  void syncPlaybackState() {
    final player = mediaPlayer;
    if (player == null) return;

    final PlayerState state;
    try {
      state = player.state;
    } catch (_) {
      return;
    }
    if (playing != state.playing) {
      playing = state.playing;
    }
    if (isBuffering != state.buffering) {
      isBuffering = state.buffering;
    }
    if (currentPosition != state.position) {
      currentPosition = state.position;
    }
    if (buffer != state.buffer) {
      buffer = state.buffer;
    }
    if (duration != state.duration) {
      duration = state.duration;
    }
    if (completed != state.completed) {
      completed = state.completed;
    }
  }

  Future<void> playOrPause({
    required Future<void> Function() pause,
    required Future<void> Function() play,
  }) async {
    if (playerPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> stop() async {
    _pictureTimer?.cancel();
    cachePolicy.stopWatching();
    tracks.release();
    _forgetDrawnSize();
    final ownedPlayer = _ownedPlayer;
    _ownedPlayer = null;
    videoController = null;
    playing = false;
    loading = true;
    // media_kit stops playback as part of disposal before releasing native
    // resources. Debug subscriptions can be cancelled concurrently.
    await Future.wait([
      ownedPlayer?.dispose() ?? Future<void>.value(),
      _cancelDebugInfo(),
    ]);
  }

  /// The picture as it is on the screen, in the size of the video and without
  /// subtitles.
  Future<Uint8List?> still() async {
    final look = _colour, bar = bars.value;
    final picture = await screenshotPng();
    return picture == null || picture.isEmpty
        ? picture
        : await Coloured.paint(picture, look, bar: bar);
  }

  Future<Uint8List?> screenshotPng() async {
    final player = mediaPlayer;
    if (player == null) {
      return null;
    }
    // Encode the captured frame natively; PlayerState dimensions may be stale.
    return player.safeScreenshot(format: 'image/png');
  }

  /// The frame on the screen at [height] pixels, or null when there is none.
  /// The chapters of the video that is open.
  Future<List<({String title, Duration start})>> chapters() async {
    final mpv = mediaPlayer?.platform as NativePlayer?;
    if (mpv == null) return const [];
    final count = int.tryParse(await mpv.getProperty('chapter-list/count')) ?? 0;
    return [
      for (var i = 0; i < count && i < 100; i++)
        (
          title: await mpv.getProperty('chapter-list/$i/title'),
          start: Duration(
            milliseconds: ((double.tryParse(
                            await mpv.getProperty('chapter-list/$i/time')) ??
                        0) *
                    1000)
                .round(),
          ),
        ),
    ];
  }

  Future<ui.Image?> smallPicture({required int height}) async {
    try {
      final picture = await mediaPlayer?.safeScreenshot(format: 'image/jpeg');
      if (picture == null || picture.isEmpty) return null;
      final codec =
          await ui.instantiateImageCodec(picture, targetHeight: height);
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (e) {
      KazumiLogger().w('PlayerController: no small picture', error: e);
      return null;
    }
  }
}
