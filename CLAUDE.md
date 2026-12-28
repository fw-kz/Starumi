# Starumi

An iPhone app for browsing anime and playing your own videos of it, from the phone or from your own server, with live Anime4K upscaling. It is written in Flutter, iPhone only, iOS 15 or later, and a modified version of [Kazumi](https://github.com/Predidit/Kazumi) under the GPL-3.0. `README.md` says what the app does. This file is for whoever changes it.

The package is still called `kazumi`, and the app's id is `app.nocturne.player`. Neither may change: with another id, an update would install as a new, empty app.

## Work on it

There is no Mac here, so the app is tested on Linux and built on GitHub.

```sh
flutter pub get                 # Flutter 3.50.4, the version the workflows use
flutter test                    # about 450 tests, no device needed
dart analyze                    # no errors; the warning in lib/bbcode and the infos are old
```

- Run the tests in two halves side by side to save time, and after a failure only the files that failed.
- MobX and Hive code is generated. Name the outputs you want: `dart run build_runner build --delete-conflicting-outputs --build-filter='lib/pages/player/**'`. It may still delete other `.g.dart` files. Look at `git status` and restore those with `git checkout -- <file>`.
- The tests can draw the real pages as pictures, which shows most mistakes in layout without an iPhone. Load a font under the names in `AppleFont`, pump `ModularApp` with `appModule`, and run `flutter test --enable-impeller --update-goldens` with `matchesGoldenFile` on an absolute path. Look at a picture of every page you change. In the Claude project, `/mnt/project-files/starumi-tools/` has this ready made.

## Build the app file

1. Raise `version` in `pubspec.yaml`, such as `0.9.0+900`. It stays below 1.0 until the owner says otherwise.
2. Push, then run the workflow **Build iPhone app** on the branch. A push to `main` starts it too.
3. The artifact `Starumi-iPhone` holds `Starumi.ipa`. It isn't signed, because the owner signs it.

The job needs one of GitHub's Macs and takes about 8 minutes. When none is free, GitHub drops it after 15 minutes. Then run the failed job again.

The branch `lab` holds a second workflow. It opens the app on a simulated iPhone, taps through it with `UITests/LabTests.swift` and keeps pictures, a film and the app's log. It checks out the branch named under `ref` in its workflow file, and every push to `lab` starts it. Use it for what Linux can't draw: Apple's glass, SF Symbols, the native tab bar and real data.

## Where things are

| Path | What it holds |
| --- | --- |
| `lib/bean/widget/` | Shared pieces. Look here before building a new one. |
| `lib/pages/` | One folder per page. `popular` is Discover, `collect` the Library, `info` a title's page, `my` and `settings` the Settings. |
| `lib/pages/player/` | The player: `player_item.dart` holds it together, `player_item_panel.dart` its buttons, `pane/` the panes, `controller/` its state. |
| `lib/pages/video/` | The page around the player: the list of episodes, full screen, what is said when a video can't be played. |
| `lib/pages/videos/` | People's own videos: adding them, the lists of them, and `playEpisode`, which every Play button calls. |
| `lib/services/modules/`, `lib/pages/modules/` | Modules: files that say how to ask somebody's own Jellyfin or Emby server, in the format the owner wrote. `module_models.dart` and `repo_loader.dart` read the files, `module_http_client.dart` and `module_service.dart` ask, `module_repository.dart` keeps the modules in `starumi_modules_v1.json` and `module_credentials.dart` the secrets, `show_matcher.dart` finds an AniList show and its season in a library, and `modules_controller.dart` ties it all to the app. `docs/MODULES.md` is the guide, `docs/modules/` has the examples. |
| `lib/services/video_files.dart`, `video_link.dart`, `lib/utils/episode_number.dart` | Where videos come from: Files, Photos, the app's folder and links, and which episode a name speaks of. |
| `lib/repositories/download_repository.dart`, `lib/services/download/` | How videos are kept, and how a link is downloaded. |
| `lib/request/apis/anilist_api.dart`, `lib/request/clients/anilist_client.dart` | Everything that comes from AniList, and how it is asked. |
| `lib/services/title_logo_service.dart`, `show_details_service.dart` | Title artwork and episode names from ani.zip, Metahub and Cinemeta. |
| `lib/services/storage/` | Settings and history in Hive. |
| `lib/utils/theme.dart` | Colours, measurements and fonts: `AppDesign`, `AppleFont`. |
| `ios/Runner/StarumiNative.swift` | The native tab bar and the drawing of SF Symbols. |
| `assets/shaders/` | What mpv runs on the video. `mpvShaders…` in `lib/utils/constants.dart` lists the files of each level in order. |
| `shaders/` | What Flutter runs: glass, soft edges, colour looks. |

The shared pieces used most: `PageMotion`, `ZoomCard` and `PullToClose` (movement), `Glass`, `GlassIconButton` and `GlassMenuButton`, `PanePage` with `PaneRow` and `PaneSlider`, `LargeTitlePage`, `SettingsList`, `EdgeBlur`, `SF` with `SFIcon`, `PosterTile`, `KazumiDialog`.

## How it should look and move

It should feel like one of Apple's own apps. When in doubt, do what they do.

- Black, white and grey with one accent colour of the user's choice. A title's page takes its colours from the cover (`showTheme`). Light mode exists, so check both.
- San Francisco by name through `AppleFont`. It can't be bundled.
- SF Symbols only, through `SF`. A new icon needs its symbol's name in `SF.names`, or the phone shows a stand-in. The simulator run checks that every name exists.
- Apple's own Liquid Glass on iOS 26 and later (`GlassSupport.native`), `liquid_glass.frag` before that. Anything new has to work with both.
- Lists are grouped cards: one line per row, thin dividers, the current value in grey on the right.
- What scrolls fades under a soft edge (`EdgeBlur`), never a hard line.
- Movement is one quick spring that a finger can take over at any time. Nothing may jump, blink or change size on the way. Heavy work waits for `PageMotion.settled`.
- Text is plain UK English in sentence case: "Colour", "Couldn't save the layout. Try again".
- One way to do a thing. Don't add a second button that opens the same page.

## Rules

- The app comes with no videos and has no way to look for them: people add their own. The owner had the community sources taken out in 0.8.1. Don't bring them back, don't add support for the source formats of other apps, and don't look for streaming sites.
- Modules are for people's own libraries. They hold no code, only requests in the format of `docs/MODULES.md`. None is built in, and the app suggests none, not even the examples.
- Keep the GPL-3.0 licence and the notices of what the app builds on. Check the licence of anything you add.
- Comments say why, in whole sentences, only where the code can't.

## Traps

- **Native views.** On iOS 26 and later the glass buttons and the tab bar are real iOS views. A button can't be drawn twice, or under a card that moves over it, so `GlassStill` stands in for it on the way and `ZoomCard.openedOf` fades it in. The bar floats above everything, so `TabBarPopupObserver` moves it aside for sheets. VoiceOver, and a test on a simulated iPhone, can't see it inside Flutter's view, so `SpokenTabBar` names its tabs. Whatever Flutter draws after such a view, where the view passes over it, gets a layer of its own, which can blink. That is why `VideoPageLayout` draws the list before the player.
- **Blur on a moving page.** The engine drops a page's rounded clip before a blur, so whatever blurs what is behind it has to cut itself with `PageShape`.
- **Pulling a page down.** A list is only hit where it has a row, never between two. `PullToClose` therefore asks the list itself where it is scrolled to.
- **Upscaling.** The video has to be drawn at the size of the screen (`upscaledSize`), or Anime4K has nothing to enlarge. Use shader files and mpv's `bilinear`. Scalers that need a table, such as `spline36`, drew a black picture with OpenGL ES, which is what the phone uses.
- **Colour looks.** They are a filter over the video, so a saved screenshot has to go through `Coloured.paint` as well.
- **Lost requests.** A phone loses one now and then, above all while the app opens, and AniList allows only 30 a minute. Ask it through `AniListClient`, which tries again, and show `LoadFailedView`, which says "offline" only when the phone is.
- **Data from before 0.8.1.** The history has an entry for each source of a show, and there may be downloads from sources. `HistoryRepository` tells the entries as one, and `VideosController` plays the downloads that are complete. Both stay on the phone as they are.
- **What people sign in with.** Secrets are in the Keychain, never in a file or in the log, and only go to the server they were entered for: `ModuleService` adds them to nothing else, and `ModuleHttpClient.locate` finds out where a video is in the end, because mpv takes its headers along wherever a server sends it. A server without https, or with a certificate it made itself, fails with a `ModuleDoubt`, and only goes on with the `ModuleTrust` that people give it on the page where they sign in. The Keychain outlives the app, so `ModulesController.init` clears what an earlier install left. The addresses of videos from modules may hold a token, so the log only gets their host (`PlaybackInitParams.isPrivate`).
- **Data from 0.8.3.** That version had another module system. Its modules are still in the Hive box `modules` under `state` and `show …`, and in the Keychain under their bare ids. This one doesn't read them, but leaves them there for whoever goes back.
- **Pages inside Settings.** They have a navigator of their own. A page that has done its work leaves with `context.maybePop()`, since the root one would close all of Settings.
- **Subtitles.** mpv draws them. It finds those beside a file by itself (`sub-auto`). Those of a server come with `sub-add` once the video is open and mpv has chosen its own tracks (`sid` says "auto" until then). `sub-file-paths` is only for links, or every file would be in the list twice.
- **Turning.** iOS keeps to a turn an app has asked for until the phone itself is turned. `DisplayModeService` therefore asks for the way back upright after full screen, and lets go once the phone itself is upright, or iOS would turn the app straight back.
- **Settings.** A new `SettingKey` needs a `group`. A changed default doesn't reach phones that stored the old one, so give the setting a new name, as `hardwareDecoder` did.
- **Tests with storage.** Writing to Hive inside `testWidgets` never finishes, because time stands still there. Do it in `setUpAll` or in `tester.runAsync`. A file is the same, so the tests of modules keep theirs in a `FakeDisk`.
- **Tests with a keyboard or a safe area.** Set them on `tester.view`, since a `MediaQuery` around the widget doesn't change by itself.
- **Leftovers.** Nothing uses `lib/pages/popular/popular_controller.dart` and its `.g.dart` any more, and no button leads to the comments in `lib/pages/player/episode_comments_*.dart`. The owner decides when they go.
