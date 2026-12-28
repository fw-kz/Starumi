// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'video_controller.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$VideoPageController on _VideoPageController, Store {
  Computed<List<PlayableEpisode>>? _$episodesComputed;

  @override
  List<PlayableEpisode> get episodes =>
      (_$episodesComputed ??= Computed<List<PlayableEpisode>>(
        () => super.episodes,
        name: '_VideoPageController.episodes',
      )).value;

  late final _$episodeCommentsListAtom = Atom(
    name: '_VideoPageController.episodeCommentsList',
    context: context,
  );

  @override
  ObservableList<EpisodeCommentItem> get episodeCommentsList {
    _$episodeCommentsListAtom.reportRead();
    return super.episodeCommentsList;
  }

  @override
  set episodeCommentsList(ObservableList<EpisodeCommentItem> value) {
    _$episodeCommentsListAtom.reportWrite(value, super.episodeCommentsList, () {
      super.episodeCommentsList = value;
    });
  }

  late final _$_loadingAtom = Atom(
    name: '_VideoPageController._loading',
    context: context,
  );

  bool get loading {
    _$_loadingAtom.reportRead();
    return super._loading;
  }

  @override
  bool get _loading => loading;

  @override
  set _loading(bool value) {
    _$_loadingAtom.reportWrite(value, super._loading, () {
      super._loading = value;
    });
  }

  late final _$_errorMessageAtom = Atom(
    name: '_VideoPageController._errorMessage',
    context: context,
  );

  String? get errorMessage {
    _$_errorMessageAtom.reportRead();
    return super._errorMessage;
  }

  @override
  String? get _errorMessage => errorMessage;

  @override
  set _errorMessage(String? value) {
    _$_errorMessageAtom.reportWrite(value, super._errorMessage, () {
      super._errorMessage = value;
    });
  }

  late final _$selectedEpisodeAtom = Atom(
    name: '_VideoPageController.selectedEpisode',
    context: context,
  );

  @override
  int get selectedEpisode {
    _$selectedEpisodeAtom.reportRead();
    return super.selectedEpisode;
  }

  @override
  set selectedEpisode(int value) {
    _$selectedEpisodeAtom.reportWrite(value, super.selectedEpisode, () {
      super.selectedEpisode = value;
    });
  }

  late final _$playingEpisodeAtom = Atom(
    name: '_VideoPageController.playingEpisode',
    context: context,
  );

  @override
  int? get playingEpisode {
    _$playingEpisodeAtom.reportRead();
    return super.playingEpisode;
  }

  @override
  set playingEpisode(int? value) {
    _$playingEpisodeAtom.reportWrite(value, super.playingEpisode, () {
      super.playingEpisode = value;
    });
  }

  late final _$commentsEpisodeAtom = Atom(
    name: '_VideoPageController.commentsEpisode',
    context: context,
  );

  @override
  int get commentsEpisode {
    _$commentsEpisodeAtom.reportRead();
    return super.commentsEpisode;
  }

  @override
  set commentsEpisode(int value) {
    _$commentsEpisodeAtom.reportWrite(value, super.commentsEpisode, () {
      super.commentsEpisode = value;
    });
  }

  late final _$_moduleVideoAtom = Atom(
    name: '_VideoPageController._moduleVideo',
    context: context,
  );

  ModuleVideo? get moduleVideo {
    _$_moduleVideoAtom.reportRead();
    return super._moduleVideo;
  }

  @override
  ModuleVideo? get _moduleVideo => moduleVideo;

  @override
  set _moduleVideo(ModuleVideo? value) {
    _$_moduleVideoAtom.reportWrite(value, super._moduleVideo, () {
      super._moduleVideo = value;
    });
  }

  late final _$isCommentsAscendingAtom = Atom(
    name: '_VideoPageController.isCommentsAscending',
    context: context,
  );

  @override
  bool get isCommentsAscending {
    _$isCommentsAscendingAtom.reportRead();
    return super.isCommentsAscending;
  }

  @override
  set isCommentsAscending(bool value) {
    _$isCommentsAscendingAtom.reportWrite(value, super.isCommentsAscending, () {
      super.isCommentsAscending = value;
    });
  }

  late final _$_namesAtom = Atom(
    name: '_VideoPageController._names',
    context: context,
  );

  Map<int, String> get names {
    _$_namesAtom.reportRead();
    return super._names;
  }

  @override
  Map<int, String> get _names => names;

  @override
  set _names(Map<int, String> value) {
    _$_namesAtom.reportWrite(value, super._names, () {
      super._names = value;
    });
  }

  late final _$_VideoPageControllerActionController = ActionController(
    name: '_VideoPageController',
    context: context,
  );

  @override
  void applyPlaybackArgs(VideoPlaybackArgs args) {
    final _$actionInfo = _$_VideoPageControllerActionController.startAction(
      name: '_VideoPageController.applyPlaybackArgs',
    );
    try {
      return super.applyPlaybackArgs(args);
    } finally {
      _$_VideoPageControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void _beginEpisodeSwitch(int episode) {
    final _$actionInfo = _$_VideoPageControllerActionController.startAction(
      name: '_VideoPageController._beginEpisodeSwitch',
    );
    try {
      return super._beginEpisodeSwitch(episode);
    } finally {
      _$_VideoPageControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void _finishLoading() {
    final _$actionInfo = _$_VideoPageControllerActionController.startAction(
      name: '_VideoPageController._finishLoading',
    );
    try {
      return super._finishLoading();
    } finally {
      _$_VideoPageControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void _failLoading(String message) {
    final _$actionInfo = _$_VideoPageControllerActionController.startAction(
      name: '_VideoPageController._failLoading',
    );
    try {
      return super._failLoading(message);
    } finally {
      _$_VideoPageControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void _applyEpisodeComments(
    int episode,
    EpisodeInfo info,
    List<EpisodeCommentItem> comments,
  ) {
    final _$actionInfo = _$_VideoPageControllerActionController.startAction(
      name: '_VideoPageController._applyEpisodeComments',
    );
    try {
      return super._applyEpisodeComments(episode, info, comments);
    } finally {
      _$_VideoPageControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void toggleSortOrder() {
    final _$actionInfo = _$_VideoPageControllerActionController.startAction(
      name: '_VideoPageController.toggleSortOrder',
    );
    try {
      return super.toggleSortOrder();
    } finally {
      _$_VideoPageControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
episodeCommentsList: ${episodeCommentsList},
selectedEpisode: ${selectedEpisode},
playingEpisode: ${playingEpisode},
commentsEpisode: ${commentsEpisode},
isCommentsAscending: ${isCommentsAscending},
episodes: ${episodes}
    ''';
  }
}
