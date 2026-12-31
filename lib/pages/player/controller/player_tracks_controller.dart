import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_client.dart'
    show ModuleSubtitles;
import 'package:kazumi/services/player/subtitle_style.dart';
import 'package:kazumi/services/player/track_names.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:media_kit/media_kit.dart';

/// The sound tracks and the subtitles of the video that plays.
///
/// What is chosen here is chosen for the videos to come as well, as far as they
/// have it.
class PlayerTracksController extends ChangeNotifier {
  NativePlayer? _mpv;
  StreamSubscription<Tracks>? _changes;
  bool _wishesMet = false;

  /// Subtitles that a server has beside the video, until the video is open.
  List<ModuleSubtitles> _offered = const [];

  List<NamedTrack> audio = const [];
  List<NamedTrack> subtitles = const [];

  /// The [NamedTrack.id] of the ones that are on, [off] for none.
  String audioId = off;
  String subtitleId = off;

  static const off = 'no';

  /// For subtitles that don't bring a style, in a picture 720 high.
  static const _basics = {
    'sub-font': 'Helvetica Neue',
    'sub-font-size': '42',
    'sub-margin-y': '34',
  };

  SubtitleStyle _style =
      SubtitleStyle.decode(GStorage.getSetting(SettingsKeys.subtitleStyle));
  SubtitleStyle get style => _style;

  /// A slider calls this with every step it passes, and [keepStyle] at the end.
  void showStyle(SubtitleStyle style) {
    if (style == _style) return;
    final before = _style.properties;
    _style = style;
    unawaited(_dress({
      for (final MapEntry(:key, :value) in style.properties.entries)
        if (before[key] != value) key: value,
    }));
    _putSubtitles();
    notifyListeners();
  }

  Future<void> _dress(Map<String, String> changed) async {
    final mpv = _mpv;
    if (mpv == null) return;
    for (final MapEntry(:key, :value) in changed.entries) {
      await mpv.setProperty(key, value);
    }
    // For this one mpv begins anew, and forgets the line that is on the screen.
    // It reads it again for a track that is turned on.
    final track = subtitleId;
    if (!changed.containsKey('sub-ass-override') || track == off) return;
    await mpv.setProperty('sid', off);
    if (identical(_mpv, mpv) && subtitleId == track) {
      await mpv.setProperty('sid', track);
    }
  }

  void keepStyle() => unawaited(
      GStorage.putSetting(SettingsKeys.subtitleStyle, _style.encode()));

  static TrackWish get _audioWish =>
      TrackWish.decode(GStorage.getSetting(SettingsKeys.audioTrack));
  static TrackWish get _subtitleWish =>
      TrackWish.decode(GStorage.getSetting(SettingsKeys.subtitles));

  /// Before a video is opened with [player]. The subtitles beside a file are
  /// found without [subtitleFolder], and would be there twice with it.
  Future<void> prepare(
    Player player, {
    String? subtitleFolder,
    List<ModuleSubtitles> offered = const [],
  }) async {
    unawaited(_changes?.cancel());
    final mpv = _mpv = player.platform as NativePlayer;
    _wishesMet = false;
    _offered = offered;
    audio = subtitles = const [];
    audioId = subtitleId = off;
    _changes = player.stream.tracks.listen((tracks) => _update(mpv, tracks));
    final wanted = _subtitleWish;
    for (final MapEntry(:key, :value) in {
      ..._basics,
      ..._style.properties,
      'sub-pos': '${_place = _wantedPlace}',
      // The app has a folder for each video, but people keep a whole season in
      // one.
      'sub-auto': isDesktop ? 'fuzzy' : 'all',
      'sub-file-paths': subtitleFolder ?? '',
      'alang': _audioWish.language,
      'slang': wanted.language,
      'sid': wanted.isOff ? off : 'auto',
    }.entries) {
      if (!identical(_mpv, mpv)) return;
      await mpv.setProperty(key, value);
    }
  }

  Future<void> _update(NativePlayer mpv, Tracks tracks) async {
    if (!identical(_mpv, mpv)) return;
    bool real(String id) => int.tryParse(id) != null;
    audio = nameTracks([
      for (final track in tracks.audio)
        if (real(track.id))
          (
            id: track.id,
            title: track.title,
            language: track.language,
            channels: track.channelscount,
          ),
    ]);
    subtitles = nameTracks([
      for (final track in tracks.subtitle)
        if (real(track.id))
          (
            id: track.id,
            title: track.title,
            language: track.language,
            channels: null,
          ),
    ]);
    try {
      if (audio.isNotEmpty || subtitles.isNotEmpty) await _addOffered(mpv);
      if (!_wishesMet && (audio.isNotEmpty || subtitles.isNotEmpty)) {
        _wishesMet = true;
        if (_audioWish.among(audio) case final track?) {
          await mpv.setProperty('aid', track.id);
        }
        if (_subtitleWish.among(subtitles) case final track?) {
          await mpv.setProperty('sid', track.id);
        }
      }
      final audioNow = await _chosenBy(mpv, 'aid');
      final subtitleNow = await _chosenBy(mpv, 'sid');
      if (!identical(_mpv, mpv)) return;
      audioId = audioNow;
      subtitleId = subtitleNow;
    } catch (e) {
      KazumiLogger().w('PlayerTracksController: failed to read the tracks',
          error: e);
    }
    notifyListeners();
  }

  /// The track that mpv has turned on. The list of tracks can be there a moment
  /// before it has chosen, and until then it says "auto".
  Future<String> _chosenBy(NativePlayer mpv, String kind) async {
    for (var tries = 0; tries < 100 && identical(_mpv, mpv); tries++) {
      final id = await mpv.getProperty(kind);
      if (id != 'auto') return id;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return off;
  }

  /// Each of them makes the list of tracks longer, which ends up in [_update]
  /// again.
  Future<void> _addOffered(NativePlayer mpv) async {
    final offered = _offered;
    if (offered.isEmpty) return;
    _offered = const [];
    final wish = _subtitleWish;
    final named = nameTracks([
      for (final (i, subtitles) in offered.indexed)
        (
          id: '$i',
          title: subtitles.label,
          language: subtitles.language,
          channels: null,
        ),
    ]);
    var shown = wish.among(named);
    if (shown == null &&
        !wish.isOff &&
        await _chosenBy(mpv, 'sid') == off) {
      // Somebody who has never chosen any sees some, as with a file.
      shown = inLanguage(named, [
            wish.language,
            WidgetsBinding.instance.platformDispatcher.locale.languageCode,
          ]) ??
          named.first;
    }
    for (final (i, subtitles) in offered.indexed) {
      if (!identical(_mpv, mpv)) return;
      await mpv.command([
        'sub-add',
        '${subtitles.address}',
        shown?.id == '$i' ? 'select' : 'auto',
        subtitles.label,
        subtitles.language,
      ]);
    }
  }

  /// Puts the subtitles higher by [part] of the picture, clear of the controls.
  void lift(double part) {
    _lifted = part;
    _putSubtitles();
  }

  /// How much of the picture the black bar at the bottom covers.
  set bars(double part) {
    if (part == _bars) return;
    _bars = part;
    _putSubtitles();
    notifyListeners();
  }

  bool get hasBars => _bars > 0;

  /// Whether the subtitles stand on the black bar, not on the picture.
  bool get isBelowPicture =>
      GStorage.getSetting(SettingsKeys.subtitlesOnBar);

  Future<void> putBelowPicture(bool below) async {
    await GStorage.putSetting(SettingsKeys.subtitlesOnBar, below);
    _putSubtitles();
    notifyListeners();
  }

  void _putSubtitles() {
    final place = _wantedPlace;
    if (place == _place) return;
    _place = place;
    unawaited(_mpv?.setProperty('sub-pos', '$place'));
  }

  int get _wantedPlace {
    final own = (isBelowPicture ? 0.0 : _bars) + _style.height / 100;
    final part = math.max(_style.movesUp ? _lifted : 0.0, own);
    return (100 - 100 * part.clamp(0.0, 0.9)).round();
  }

  double _lifted = 0;
  double _bars = 0;
  int _place = 100;

  Future<void> chooseAudio(NamedTrack track) async {
    audioId = track.id;
    notifyListeners();
    await _mpv?.setProperty('aid', track.id);
    await GStorage.putSetting(SettingsKeys.audioTrack, track.wish.encode());
  }

  /// Null turns them off.
  Future<void> chooseSubtitles(NamedTrack? track) async {
    subtitleId = track?.id ?? off;
    notifyListeners();
    await _mpv?.setProperty('sid', subtitleId);
    await GStorage.putSetting(SettingsKeys.subtitles,
        (track?.wish ?? const TrackWish.off()).encode());
  }

  /// Shows the subtitles in the file at [path].
  Future<void> addSubtitles(String path) async {
    await _mpv?.command(['sub-add', path, 'select']);
    // They are chosen by themselves the next time, unless subtitles are off.
    if (_subtitleWish.isOff) {
      await GStorage.putSetting(SettingsKeys.subtitles, '');
    }
  }

  /// When the player goes away.
  void release() {
    unawaited(_changes?.cancel());
    _changes = null;
    _offered = const [];
    _mpv = null;
  }
}
