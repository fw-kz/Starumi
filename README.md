<div align="center">

<img src="docs/site/icon.png" width="96" alt="The Starumi icon, a star with a moon behind it">

# Starumi

An app for iPhone and Windows for browsing anime, keeping track of what you watch, and playing your own videos with live upscaling.

![iOS 15 or later](https://img.shields.io/badge/iOS-15%20or%20later-0e3a44?logo=apple&logoColor=white)
![Windows 10 or later](https://img.shields.io/badge/Windows-10%20or%20later-0e3a44)
![Version 1.6.1](https://img.shields.io/badge/version-1.6.1-0e3a44)
[![GPL-3.0](https://img.shields.io/badge/licence-GPL--3.0-0e3a44)](LICENSE)
[![Join the Discord](https://img.shields.io/badge/Discord-join-0e3a44?logo=discord&logoColor=white)](https://discord.gg/FgkKSFG7dV)

<a href="https://fw-kz.github.io/Starumi/add/?to=altstore"><img src="docs/site/button-altstore.webp" width="168" alt="Add to AltStore"></a>
<a href="https://fw-kz.github.io/Starumi/add/?to=sidestore"><img src="docs/site/button-sidestore.webp" width="168" alt="Add to SideStore"></a>
<a href="https://github.com/fw-kz/Starumi/releases/latest/download/Starumi-Setup.exe"><img src="docs/site/button-windows.webp" width="168" alt="Get it for Windows"></a>

<img src="docs/site/banner.webp" alt="Your anime, beautifully played. Starumi in a window on a PC and on an iPhone, in front of a sea at night">

</div>

## What it looks like

### On Windows

<img src="docs/site/readme-windows.webp" alt="Two windows of the app: Discover with its sidebar of glass, and the page of a show">

Pages laid out for a big screen, a sidebar of glass that floats over them, and a player for mouse and keyboard.

### On an iPhone

<img src="docs/site/readme-phones.webp" alt="Four pages of the app: Discover, a show, the page under the player, and the library in the light theme">

Liquid Glass, everything in reach of a thumb, and the rest of the season right below the video.

<div align="center"><sub>The pictures here are mock-ups, and the shows in them are made up.</sub></div>

### A player made for anime

<img src="docs/site/readme-player.webp" alt="The player in a window on a PC, and in full screen on an iPhone with a Skip opening button">

- Skips openings and endings when you press the button, or by itself
- Several sound tracks, and subtitles in a style of your own: size, height, colours, outline, shadow or a box
- Picture in picture with subtitles, on Windows and on the iPhone
- DLNA for TVs, and AirPlay through Apple's player on the iPhone
- Watch Together with Syncplay, with a chat over the video

### Live upscaling

<img src="docs/site/readme-upscaling.webp" alt="The same frame twice: on the left a compressed 480p video, on the right the same video with Quality">

Both halves come from the same compressed 480p frame. The right one went through the app's own shaders.

| Level | What it does |
| --- | --- |
| **Sharpen** | Crisper outlines |
| **Efficient** | Anime4K, for a sharper and larger picture. It only works where there are lines, so it is easy on the battery |
| **Quality** | A larger Anime4K model, and a finish that smooths surfaces and draws lines razor sharp |
| **Ultra** | On Windows only: draws every video in 4K (3840 × 2160) in full screen, with the largest models. A smaller monitor shows that as smoother and finer lines. It needs a strong graphics card, and steps down when the video would stutter |

Ultra also puts the black bars of the cinema above and below a 16:9 video. **Cinema bars** in the aspect ratio menu turns them off, and **Additional options** under **Audio and subtitles** can move the subtitles onto the lower one.

### 24 colour looks, or your own

<img src="docs/site/readme-looks.webp" alt="One scene in eight looks: original, Starlit, Solstice, Comet, Supernova, Moondust, Eclipse and Neon">

Starlit and the five after it have the soft skin, deep blacks and teal skies that anime edits are known for. Set how strong a look is, then change the light, single colours, curves, glow and grain. Save the result for every show, or just for one. Subtitles keep their own colours.

A look of your own can be shared as a `.starlook` file, which works on both iPhone and Windows. [The guide to looks](docs/LOOKS.md) says what is in one.

### And around it

- Show pages that take on the colours of their cover, with the show's own title artwork
- A search for episodes, and a bell for new ones
- A library as a grid or a list, kept on your device, with sync between them through your own WebDAV server
- True black and true white themes, and Apple's Liquid Glass on iOS 26 and later.

## Install

### On an iPhone

1. Set up [AltStore](https://altstore.io) or [SideStore](https://sidestore.io) on your iPhone. Both are free, and need a computer for that.
2. Tap **[Add to AltStore](https://fw-kz.github.io/Starumi/add/?to=altstore)** or **[Add to SideStore](https://fw-kz.github.io/Starumi/add/?to=sidestore)** on the iPhone, and install Starumi from the source. New versions show up there too.
3. Open a show and press **Play**. Starumi asks where its video is.

To add the source by hand, use `https://fw-kz.github.io/Starumi/altstore.json`. For Sideloadly and other tools, download the app file from the [latest release](https://github.com/fw-kz/Starumi/releases/latest). It isn't signed.

### On Windows

1. Download **Starumi-Setup.exe** from the [latest release](https://github.com/fw-kz/Starumi/releases/latest) and open it. It needs Windows 10 or later on a 64-bit PC, and no administrator.
2. Windows may say that it protected your PC, because the installer isn't signed. Choose **More info**, then **Run anyway**.
3. Open a show and press **Play**. Starumi asks where its video is.

From 1.5.1 on, Starumi looks for a new version when it opens, and installs it when you choose **Update**. **Settings → Desktop** has a switch for that, and for these three, which are off at first:

- **Open at launch** opens Starumi when Windows starts.
- **Open in background** makes it wait as an icon beside the clock then.
- **Close to tray** keeps it running there when you close the window. Right-click the icon to quit.

**Starumi-Windows.zip** is the same without an installer, and without updating itself: unzip it anywhere and open `Starumi.exe`.

### From an older version

Coming from 0.9 or earlier? Version 1.0 has a new app ID, so it installs beside the old app and starts empty.

## Your videos

Starumi comes with no videos and doesn't look for any by itself. You add your own to a show, and **Play** opens them:

- **Choose files** on Windows takes one video or a whole season. They play from where they are: Starumi doesn't copy them and never deletes them, so leave them in their place.
- **Choose from Files** or **Photos** does the same on an iPhone, where Starumi keeps its own copy. The names of files say which episodes they are.
- **From a computer** on an iPhone is for many or large files. Connect your iPhone with a cable, open [Apple Devices](https://support.apple.com/HT214072) on Windows or Finder on a Mac, choose your iPhone, click **Files** and add them to Starumi.
- **Use a link** plays a video from its own address, such as one on your own computer or server. It can be downloaded as well.
- **A module** finds shows in one place, such as a site or your own Jellyfin server, marks the episodes it has and plays them from there. Starumi reads modules made for [Sora](https://github.com/cranci1/Sora) and comes without any. [The module guide](docs/MODULES.md) shows how to add one, and how to write one.

It plays MKV, MP4, WebM and most other kinds of video, with several sound tracks, and SRT, ASS and VTT subtitles from the video or from a file beside it. Subtitles that are pictures, as on Blu-rays (PGS), don't show.

Only add videos you have the right to watch.

## Keys on Windows

| Key | In the player |
| --- | --- |
| Space, or a click | Play or pause |
| ← and → | Back and forward. Hold → to speed up |
| ↑ and ↓, or the wheel | Volume |
| F or F11, or a double click | Full screen |
| N and P | Next and previous episode |
| M | Mute |
| S | Screenshot, saved in Pictures, Starumi |
| Esc | Back |

Ctrl+F opens the search from anywhere else. Upscaling runs on the graphics card, so Quality needs one from the last few years. AirPlay and alerts for new episodes are only on the iPhone.

## Limits on iPhone

- **Cast** looks for TVs with DLNA. Apple only allows that search in apps with a permission it gives to paid developer accounts, so a sideloaded build may find nothing. **Apple player and AirPlay**, in the player's menu, is the way round it.
- **Picture in picture** opens by itself when you leave the app during a video. Upscaling and colour looks pause while you are in another app, because iOS keeps the graphics chip for the app on the screen.
- Downloads pause when iOS suspends the app in the background.

## Build it without a Mac

1. On your PC, unzip this folder and install [GitHub Desktop](https://desktop.github.com).
2. In GitHub Desktop, choose **File > Add local repository**, pick this folder, then choose **create a repository**.
3. Choose **Publish repository**. Untick **Keep this code private** if you want GitHub's free Mac builds for public projects.
4. On github.com, open the repository's **Actions** tab. The **Build iPhone app** run starts by itself. If it hasn't, open it and choose **Run workflow**.
5. When it finishes, open the run and download **Starumi-iPhone** under Artifacts. Unzip it to get `Starumi.ipa`.
6. Install the `.ipa` with a sideloading tool such as Sideloadly or AltStore.

If the build fails, copy the red error text from the run. On a computer with Flutter, [STARUMI.md](STARUMI.md) says how to work on the app and test it.

## How it works

<details>
<summary><b>Liquid Glass</b></summary>

- **iOS 26 and later:** Apple's own Liquid Glass, tab bar, buttons and menus, through [cupertino_native_better](https://pub.dev/packages/cupertino_native_better).
- **Windows:** the sidebar blurs what is behind it and makes its colours richer. Menus are solid, as in other programs.
- **iOS 15 to 18:** a glass shader (`shaders/liquid_glass.frag`) that bends what is behind it. [LiquidGlassKit](https://github.com/DnV1eX/LiquidGlassKit) takes the same two-way approach; none of its code is used, as it has no licence.

</details>

<details>
<summary><b>Font</b></summary>

All text is San Francisco, Apple's own font. The app asks for it by name in `AppleFont` (`lib/utils/theme.dart`): SF Pro Text below 20 points, SF Pro Display from 20 up. Code and logs use Menlo, the fixed-width font that ships with iOS. Apple doesn't allow San Francisco to be bundled, so it comes from the phone. The Windows version comes with [Inter](https://rsms.me/inter/) (OFL-1.1) in its place.

The website and its pictures use Righteous, Berkshire Swash and [Zen Maru Gothic](https://github.com/googlefonts/zen-marugothic) (all OFL-1.1) for headings, and the icons in the pictures are from [Lucide](https://lucide.dev) (ISC).

</details>

<details>
<summary><b>Title artwork and episode names</b></summary>

Titles show their logo where one exists, English first. [ani.zip](https://api.ani.zip) matches each AniList title to its artwork on Metahub or TheTVDB, and Cinemeta finds the ones it misses by name. Titles without a logo show their name in large type. Episode names also come from ani.zip.

</details>

<details>
<summary><b>Skipping openings</b></summary>

Where an opening and an ending are comes from the chapters of the video. Without any, Starumi asks [AniSkip](https://aniskip.com), where people write the times down, for the show and the episode that plays.

</details>

<details>
<summary><b>What changed from Kazumi</b></summary>

- New Discover and title pages, glass tab bar, true black and true white themes and a new icon
- Discover with a featured card, rows by genre, full category pages and a bell for new episodes
- Title pages coloured from their cover, with the episode list under Play
- A tab bar that splits into two glass circles while scrolling, SF Symbols and an accent colour of your choice
- Library and Search in the style of Apple's own apps, and pages that grow out of their poster and can be pulled back down
- A new player with panes for upscaling, colour, speed, sound and subtitles, episodes and options
- Colour correction with 24 looks for anime, light and colour controls, single colours, curves and effects, and looks of your own
- A button that skips openings and endings, or does it by itself
- Upscaling that first cleans up compressed video, draws it at the size of the screen and sharpens the outlines
- English text throughout
- Show info from AniList instead of Bangumi, with title artwork
- Your own videos, and modules in the format of Sora, in place of Kazumi's rules and their web views
- No schedule, live comments, app updater on the iPhone, Bangumi sync or Bangumi discussions
- Watch Together chat has its own message box, and messages show over the video
- iPhone only: other devices' code, packages, settings and player controls removed
- Needs iOS 15 or later.

</details>

## Credits and licence

Starumi is made by [fw-kz](https://github.com/fw-kz). It is based on [Kazumi](https://github.com/Predidit/Kazumi) (GPL-3.0) and was changed in December 2026. This version is for iPhone and Windows: the Android, macOS and Linux code from Kazumi has been taken out. It is not affiliated with Kazumi. Upscaling builds on [Anime4K](https://github.com/bloc97/Anime4K) (MIT), and show info comes from [AniList](https://anilist.co).

Starumi is released under the GPL-3.0 (see [LICENSE](LICENSE)), so if you share the app you must share its source code too.
