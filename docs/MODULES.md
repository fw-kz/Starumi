# Modules

A module tells Starumi how to find shows in one place and play them from there. That can be a site, or a server of your own. Once you have added it, the episodes it has are marked on the page of each show, and Play plays them.

Starumi reads modules in the format of [Sora](https://github.com/cranci1/Sora), which other apps such as Shirox read as well. It comes without modules and suggests none. A module is a small program that somebody has written, so only add what you trust, and use modules for videos that you have the right to watch.

- [Add a module](#add-a-module)
- [Play from your own Jellyfin or Emby server](#play-from-your-own-jellyfin-or-emby-server)
- [Play from a folder on your computer](#play-from-a-folder-on-your-computer)
- [Which show is it?](#which-show-is-it)
- [When something doesn't work](#when-something-doesnt-work)
- [Write a module of your own](#write-a-module-of-your-own)

## Add a module

1. In Starumi, open Settings and then Modules, and tap Add a module.
2. Paste the link of the module and tap Continue. It ends in `.json`. The link of a list of modules works in the same way, and so does one that starts with `sora://`.
3. Check what the module says about itself and tap Add module.

A module can also be on the iPhone. Tap Choose from Files, and choose its `.json` file and its `.js` file together.

Play asks the modules from top to bottom. Hold one in the list to move it. When there is a newer version at the same link, the list says so, and the page of the module has a button to take it.

## Play from your own Jellyfin or Emby server

This example needs two things from you, the address of your server and a key.

1. Download [jellyfin.json](modules/jellyfin.json) and [jellyfin.js](modules/jellyfin.js) and open them in a text editor.
2. In both of them, write the address you open your server with in the place of `http://192.168.1.20:8096`.
3. Make a key on the page of your server, in the Dashboard under API Keys. In `jellyfin.js`, put it between the quotation marks of `const key = ''`.
4. Save both files where your iPhone finds them, such as in iCloud Drive, and add them with Choose from Files.

Whoever has the file with the key can open everything on your server, so don't share it. Starumi keeps a copy of the script on the iPhone, with the key in it.

The first time, iOS asks whether Starumi may find devices on your local network. Allow it.

## Play from a folder on your computer

This needs [Caddy](https://caddyserver.com), a small free program that shares a folder in your home network. The folder should have a folder for each show, with the episodes in it:

```
Anime
├── Frieren
│   ├── Frieren - 01.mkv
│   ├── Frieren - 01.en.srt
│   └── Frieren - 02.mkv
└── Frieren S2
    └── Frieren S2 - 01.mkv
```

1. Download Caddy and start it with your folder. On Windows, in the folder that `caddy.exe` is in:

   ```
   .\caddy file-server --browse --listen :8080 --root "D:\Anime"
   ```

   When Windows asks, allow it for private networks only. Whoever is in your network can open the folder for as long as Caddy runs, and nobody needs a password.
2. Download [folder.json](modules/folder.json) and [folder.js](modules/folder.js). In both of them, write the address of the computer and the number from above in the place of `http://192.168.1.20:8080`. On Windows, `ipconfig` says the address, next to "IPv4 Address".
3. Add both files with Choose from Files.

A show with folders for its seasons inside its own folder isn't read. Give each season a folder beside the others, as with "Frieren S2" above.

## Which show is it?

AniList has an entry for each season. Some sites do the same, others have one show with seasons in it, and some count all of its episodes as one. Starumi goes by the names, the years, the seasons, and what TheTVDB says about each episode. Where that leaves a doubt, it asks which show or which season it is, and remembers the answer. To change it, tap + beside the episodes of the show, and then From a module.

Your own videos come first. An episode that you have added yourself plays from there, and the module has the others.

When a module has the show but not the video, Starumi asks the next one. It doesn't when you have chosen the module for this show yourself.

Many modules have an episode several times: from other servers, in other languages or qualities. While it plays, tap More options and then Stream to change it. The video goes on where it was, and the next episodes use the stream of the same name.

## When something doesn't work

The page of a module in Settings has Test it, which goes the whole way to a video and says how far it got.

| What it says | What it means |
| --- | --- |
| It finds no shows | The site has changed, or it turns the app away. There may be a newer version of the module. |
| … doesn't answer | The site is down, or the iPhone isn't connected. For a server at home, Local Network has to be on in the Settings of the iPhone, under Apps and Starumi. |
| This module opens its site in a hidden browser | Some sites only let browsers in. Modules for them need an app that has one inside, which Starumi doesn't. |
| This module only runs in the app Sora | Its script asks whether it is in Sora, and Starumi doesn't pretend to be. |
| The script went on for too long | There is a mistake in the script. |
| … is in your home network | Only a module whose own site is at home can ask anything there. |
| This module was made for Starumi 0.8.3 or 0.8.4 | Those versions read modules of another kind. |

Episodes from a module can't be downloaded or cast to a TV yet. Apple player and AirPlay plays them.

## Write a module of your own

A module is two files: a `.json` file that says what it is, and a script in JavaScript that does the work. The two examples above are good to start from.

### The file

```json
{
  "sourceName": "My library",
  "author": { "name": "Your name" },
  "version": "1.0",
  "language": "English",
  "quality": "1080p",
  "baseUrl": "https://library.example",
  "searchBaseUrl": "https://library.example/search?q=%s",
  "scriptUrl": "https://example.com/my-library.js",
  "asyncJS": true
}
```

| Name | What it is |
| --- | --- |
| `sourceName` | What the module is called. |
| `scriptUrl` | The address of the script. In Starumi its name is enough when it is beside this file. |
| `author`, `language`, `quality`, `iconUrl` | What people see. They can be left out. |
| `version` | Such as `1.0`. A higher one at the same address is offered as an update. |
| `baseUrl` | The site that the module is about. People see it before they add the module. |
| `asyncJS` | `true` when the script asks the site itself. With `false`, Starumi fetches each page and hands its text to the script. |
| `searchBaseUrl` | Where the site looks for a title, with `%s` in its place. Only needed without `asyncJS`. |

Other apps need `streamType` (`HLS` or `MP4`), `softsub` and `streamAsyncJS` as well. Starumi sees for itself.

### The script

It has a function for each step. They can be `async`, and return either what the table says or the same as JSON text.

| Function | Gets | Returns |
| --- | --- | --- |
| `searchResults` | a title | a list of `{ title, image, href }` |
| `extractDetails` | the `href` of a show | a list with one `{ description, aliases, airdate }` |
| `extractEpisodes` | the `href` of a show | a list of `{ number, href }` |
| `extractStreamUrl` | the `href` of an episode | the address of the video, or an object with more |

Without `asyncJS`, each gets the text of the page instead: the first that of `searchBaseUrl`, and the others that of the `href`.

- **Shows.** `href` can be anything that the other functions understand. Starumi has covers and descriptions of its own, so it does without `image`. It only calls `extractDetails` when several shows have the same name, and tells them apart by the year in `airdate`.
- **Episodes.** An episode can also have a `season` and a `title`. When there is no `season` and the numbers start over, that begins the next one. Season 0 is for specials. Starumi also takes the name of a file as a `number`, such as "Frieren - 01.mkv". A film is a list of one.
- **The video.** The object can have a `stream` or several `streams`, and `subtitles`:

  ```js
  return JSON.stringify({
    streams: [
      { title: '1080p', streamUrl: 'https://media.example/1.m3u8', headers: { Referer: 'https://library.example/' } },
      { title: '720p', streamUrl: 'https://media.example/2.m3u8' },
    ],
    subtitles: [
      { label: 'English', language: 'en', url: 'https://media.example/1.vtt' },
    ],
  });
  ```

  A stream can have `subtitles` of its own. Without `headers`, the video is asked for as if from `baseUrl`. When one stream doesn't open, Starumi goes on with the next one. When there is no video, return an empty list, and Starumi asks the next module.

When a function fails with an `Error`, people read its message, so write one that helps them. When it finds no video, they read which site refused to answer, or else the last mistake that went to `console.error`.

### What a script finds around it

It has the language itself, as Safari has it, but nothing of a web page: there is no `window` and no `document`.

| Name | What it does |
| --- | --- |
| `fetchv2(address, headers, method, body, redirect, encoding)` | Asks a site, and gives an object with `status`, `ok`, `url`, `headers`, `text()` and `json()`. All but the address can be left out. A `body` that is an object is sent as JSON. With `redirect` set to `false`, a site that leads elsewhere isn't followed. |
| `fetch(address, headers)` | Asks a site, and gives the text of its answer. It can also be used the way browsers have it. |
| `fetchV2Native`, `fetchNative` | What Sora makes the two above of, for scripts that call them. |
| `btoa(text)`, `atob(text)` | To Base64 and back. |
| `setTimeout`, `setInterval`, `clearTimeout`, `clearInterval` | As in browsers. |
| `console.log`, `console.error`, `log` | What goes to `console.error` is in Settings under Storage and logs, in Error logs. |

### What Starumi makes sure of

- A script runs on its own, apart from the app and from other modules. It can ask sites, and gets to nothing else: no files, no settings and no other app.
- It can't ask anything in the home network, unless its `baseUrl` is there.
- The file and the script need `https://`, unless they come from the home network.
- Cookies stay with the module that got them, and are gone a few minutes after it was last asked.
- A script that goes on for ten seconds without a pause is stopped.
- The log names the servers that a script or a video asks, but never holds a whole address.

### A list of modules

Whoever has several modules can keep a list of them. It is added with its link in the same way, and shows what can be added from it, one by one or all at once. [repository.json](modules/repository.json) is one with the two examples.

```json
{
  "name": "My modules",
  "author": "Your name",
  "modules": [
    { "name": "My library", "description": "In English", "url": "my-library.json" }
  ]
}
```

`url` is an address, or the name of a file beside the list. A list can also be nothing but the addresses: `["https://example.com/my-library.json"]`.

### Try it

Test it, on the page of the module in Settings, says how far it gets. To run a module from a computer, see `test/module_examples_test.dart`, which does it with the two examples. It uses JavaScriptCore, the engine that iOS has. A Mac comes with it, and on Debian and Ubuntu it is in the package `libjavascriptcoregtk-4.1-0`. If it is somewhere else, name the file in `JAVASCRIPTCORE`. Without it, the tests that run scripts are left out.

## Where the format comes from

The format is that of [Sora](https://github.com/cranci1/Sora) by cranci1, and [its documentation](https://soradocs.readthedocs.io) describes it in more detail. Starumi has its own code to read it, and isn't affiliated with Sora or with Shirox.
