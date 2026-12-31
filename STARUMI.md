# Starumi

An app for browsing anime and playing your own videos of it, from the device or through modules, with live Anime4K upscaling. It is written in Flutter for the iPhone, iOS 15 or later, and for Windows, 10 or later. It is a modified version of [Kazumi](https://github.com/Predidit/Kazumi) under the GPL-3.0. `README.md` says what the app does. This file is for whoever changes it.

The package is still called `kazumi`, and the app's id is `app.starumi.player`. Neither may change: with another id, an update would install as a new, empty app. Until 0.9 the id was `app.nocturne.player`. The owner had it changed for 1.0, so what people had before stays in the old app, except for what WebDAV carries over.

## Work on it

There is no Mac here, so the app is tested on Linux and built on GitHub.

```sh
flutter pub get                 # Flutter 3.50.4, the version the workflows use
flutter test                    # about 500 tests, no device needed
dart analyze                    # no errors; the warning in lib/bbcode and the infos are old
```

- Run the tests in two halves side by side to save time, and after a failure only the files that failed.
- The tests that run the scripts of modules need JavaScriptCore, which a Mac has. On Debian and Ubuntu it is in `libjavascriptcoregtk-4.1-0`, or name the file in `JAVASCRIPTCORE`. Without it they are skipped, so look at the end of the output.
- MobX and Hive code is generated. Name the outputs you want: `dart run build_runner build --delete-conflicting-outputs --build-filter='lib/pages/player/**'`. It may still delete other `.g.dart` files. Look at `git status` and restore those with `git checkout -- <file>`.
- The tests can draw the real pages as pictures, which shows most mistakes in layout without an iPhone. Load a font under the names in `AppleFont`, pump `ModularApp` with `appModule`, and run `flutter test --enable-impeller --update-goldens` with `matchesGoldenFile` on an absolute path. Look at a picture of every page you change. In the Claude project, `/mnt/project-files/starumi-tools/` has this ready made.

## Build the app file

1. Raise `version` in `pubspec.yaml`, such as `1.0.1+1001`.
2. Push, then run the workflow **Build iPhone app** on the branch. A push to `main` starts it too.
3. The artifact `Starumi-iPhone` holds `Starumi.ipa`. It isn't signed, because the owner signs it.
4. Once the owner has published the release, with the file in it as `Starumi-1.0.1.ipa`, run `tool/altstore_source.py` on that same file and push the change. Until then, people with AltStore and SideStore don't get the new version.

The job needs one of GitHub's Macs and takes about 8 minutes. When none is free, GitHub drops it after 15 minutes. Then run the failed job again.

The branch `lab` holds a second workflow. It opens the app on a simulated iPhone, taps through it with `UITests/LabTests.swift` and keeps pictures, a film and the app's log. It checks out the branch named under `ref` in its workflow file, and every push to `lab` starts it. Use it for what Linux can't draw: Apple's glass, SF Symbols, the native tab bar and real data.

## Build it for Windows

The workflow **Build Windows app** runs on a push to `main`, or by hand on any branch. Its artifact `Starumi-Windows` holds the installer `Starumi-Setup.exe` (made by `windows/installer.iss`) and `Starumi-Windows.zip`, which is the same without one. Neither is signed. Every release needs `Starumi-Setup.exe` under exactly that name, as the buttons on the website and in the README download it from the latest one. A release for Windows alone, such as 1.5.0, takes the latest `.ipa` along, since the README and the website send people with an iPhone to the latest release as well. The workflow **Publish** posts a release: write `tool/release_notes.md`, give it the two runs whose apps go out, and update `docs/altstore.json` once it is there. A second job installs it on the machine, walks through it with `tool/windows_tour.py` and keeps pictures, so look at those.

- `isDesktop` in `lib/utils/platform.dart` is what decides between the two. Tests see the app as on a phone. To try the other one on Linux, add `linux/` folders outside this one and build with `--dart-define=desktop=true`.
- `DesktopFrame` draws the title bar, and a floating sidebar of glass in the place of the phone's tab bar. Pages go on under both, and keep clear of them through the padding in `MediaQuery`. `AppWindow` is the window itself. `WideShow` is the card on Discover and the top of a show's page. A sheet becomes a panel in the middle, and what scrolls sideways has arrows.
- Modules run in QuickJS-ng. `windows/scripts/engine.c` gives it the functions of JavaScriptCore that `javascript.dart` calls.
- People's files stay where they are. `VideoFiles.forget` and `moveFile` are only for the copies an iPhone makes, so never call them on a file that was chosen on a computer.
- `DesktopShell` in `windows/runner` is what no plugin does well: full screen, the icon beside the clock, opening with Windows, and one copy of the app at a time. Full screen takes the frame off and fills the monitor. The one of `window_manager` leaves the title bar of Windows on a window that was maximised, so don't use it.
- `AppUpdater` reads the releases on GitHub and takes the newest with a `Starumi-Setup.exe`, whose SHA-256 GitHub gives. The installer runs with `/SILENT /OPENAFTER=1`, which opens the app again. To try it, start **Build Windows app** with an older `version`.
- `CompanyName` and `ProductName` in `Runner.rc` decide where Windows keeps the library and the settings, and `AppId` in the installer is how it knows the app. Neither may change.
- The installer opens `.starlook` files with Starumi. A second copy hands the file to the first (`takeFile`).
- The blur and the glass of the phone aren't loaded there. Shaders that are have a single way out of `main`, as the compiler of Windows can't do with more.

## Where things are

| Path | What it holds |
| --- | --- |
| `lib/bean/widget/`, `lib/bean/dialog/` | Shared pieces. Look here before building a new one. `AppAlert` asks something, `PressDim` is what a row does under a finger, `FieldCard` holds text fields, `ConnectedButtonGroup` is a segmented control. |
| `lib/pages/` | One folder per page. `popular` is Discover, `collect` the Library, `info` a title's page, `my` and `settings` the Settings. |
| `lib/pages/player/` | The player: `player_item.dart` holds it together, `player_item_panel.dart` its buttons, `pane/` the panes, `controller/` its state. |
| `lib/pages/video/` | The page around the player: the list of episodes, full screen, what is said when a video can't be played. |
| `lib/pages/videos/` | People's own videos: adding them, the lists of them, and `playEpisode`, which every Play button calls. |
| `lib/services/modules/`, `lib/pages/modules/` | Modules in the format of the app Sora: a JSON file and a script. `module_definition.dart` and `module_link.dart` read them, `javascript.dart` is the way to JavaScriptCore, `module_engine.dart` runs a script, `script_world.dart` is what it finds there, `module_server.dart` is its way to the web, through the network of iOS (`phone_web.dart`, `ios/Runner/PhoneWeb.swift`), `module_client.dart` puts what it says into the app's words, `show_matcher.dart` finds an AniList show and its season among that, and `modules_controller.dart` keeps it all. `docs/MODULES.md` is the guide, `docs/modules/` has the examples. |
| `lib/services/video_files.dart`, `video_link.dart`, `lib/utils/episode_number.dart` | Where videos come from: Files, Photos, the app's folder and links, and which episode a name speaks of. |
| `lib/repositories/download_repository.dart`, `lib/services/download/` | How videos are kept, and how a link is downloaded. |
| `lib/request/apis/anilist_api.dart`, `lib/request/clients/anilist_client.dart` | Everything that comes from AniList, and how it is asked. |
| `lib/services/title_logo_service.dart`, `show_details_service.dart` | Title artwork and episode names from ani.zip, Metahub and Cinemeta. |
| `lib/services/storage/` | Settings and history in Hive. |
| `lib/utils/theme.dart` | Colours, measurements and fonts: `AppDesign`, `AppleFont`. |
| `ios/Runner/StarumiNative.swift` | The native tab bar and the drawing of SF Symbols. |
| `assets/shaders/` | What mpv runs on the video. `mpvShaders…` in `lib/utils/constants.dart` lists the files of each level in order. |
| `packages/media_kit_video/` | How each picture of the video gets to the screen. |
| `shaders/` | What Flutter runs: glass, soft edges, colour looks. |
| `docs/index.html`, `docs/site/` | The website, on GitHub Pages, and its pictures, which the README shows too. The moving stars are drawn by the script at the end of the page. They stand still with Reduce Motion, so keep the page whole without them. |
| `docs/altstore.json`, `docs/add/` | The source from which AltStore and SideStore install the app, and the page behind their buttons. The page is needed because GitHub takes `altstore://` links out of a README. AltStore's own web links (`altstore.io/source/…`) only open AltStore PAL, which can't install an app that Apple hasn't notarised. |
| `tool/site/` | Draws those pictures: `art.mjs` the made-up shows, `screens.mjs` and `screens.css` the mock-ups of the app on both devices. `build.mjs` says how to run it. `small.mjs` makes the smaller copies and the blurred stand-ins that the page shows while a picture loads, so run it after changing one. |

The shared pieces used most: `PageMotion`, `ZoomCard` and `PullToClose` (movement), `Glass`, `GlassIconButton` and `GlassMenuButton`, `PanePage` with `PaneRow` and `PaneSlider`, `LargeTitlePage`, `SettingsList`, `EdgeBlur`, `SF` with `SFIcon`, `PosterTile`, `KazumiDialog`.

## How it should look and move

It should feel like one of Apple's own apps. When in doubt, do what they do.

- Black, white and grey with one accent colour of the user's choice. A title's page takes its colours from the cover (`showTheme`). Light mode exists, so check both.
- San Francisco by name through `AppleFont`. It can't be bundled.
- SF Symbols only, through `SF`. A new icon needs its symbol's name in `SF.names`, or the phone shows a stand-in. The simulator run checks that every name exists.
- Apple's own Liquid Glass on iOS 26 and later (`GlassSupport.native`), `liquid_glass.frag` before that. Anything new has to work with both. Not in the player, see Traps.
- Every menu is a `GlassMenu`.
- Lists are grouped cards: one line per row, thin dividers, the current value in grey on the right.
- What scrolls fades under a soft edge (`EdgeBlur`), never a hard line.
- Movement is one quick spring that a finger can take over at any time. Nothing may jump, blink or change size on the way. Heavy work waits for `PageMotion.settled`.
- Text is plain UK English in sentence case: "Colour", "Couldn't save the layout. Try again".
- One way to do a thing. Don't add a second button that opens the same page.

## Rules

- The app comes with no videos and doesn't look for any by itself: people add their own, or a module that finds them. The owner had the community sources taken out in 0.8.1. Don't bring them back, and don't look for streaming sites.
- Modules are those of the app Sora. The owner asked for that in 0.8.5, in place of the formats of 0.8.3 and 0.8.4, so don't bring those back or add another one. None is built in, and the app suggests none, not even the examples.
- Keep the GPL-3.0 licence and the notices of what the app builds on. Check the licence of anything you add. Shirox reads the same modules, but its licence (PolyForm Noncommercial) doesn't go with the GPL, so none of its code can be used. Sora is under the GPL-3.0.
- Comments say why, in whole sentences, only where the code can't.
- The website and the README show only drawings made for them: no covers, no frames of real shows, no SF Symbols, which Apple allows only inside apps. The `look-` and `upscale-` pictures came out of the app's real shaders, so make those again when the shaders change. Neither links to a list of modules.

## Traps

- **Native views.** On iOS 26 and later the glass buttons and the tab bar are real iOS views. A button can't be drawn twice, or under a card that moves over it, so `GlassStill` stands in for it on the way and `ZoomCard.openedOf` fades it in. The bar floats above everything, so `TabBarPopupObserver` moves it aside for sheets. VoiceOver, and a test on a simulated iPhone, can't see it inside Flutter's view, so `SpokenTabBar` names its tabs. Whatever Flutter draws after such a view, where the view passes over it, gets a layer of its own, which can blink. That is why `VideoPageLayout` draws the list before the player.
- **Blur on a moving page.** The engine drops a page's rounded clip before a blur, so whatever blurs what is behind it has to cut itself with `PageShape`.
- **Pulling a page down.** A list is only hit where it has a row, never between two. `PullToClose` therefore asks the list itself where it is scrolled to.
- **Upscaling.** The video has to be drawn at the size of the screen (`upscaledSize`), or Anime4K has nothing to enlarge. Use shader files and mpv's `bilinear`. Scalers that need a table, such as `spline36`, drew a black picture with OpenGL ES, which is what the phone uses.
- **The shaders.** Quality ends with `Starumi_Finish.glsl` instead of `Starumi_Outlines.glsl`. This step is what tells it apart from Efficient at a glance. On small or dark videos it drew a dark glow around shapes until its reach was capped, so look at a 480p one after any change. The `CNN` files aren't as Anime4K has them: `tool/anime4k_faster.py` has rewritten them to read each pixel once, which halves the work for the same picture. Run it again over anything that is taken from there. Half precision would be faster still, but changes the picture. `Starumi_Edges.glsl` finds where there are lines, and the models leave out the rest (`--leave-out-flat`). It also finds how blurred the lines are, and the `Restore` models only work on blurred ones (`--only-blurred`), since they draw rings around lines that are firm. That made room for a larger `Upscale` model in Efficient and Quality for no more work. Ultra is for computers: `mpvShadersUltra`. It draws in 4K whatever the screen has, up to twice the size of the window each way, as the graphics card skips pixels beyond that. `Anime4K_Restore_CNN_VL_Large.glsl` is for 1080p; its last step has all 15 textures, so two steps of ours around it put firm lines back. Its `GAN` model is as its makers have it, because the tool changes what that one draws. When frames are dropped, `_watchPace` first draws at the size of the screen, and then goes down to Quality. A solid blue picture means that a shader didn't compile. A step can read 15 textures at most.
- **The video view.** `packages/media_kit_video` is media_kit's, with changes for iOS that its `README.md` lists. mpv clears a buffer to black before it draws, so it must never get one that is still on the screen, and the old picture has to stay until the first one in a new size is finished.
- **Streams with odd names.** FFmpeg may refuse the parts of an HLS stream when their names don't end as those of videos do, which many sites play on. `extension_picky=0` turns that off. When a stream doesn't open, `VideoController.skipBrokenStream` goes on with the next one.
- **Colour looks.** `ColourMaths` works out a table of colours when a look changes, and `ColourSteps` writes it into a copy of `Starumi_Colour.glsl`, which mpv runs before it draws the subtitles. mpv knows a shader by its file name, so each copy has a new one. Without hardware decoding mpv runs no shaders. Then `Coloured` filters the whole video as before, subtitles too, with `colour.frag`. Screenshots come from mpv without its shaders, so they always go through `Coloured.paint`. The alpha of the video can't be trusted: subtitles came without any and turned into a black box. The names in `ColourPreset`, `ColourControl`, `ColourBand` and `ColourChannel`, and the order of `ColourControl`, `ColourBand` and `ColourChannel` are stored: only add at the end, and make `fromJson` read the shorter lists.
- **Cinema bars.** `Starumi_Bars.glsl` draws them, last, so the picture keeps its size. `sub-pos` moves the subtitles into the picture or onto the bar, and leaves alone those with a place of their own, such as signs.
- **Shared looks.** `LookFile` reads and writes `.starlook` files and `docs/LOOKS.md` describes them, so change both. They come from strangers: check everything, and never let one stop the app.
- **Picture in picture.** On Windows it is the app's own window, made small (`AppWindow.setSmall`, `SmallPlayer`). On the iPhone it is Apple's (`PictureInPicture.swift`, `PhonePip`), which gets each picture as well. iOS ends an app that uses the graphics chip in the background, so `VideoOutput.useGraphics` has mpv draw on the processor there, without shaders. mpv puts the video track away with the old way of drawing, so it has to be chosen again.
- **Controls on the picture.** They lie on `PlayerSurface`, not on glass. Apple's glass has to sample the picture anew in each frame, and stuttered on the owner's iPhone beside upscaling.
- **Skipping.** `SkipTimes` takes the chapters first and then AniSkip, which goes by MyAnimeList's numbers (from ani.zip). A part is skipped by itself only once, and never in a Watch Together room.
- **Lost requests.** A phone loses one now and then, above all while the app opens, and AniList allows only 30 a minute. Ask it through `AniListClient`, which tries again, and show `LoadFailedView`, which says "offline" only when the phone is.
- **Data from before 0.8.1.** The history has an entry for each source of a show, and there may be downloads from sources. `HistoryRepository` tells the entries as one, and `VideosController` plays the downloads that are complete. Both stay on the phone as they are.
- **Scripts of modules.** Each runs in JavaScriptCore, in an isolate of its own, and nothing of it may reach the app but words. What it finds there is what Sora offers (`script_world.dart`), so a change can break modules that people already have. A script that finds nothing rarely says so, so `ModuleSite.trouble` and `ModuleEngine.complaint` keep what went wrong last, for the message. Its only way out is `ModuleSite`, which keeps it out of the home network. After a script was stopped for going on too long, JavaScriptCore refuses the next call, so it is started anew. An address may hold a token, so the log only gets its host (`withoutAddresses`, `PlaybackInitParams.isPrivate`).
- **Modules from 0.8.3 and 0.8.4.** Nothing reads them any more. They stay in the box `modules` under `state` and `show …`, and what people signed in with stays in the Keychain, for whoever goes back.
- **Pages inside Settings.** They have a navigator of their own. A page that has done its work leaves with `context.maybePop()`, since the root one would close all of Settings.
- **Subtitles.** mpv draws them. It finds those beside a file by itself (`sub-auto`). Those of a server come with `sub-add` once the video is open and mpv has chosen its own tracks (`sid` says "auto" until then). `SubtitleStyle` says how they look. Those with a style of their own (ASS) keep it until someone chooses another, and `sub-ass-override=force` leaves signs with a fixed place alone. `sub-file-paths` is only for links, or every file would be in the list twice.
- **Certificates.** On Windows, Dart only trusts the authorities that Windows has fetched so far. `TrustedRoots` adds Mozilla's list. Never turn the check off for modules, as their scripts come that way.
- **Turning.** iOS keeps to a turn an app has asked for until the phone itself is turned. `DisplayModeService` therefore asks for the way back upright after full screen, and lets go once the phone itself is upright, or iOS would turn the app straight back.
- **Settings.** A new `SettingKey` needs a `group`. A changed default doesn't reach phones that stored the old one, so give the setting a new name, as `hardwareDecoder` did.
- **Tests with storage.** Writing to Hive inside `testWidgets` never finishes, because time stands still there. Do it in `setUpAll` or in `tester.runAsync`.
- **Tests with a keyboard or a safe area.** Set them on `tester.view`, since a `MediaQuery` around the widget doesn't change by itself.
- **Leftovers.** Nothing uses `lib/pages/popular/popular_controller.dart` and its `.g.dart` any more, and no button leads to the comments in `lib/pages/player/episode_comments_*.dart`. The owner decides when they go.
