# Modules

A module is a small file that tells Starumi how to ask a video library of yours for its shows: a Jellyfin server, an Emby server, or a folder that your computer shares. Once you have added it, the episodes that the library has are marked on the page of each show, and Play plays them.

The app comes without modules and suggests none. A module holds no code, only a description of a few requests, so nothing in it can run. Use modules for videos that you have the right to watch.

- [Play from a Jellyfin server](#play-from-a-jellyfin-server)
- [Play from an Emby server](#play-from-an-emby-server)
- [Play from a folder on your computer](#play-from-a-folder-on-your-computer)
- [When something doesn't work](#when-something-doesnt-work)
- [Write a module of your own](#write-a-module-of-your-own)
- [The second format](#the-second-format)

## Play from a Jellyfin server

1. In Starumi, open Settings and then Modules, and tap Add a module.
2. Paste this link and tap Continue: `https://github.com/fw-kz/Starumi/blob/v0.8.3-modules/docs/modules/jellyfin.json`
3. Check what the module says about itself and tap Continue.
4. Enter the address you open Jellyfin with, such as `192.168.1.20:8096`, your username and your password.

At home the address of the computer will do. To watch from elsewhere, enter the address your server has in the internet, such as `jellyfin.example.com`. If it doesn't use https there, Starumi asks before it goes on, because others on the way could read your password.

The first time, iOS asks whether Starumi may find devices on your local network. Allow it. If the server didn't answer meanwhile, tap Sign in once more.

Your password is only used to sign in. Starumi keeps what the server gives for it, in the Keychain of your iPhone. The server lists the iPhone as a device, and you can sign it out there or with Sign out on the page of the module.

## Play from an Emby server

The same, with this link: `https://github.com/fw-kz/Starumi/blob/v0.8.3-modules/docs/modules/emby.json`

Sign in with the user of the server itself. An Emby Connect account doesn't work here.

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
2. Add this module in Starumi: `https://github.com/fw-kz/Starumi/blob/v0.8.3-modules/docs/modules/folder.json`
3. Enter the address of the computer and the number from above, such as `192.168.1.20:8080`. On Windows, `ipconfig` says the address, next to "IPv4 Address".

A show with folders for its seasons inside its own folder isn't read. Give each season a folder beside the others, as with "Frieren S2" above.

## Which show is it?

AniList has an entry for each season, while most libraries have one show with seasons in it. Starumi goes by the names, the seasons and the days the episodes came out. Where that leaves a doubt, it asks which show or which season it is, and remembers the answer. To change it, tap + beside the episodes of the show, and then From a module.

Your own videos come first. An episode that you have added yourself plays from there, and the module has the others.

## When something doesn't work

The page of the module in Settings has Test it, which goes the whole way to a video and says how far it got.

| What it says | What to do |
| --- | --- |
| The server doesn't answer | Check that the server is on, and that the iPhone is in the same Wi-Fi. In the Settings of the iPhone, under Apps and Starumi, Local Network has to be on. |
| The server doesn't use https | Away from home, an address without encryption only works when you tap Connect. A VPN such as Tailscale is safer, and doesn't need it. |
| The certificate of the server isn't trusted | Nobody vouches for a certificate that a server made itself. If the server is yours, tap Trust when Starumi asks. Only Apple's player still refuses it then. |
| The server has another certificate than before | If you changed it, sign in again and tap Trust. If you didn't, you may be connected to somebody else's server. |
| The server has signed you out | Sign in again on the page of the module. |
| There is no video where the module says that it is | The server works, but the module has the wrong address for the video. Whoever wrote it has to correct it. |

Episodes from a module can't be downloaded or cast to a TV yet.

## Write a module of your own

A module can describe any library that answers with JSON. The three above are good to start from: [jellyfin.json](modules/jellyfin.json), [emby.json](modules/emby.json) and [folder.json](modules/folder.json). Put the file anywhere that has an `https://` address, or pick it with Choose from Files.

### The file

```json
{
  "format": "starumi.module",
  "formatVersion": 1,
  "id": "my-library",
  "name": "My library",
  "version": "1.0",
  "author": "Your name",
  "server": "Your own server",
  "baseUrl": "{server}",
  "signIn": {},
  "headers": {},
  "requests": { "find": {}, "episodes": {}, "play": {} }
}
```

| Name | What it is |
| --- | --- |
| `id` | Tells the module from others. Letters, digits, dots and dashes. It never changes. |
| `name`, `author`, `description` | What people see. The description can be left out. |
| `version` | Such as `1.0`. A higher one at the same address is offered as an update. |
| `server` | Whose videos these are, in words. People see it before they add the module. |
| `baseUrl` | What every request starts with. Usually `{server}`, an address that was entered. |
| `icon` | The `https://` address of a small picture. Can be left out. |
| `testTitle` | What Test it looks for. Without it, it asks with an empty title, which most libraries answer with everything they have. |
| `headers` | Sent with everything that goes to the server, the video included. |
| `timeout` | How many seconds the server has for each answer, from 2 to 60. Can be left out, and is 12 then. |

### Names in braces

`{title}` stands for a value. It can be used wherever the table says, and Starumi writes it in the way the place needs, so nothing has to be encoded.

| Name | Where |
| --- | --- |
| what people enter to sign in, such as `{server}` | everywhere. A password only in `signIn.request`. |
| what `signIn.request` keeps, such as `{token}` | everywhere after that |
| `{device}`, a random name for this iPhone | everywhere |
| `{title}`, `{year}` | `requests.find` |
| `{show.id}` and the other fields of `find` | `requests.episodes`, `requests.play` |
| `{episode.id}` and the other fields of `episodes` | `requests.play` |
| `{play.source}` and whatever else `play` keeps | `requests.play.address` and the subtitles |
| `{subtitle.index}` and the other fields of the subtitles | the address of the subtitles |

A parameter in `query` or a header is left out when it is empty, or when nothing is known for any of its names.

### Paths, lists and conditions

- A path says where something is in an answer: `User.Id`, or `MediaSources[0].Id`. Several in a list are tried in turn: `["Title", "DisplayTitle"]`.
- `items` is the path to the list. Without it, the answer itself is the list.
- `where` says which items count: `{ "Type": "Movie" }`. Several values in a list all count, and a star stands for any beginning or end: `{ "name": ["*.mkv", "*.mp4"] }`. An empty text means that it isn't there.

### Signing in

```json
"signIn": {
  "fields": [
    { "key": "server", "label": "Server", "type": "url", "until": "/web" },
    { "key": "username", "label": "Username" },
    { "key": "password", "label": "Password", "type": "password", "required": false }
  ],
  "request": {
    "path": "/Users/AuthenticateByName",
    "body": { "Username": "{username}", "Pw": "{password}" },
    "keep": { "token": "AccessToken", "userId": "User.Id" }
  }
}
```

- Each field has a `key` and a `label`. The `type` is `url`, `text`, `password` or `token`. `help` is a line beneath it, and `default` is what it starts with.
- `until` cuts an address that was copied together with the page that was open.
- `request` can be left out when there is nothing to ask, as with a key that people enter. With it, a password isn't kept. What `keep` takes from the answer is.
- When a server answers 401, Starumi asks to sign in again.

Leave out `signIn` when the server needs nothing. `baseUrl` is then an address, and people see its host before they add the module.

### The requests

Each has a `path` that starts with `/`, and can have a `method` (`GET` or `POST`), a `query`, `headers`, and a `body` (sent as JSON) or a `form`. They all go to `baseUrl`.

**`find`** looks for shows. Its `fields` need `id` and `title`. `originalTitle` and `year` help to find the right one. `film` is a condition that says which of them are a single video.

**`episodes`** lists the episodes of `{show.id}`. Its `fields` need `id`. `number` and `season` say which episode it is. A number may be the name of a file, such as "Frieren - 01.mkv". Season 0 is for specials. `title` and `aired`, the day it came out, help to tell the seasons apart.

**`play`** says where the video is. `address` is a whole address, or one that starts with `/`. When the server has to be asked first, `path` and the rest of a request do that, and `keep` takes what the address needs from the answer.

The address can also be that of a playlist (`.m3u8`). The player then sends `headers` to every address in it, so use one only when all of its parts are on the same server.

`play.subtitles` is for those that aren't in the video itself. It has `items`, `where`, `fields` and an `address`. The fields `label` and `language` are what people see. With `number`, only those of the episode count, which is for a folder that has them all.

```json
"play": {
  "path": "/Items/{episode.id}/PlaybackInfo",
  "query": { "userId": "{userId}" },
  "keep": { "source": "MediaSources[0].Id" },
  "address": "/Videos/{episode.id}/stream?static=true&mediaSourceId={play.source}"
}
```

### What Starumi makes sure of

- Nothing of the sign-in goes to another server than the one that was entered, not even when that server sends Starumi elsewhere.
- An address needs `https://`, unless it is in the home network or somebody has agreed to go without. That, and the trust in a certificate a server made itself, goes for this one server only.
- An update that uses another server, or asks to sign in differently, starts without the old sign-in.
- The app's log names the server that a video comes from, but never holds a whole address or anything of the sign-in.

### A list of modules

Whoever has several modules can keep a list of them. It is added with its link in the same way, and shows what can be added from it, one by one or with Add all.

```json
{
  "format": "starumi.repository",
  "formatVersion": 1,
  "name": "My modules",
  "author": "Your name",
  "modules": [
    { "id": "my-library", "name": "My library", "version": "1.0", "description": "Plays from my library.", "url": "my-library.json" }
  ]
}
```

`url` is an address, or the name of a file beside the list. [repository.json](modules/repository.json) is one with the three modules above.

## The second format

Modules can also be written in a second format, which says the same in other words. Starumi reads both, and everything above goes for both of them. Such a file has no `"format"`, its `formatVersion` is 1 or 2, and names stand in two pairs of braces.

```json
{
  "formatVersion": 2,
  "id": "org.example.jellyfin",
  "name": "My Jellyfin",
  "version": "1.0.0",
  "author": "Your name",
  "source": { "defaultBaseUrl": "", "allowCustomBaseUrl": true, "timeoutSeconds": 12 },
  "auth": {
    "fields": [
      { "key": "baseUrl", "label": "Server address", "required": true },
      { "key": "token", "label": "API key", "secret": true, "required": true }
    ],
    "inject": { "location": "header", "name": "Authorization", "prefix": "MediaBrowser Token=", "fieldKey": "token" }
  },
  "requests": {
    "search": {
      "path": "/Items",
      "query": { "searchTerm": "{{query}}", "includeItemTypes": "Series", "recursive": "true", "fields": "ProductionYear" },
      "mapping": { "itemsPath": "Items", "id": "Id", "title": "Name", "year": "ProductionYear" }
    },
    "episodes": {
      "path": "/Shows/{{showId}}/Episodes",
      "mapping": { "itemsPath": "Items", "id": "Id", "title": "Name", "season": "ParentIndexNumber", "episode": "IndexNumber" }
    },
    "stream": {
      "path": "/Items/{{episodeId}}/PlaybackInfo",
      "mapping": { "url": "/Videos/{{episodeId}}/stream?static=true" }
    }
  }
}
```

This one works with Jellyfin and Emby. It needs an API key, which both make in their dashboard, because this format can't sign in with a password. The first format can, so use that where you have the choice.

| In this format | In the first one |
| --- | --- |
| `source.defaultBaseUrl` | `baseUrl`, or the `default` of the field with the address |
| `source.allowCustomBaseUrl` | With `false`, nobody is asked for an address. |
| `source.timeoutSeconds` | `timeout` |
| `auth.fields` | `signIn.fields`. The one called `baseUrl` is the address of the server, and `secret` ones are a `token`. |
| `auth.inject` | One of the `headers`, or with `"location": "query"` a parameter of each request |
| `requests.search`, `requests.stream` | `requests.find`, `requests.play` |
| `mapping.itemsPath` and the rest of `mapping` | `items` and `fields` |
| `mapping.url` | `play.address`. It is a path into the answer, or the address itself when it has names in braces. |
| `subtitlesPath`, `subtitleUrl`, `subtitleLang`, `subtitleLabel` | `play.subtitles` |
| `{{query}}`, `{{showId}}`, `{{episodeId}}` | `{title}`, `{show.id}`, `{episode.id}` |
| `{{auth.token}}`, `{{token}}` | `{token}` |

`headersPath` and `headers` in the `mapping` of `stream` do nothing. The video gets what goes to the server anyway, and other servers get nothing.

A list of modules in this format has a `name` and `modules`, each with an `id`, a `name` and a `url`.
