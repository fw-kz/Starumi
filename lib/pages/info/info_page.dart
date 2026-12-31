import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/connected_tabs.dart';
import 'package:kazumi/bean/widget/collect_button.dart';
import 'package:kazumi/bean/widget/glass.dart';
import 'package:kazumi/bean/widget/page_motion.dart';
import 'package:kazumi/bean/widget/title_block.dart';
import 'package:kazumi/bean/widget/title_logo.dart';
import 'package:kazumi/bean/widget/wide_show.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/info/info_actions_menu.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/info_tabview.dart';
import 'package:kazumi/pages/info/rating_review_dialog.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/bean/widget/artwork_fade.dart';
import 'package:kazumi/bean/widget/edge_blur.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/info/episode_section.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/videos/play_episode.dart';
import 'package:kazumi/pages/videos/remove_video.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/bean/widget/glass_menu_button.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/utils/show_palette.dart';
import 'package:kazumi/utils/theme.dart';

class InfoPage extends StatefulWidget {
  const InfoPage({
    super.key,
    required this.inputBangumiItem,
    required this.infoController,
  });

  final BangumiItem inputBangumiItem;
  final InfoController infoController;

  @override
  State<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage>
    with SingleTickerProviderStateMixin, KazumiDialogOwner {
  static const List<String> _infoTabs = <String>[
    'Overview',
    'Characters',
    'Related',
    'Staff',
  ];
  static const Duration _minimumBangumiInfoLoadingDuration =
      Duration(milliseconds: 600);

  InfoController get infoController => widget.infoController;
  late final TabController infoTabController;
  late final bool showRating;

  bool commentsIsLoading = false;
  bool charactersIsLoading = false;
  bool commentsQueryTimeout = false;
  bool commentsHasLoaded = false;
  bool charactersQueryTimeout = false;
  bool charactersIsEmpty = false;
  bool staffIsLoading = false;
  bool staffQueryTimeout = false;
  bool staffIsEmpty = false;
  bool _showBangumiInfoSkeleton = false;

  final _historyController = inject<HistoryController>();
  final _modulesController = inject<ModulesController>();
  List<EpisodeInfo>? _episodes;
  bool _newestFirst = false;

  late String? _colour = widget.inputBangumiItem.images['color'];
  late ShowPalette _palette =
      ShowPalette.parse(_colour) ?? ShowPalette.neutral;

  /// What was loaded on the way is shown once the page is open, as building it
  /// earlier would make the movement stutter.
  final _opened = Future<void>.delayed(PageMotion.settled);

  bool get _isShowingBangumiInfoSkeleton =>
      infoController.isLoading || _showBangumiInfoSkeleton;

  bool _needsBangumiInfoRefresh(BangumiItem bangumiItem) {
    final votesCount = bangumiItem.votesCount;
    final missingVoteDistribution =
        votesCount.isEmpty || bangumiItem.votes <= 0 || votesCount.length < 10;
    return bangumiItem.summary == '' || missingVoteDistribution;
  }

  Future<void> loadCharacters() async {
    if (charactersIsLoading) return;
    setState(() {
      charactersIsLoading = true;
      charactersQueryTimeout = false;
      charactersIsEmpty = false;
    });
    try {
      await infoController
          .queryBangumiCharactersByID(infoController.bangumiItem.id);
      if (mounted) {
        setState(() {
          charactersIsLoading = false;
          if (infoController.characterList.isEmpty) {
            charactersIsEmpty = true;
          }
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load characters', error: e);
      if (mounted) {
        setState(() {
          charactersIsLoading = false;
          charactersQueryTimeout = true;
        });
      }
    }
  }

  Future<void> loadStaff() async {
    if (staffIsLoading) return;
    setState(() {
      staffIsLoading = true;
      staffQueryTimeout = false;
      staffIsEmpty = false;
    });
    try {
      await infoController
          .queryBangumiStaffsByID(infoController.bangumiItem.id);
      if (mounted) {
        setState(() {
          staffIsLoading = false;
          if (infoController.staffList.isEmpty) {
            staffIsEmpty = true;
          }
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load staff', error: e);
      if (mounted) {
        setState(() {
          staffIsLoading = false;
          staffQueryTimeout = true;
        });
      }
    }
  }

  Future<void> loadRelations() async {
    try {
      await infoController
          .queryBangumiRelationsByID(infoController.bangumiItem.id);
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load relations', error: e);
    }
  }

  Future<void> loadMoreComments({bool loadMore = false}) async {
    if (commentsIsLoading) return;
    setState(() {
      commentsIsLoading = true;
      commentsQueryTimeout = false;
    });
    try {
      await infoController.queryBangumiCommentsByID(
          infoController.bangumiItem.id,
          refresh: !loadMore);
      if (mounted) {
        setState(() {
          commentsIsLoading = false;
          commentsHasLoaded = true;
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load comments', error: e);
      if (mounted) {
        setState(() {
          commentsIsLoading = false;
          commentsQueryTimeout = true;
        });
      }
    }
  }

  Future<void> _openReviewEditor() async {
    if (dialogs.isRunning) return;
    if (!infoController.reviewsEnabled) {
      KazumiDialog.showToast(message: 'Turn on Bangumi sync first');
      return;
    }
    final localType = infoController.collectController.getCollectType(
      infoController.bangumiItem,
    );
    if (localType == 0) {
      KazumiDialog.showToast(message: 'Add it to your library first');
      return;
    }
    await dialogs.run((task) async {
      final submit = infoController.reviewSubmitter(localType);
      final draft = await task.loading(
        action: infoController.loadReview,
        message: 'Loading the latest reviews…',
        barrierDismissible: false,
      );
      final editing = draft?.hasReviewContent ?? false;
      final submitted = await task.wait(
        showRatingReviewDialog(
          context,
          bangumiItem: infoController.bangumiItem,
          interest: draft,
          onSubmit: submit,
        ),
      );
      if (submitted == true && mounted) {
        KazumiDialog.showToast(
          context: context,
          message: editing ? 'Review updated' : 'Review posted',
        );
      }
    }, errorMessage: 'Couldn\'t load the latest reviews. Try again later');
  }

  @override
  void initState() {
    super.initState();
    infoController.bangumiItem = widget.inputBangumiItem;
    _historyController.init();
    infoController.characterList.clear();
    infoController.clearComments();
    infoController.staffList.clear();
    infoController.clearRelations();
    if (_needsBangumiInfoRefresh(infoController.bangumiItem)) {
      _showBangumiInfoSkeleton = true;
      _loadBangumiInfo().whenComplete(() {
        if (!mounted) return;
        _loadEpisodes();
        _findPalette();
      });
    } else if (infoController.reviewsEnabled) {
      unawaited(
        infoController.loadReview().catchError((Object error) {
          KazumiLogger().w(
            'InfoPage: personal review refresh failed',
            error: error,
          );
          return null;
        }),
      );
    }
    if (!_showBangumiInfoSkeleton) {
      _loadEpisodes();
      _findPalette();
    }
    infoTabController = TabController(length: _infoTabs.length, vsync: this);
    showRating = GStorage.getSetting(SettingsKeys.showRating);
    infoTabController.addListener(onInfoTabChanged);
  }

  void onInfoTabChanged() {
    final index = infoTabController.index;
    if (index == 1 &&
        infoController.characterList.isEmpty &&
        !charactersIsLoading &&
        !charactersIsEmpty &&
        !charactersQueryTimeout) {
      loadCharacters();
    }
    if (index == 2 && infoController.canLoadRelations) {
      loadRelations();
    }
    if (index == 3 &&
        infoController.staffList.isEmpty &&
        !staffIsLoading &&
        !staffIsEmpty &&
        !staffQueryTimeout) {
      loadStaff();
    }
  }

  @override
  void dispose() {
    infoTabController.removeListener(onInfoTabChanged);
    infoController.characterList.clear();
    infoController.clearComments();
    infoController.staffList.clear();
    infoController.clearRelations();
    infoTabController.dispose();
    super.dispose();
  }

  Future<void> _loadBangumiInfo() async {
    final loadingStartedAt = DateTime.now();
    try {
      // Attach metadata without replacing rendered image URLs.
      await infoController.queryBangumiInfoByID(
        infoController.bangumiItem.id,
        type: 'attach',
      );
    } catch (e) {
      KazumiLogger()
          .e('InfoPage: failed to query bangumi info by ID', error: e);
    } finally {
      if (mounted) {
        await _waitForMinimumBangumiInfoLoadingDuration(loadingStartedAt);
      }
      if (mounted) {
        setState(() {
          _showBangumiInfoSkeleton = false;
        });
      }
    }
  }

  Future<void> _loadEpisodes() async {
    final item = infoController.bangumiItem;
    final episodes =
        await ShowDetailsService.episodes(item.id, total: item.episodeCount);
    await _opened;
    if (!mounted) return;
    setState(() => _episodes = episodes);
    // What a module has of the show is marked once it is known.
    if (_modulesController.canPlay) await _modulesController.search(item);
  }

  int get _showId => infoController.bangumiItem.id;

  History? get _history => _historyController.histories
      .where((history) => history.bangumiItem.id == _showId)
      .firstOrNull;

  /// The episodes that are out, and any others that have a video.
  List<EpisodeInfo>? _listed(Set<int> playable) {
    final episodes = _episodes;
    if (episodes == null) return null;
    final known = {for (final episode in episodes) episode.number};
    return [
      ...episodes,
      for (final number in playable)
        if (!known.contains(number)) EpisodeInfo(number: number),
    ]..sort((a, b) => a.number.compareTo(b.number));
  }

  /// [context] has the colours of the show, for the sheet that may open.
  void _play(BuildContext context, [int? episode]) => unawaited(
      playEpisode(context, infoController.bangumiItem, episode: episode));

  /// AniList gives most covers a colour; the rest are read from the picture.
  Future<void> _findPalette() async {
    final item = infoController.bangumiItem;
    final colour = item.images['color'];
    var palette = ShowPalette.parse(colour);
    if (palette != null && colour == _colour) return;
    _colour = colour;
    final cover = item.images['medium'] ?? item.images['large'] ?? '';
    await _opened;
    if (palette == null && cover.isNotEmpty) {
      try {
        final scheme = await ColorScheme.fromImageProvider(
          provider: CachedNetworkImageProvider(cover),
          dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
        );
        palette = ShowPalette.from(scheme.primary);
      } catch (_) {
        // Stays grey.
      }
    }
    if (mounted && palette != null) setState(() => _palette = palette!);
  }

  Future<void> _waitForMinimumBangumiInfoLoadingDuration(
      DateTime loadingStartedAt) async {
    final elapsed = DateTime.now().difference(loadingStartedAt);
    final remaining = _minimumBangumiInfoLoadingDuration - elapsed;
    if (remaining > Duration.zero) {
      await Future.delayed(remaining);
    }
  }

  /// What can be done with the video that someone has saved for [episode].
  Widget? _videoMenu(BuildContext context, int episode) {
    final videos = inject<VideosController>();
    final video = videos.videoOf(_showId, episode);
    if (video == null) return null;
    return GlassMenu(
      entries: [
        GlassMenuEntry(
          label: 'Choose another video',
          symbol: 'film',
          onPressed: () => unawaited(addVideos(
              context, infoController.bangumiItem,
              episode: episode)),
        ),
        GlassMenuEntry(
          label: isOnlyLink(videos, video) ? 'Remove link' : 'Delete video',
          symbol: 'trash',
          destructive: true,
          onPressed: () => unawaited(removeVideo(context, videos, video)),
        ),
      ],
      builder: (context, toggle) => IconButton(
        tooltip: 'More for episode $episode',
        onPressed: toggle,
        icon: const SFIcon(SF.more, size: 20),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: showTheme(Theme.of(context), _palette),
      child: PullToClose(child: Builder(builder: _page)),
    );
  }

  Widget _page(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      body: EdgeBlur(
        bottom: bottom + 24,
        child: NestedScrollView(
        headerSliverBuilder: (BuildContext context, bool innerBoxIsScrolled) {
          return <Widget>[
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              sliver: SliverAppBar(
                pinned: true,
                stretch: true,
                automaticallyImplyLeading: false,
                scrolledUnderElevation: 0,
                backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                leadingWidth: 68,
                leading: FadeTransition(
                  opacity: ZoomCard.openedOf(context),
                  child: Center(
                      child: GlassIconButton.back(() => context.maybePop())),
                ),
                title: _Collapsed(
                  child: Text(
                    infoController.bangumiItem.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                centerTitle: true,
                actions: [
                  FadeTransition(
                    opacity: ZoomCard.openedOf(context),
                    child: Row(
                      children: [
                        CollectButton.glass(
                            bangumiItem: infoController.bangumiItem),
                        const SizedBox(width: 10),
                        InfoActionsMenu(
                            bangumiItem: infoController.bangumiItem),
                        const SizedBox(width: 16),
                      ],
                    ),
                  ),
                ],
                expandedHeight:
                    AppDesign.heroHeight(MediaQuery.sizeOf(context).height),
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.pin,
                  stretchModes: const [StretchMode.zoomBackground],
                  background: Padding(
                    padding: const EdgeInsets.only(bottom: kTextTabBarHeight),
                    child: Observer(
                      builder: (_) => _TitleHeader(
                        item: infoController.bangumiItem,
                        showRating: showRating,
                        playLabel: _playLabel,
                        onPlay: () => _play(context),
                      ),
                    ),
                  ),
                ),
                forceElevated: false,
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(kTextTabBarHeight),
                  child: SizedBox(
                    height: kTextTabBarHeight,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Arrive(
                          step: 4,
                          child: ConnectedTabs(
                            controller: infoTabController,
                            labels: _infoTabs,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ];
        },
        body: Observer(builder: (context) {
          final showBangumiInfoSkeleton = _isShowingBangumiInfoSkeleton;
          return Arrive(
            step: 5,
            child: InfoTabView(
            tabController: infoTabController,
            bangumiItem: infoController.bangumiItem,
            interest: infoController.interest,
            commentsQueryTimeout: commentsQueryTimeout,
            commentsHasLoaded: commentsHasLoaded,
            charactersQueryTimeout: charactersQueryTimeout,
            charactersIsEmpty: charactersIsEmpty,
            staffQueryTimeout: staffQueryTimeout,
            staffIsEmpty: staffIsEmpty,
            loadMoreComments: loadMoreComments,
            loadCharacters: loadCharacters,
            loadStaff: loadStaff,
            commentsList: infoController.commentsList.toList(growable: false),
            commentsIsLoading: commentsIsLoading,
            onWriteReview: _openReviewEditor,
            characterList: infoController.characterList,
            staffList: infoController.staffList,
            relationList: infoController.relationList,
            relationsIsLoading: infoController.relationsIsLoading,
            relationsQueryTimeout: infoController.relationsQueryTimeout,
            relationsHasLoaded: infoController.relationsHasLoaded,
            loadRelations: loadRelations,
            isLoading: showBangumiInfoSkeleton,
            episodeList: SliverPadding(
              padding: EdgeInsets.only(
                  left: isDesktop ? MediaQuery.paddingOf(context).left : 0),
              sliver: SliverLayoutBuilder(
              builder: (_, constraints) => Observer(
                builder: (context) {
                  final playable = {...playableNumbers(_showId)};
                  return SliverEpisodes(
                    episodes: _listed(playable),
                    history: _history,
                    playable: playable,
                    newestFirst: _newestFirst,
                    inset: AppDesign.textInset(constraints.crossAxisExtent),
                    onPlay: (episode) => _play(context, episode),
                    onSort: () =>
                        setState(() => _newestFirst = !_newestFirst),
                    onAdd: () => unawaited(
                        addVideos(context, infoController.bangumiItem)),
                    menuOf: (episode) => _videoMenu(context, episode),
                  );
                },
              ),
            ),
            ),
          ),
          );
        }),
      ),
      ),
    );
  }

  String get _playLabel {
    final history = _history;
    if (history == null) return 'Play';
    final episode = episodeToPlay(history, playableNumbers(_showId))!;
    return episode == history.lastWatchEpisode && !isWatched(history, episode)
        ? 'Resume episode $episode'
        : 'Play episode $episode';
  }
}

/// Full-bleed artwork with the title, Play button and synopsis over its fade.
class _TitleHeader extends StatelessWidget {
  const _TitleHeader({
    required this.item,
    required this.showRating,
    required this.onPlay,
    required this.playLabel,
  });

  final BangumiItem item;
  final bool showRating;
  final VoidCallback onPlay;
  final String playLabel;

  @override
  Widget build(BuildContext context) {
    final facts = [
      if (item.airDate.length >= 4) item.airDate.substring(0, 4),
      if (item.info.isNotEmpty) item.info,
      if (showRating && item.ratingScore > 0)
        '★ ${item.ratingScore.toStringAsFixed(1)}',
    ];
    final src = item.images['large'] ?? '';
    final title = _Collapsing(child: TitleLogo(item: item));
    final play = SizedBox(
      width: 400,
      child: PlayPill(
        onPressed: onPlay,
        label: playLabel,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
    if (isDesktop) {
      return ZoomPicture(
        builder: (context, _, _) => _Collapsing(
          child: WideShow(
            item: item,
            line: facts.join('  ·  '),
            top: MediaQuery.paddingOf(context).top + kToolbarHeight,
            fades: true,
            buttons: [
              PlayPill(
                onPressed: onPlay,
                label: playLabel,
                color: Theme.of(context).colorScheme.primary,
              ),
            ],
          ),
        ),
      );
    }
    final opened = ZoomCard.openedOf(context);
    return ZoomPicture(
      builder: (context, size, card) => Stack(
        fit: StackFit.expand,
        children: [
          ArtworkFade(
            child: NetworkImgLayer(
              src: src,
              width: size.width,
              height: size.height,
              borderRadius: BorderRadius.zero,
              preview: card,
            ),
          ),
          TitleBlock(
            title: title,
            line: facts.join('  ·  '),
            // As narrow as the one on the big card to begin with.
            buttons: Padding(
              padding: EdgeInsets.only(
                right: card != null && card.width > size.width / 2
                    ? TitleBlock.sideButton *
                        size.width /
                        card.width *
                        (1 - opened.value)
                    : 0,
              ),
              child: Center(child: play),
            ),
          ),
        ],
      ),
    );
  }
}

/// Comes once the header is out of the way. Whether the list is scrolled
/// doesn't tell: after the phone was turned, the header can be half open above
/// a list that is.
class _Collapsed extends StatelessWidget {
  const _Collapsed({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final settings =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>()!;
    return AnimatedOpacity(
      opacity: settings.currentExtent - settings.minExtent < 1 ? 1 : 0,
      duration: const Duration(milliseconds: 150),
      child: child,
    );
  }
}

/// Fades as the header collapses: gone before it reaches the buttons on top.
class _Collapsing extends StatelessWidget {
  const _Collapsing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final settings =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final shown = settings == null
        ? 1.0
        : ((settings.currentExtent - settings.minExtent - 190) / 70)
            .clamp(0.0, 1.0);
    return Opacity(opacity: shown, child: child);
  }
}
