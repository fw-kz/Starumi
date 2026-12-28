# Modules and repositories

A module is a small JSON file that tells Starumi how to ask a video library of yours for its shows, such as your own Jellyfin or Emby server. Once you have added it, the episodes that the library has are marked on the page of each show, and Play plays them. A repository is a list of modules.

Modules describe requests and where things are in the answers. There is no JavaScript, there are no hidden web pages, and nothing is read out of websites. The app comes without modules and suggests none. Use them for libraries that you run yourself or are permitted to use.

- [Play from your Jellyfin or Emby server](#play-from-your-jellyfin-or-emby-server)
- [When something doesn't work](#when-something-doesnt-work)
- [Write a module](#write-a-module)
- [Security and network rules](#security-and-network-rules)
- [A list of modules](#a-list-of-modules)

## Play from your Jellyfin or Emby server

1. Make an API key on your server. In Jellyfin it is in the dashboard, under API Keys. In Emby it is in the settings of the server, under Advanced and then API Keys.
2. In Starumi, open Settings and then Modules, and tap Add a module.
3. Paste the link for your server and tap Continue:
   - Jellyfin: `https://github.com/fw-kz/Starumi/blob/v0.8.4-modules/docs/modules/jellyfin.json`
   - Emby: `https://github.com/fw-kz/Starumi/blob/v0.8.4-modules/docs/modules/emby.json`
4. Check what the module says about itself, and tap Continue.
5. Enter the address you open your server with, such as `192.168.1.20:8096`, and the API key.

At home the address of the computer will do. To watch from elsewhere, enter the address your server has in the internet, such as `jellyfin.example.com`.

The first time, iOS asks whether Starumi may find devices on your local network. Allow it. If the server didn't answer meanwhile, tap Sign in once more.

Whoever has an API key can do everything on your server, so don't share it. To take it away from Starumi, delete it on the page where you made it.

### Which show is it?

AniList has an entry for each season, while most libraries have one show with seasons in it. Starumi goes by the names, the seasons, the years and the days the episodes came out. Where that leaves a doubt, it asks which show or which season it is, and remembers the answer. To change it, tap + beside the episodes of the show, and then From a module.

Your own videos come first. An episode that you have added yourself plays from there, and the module has the others.

## When something doesn't work

The page of a module in Settings has Test it, which goes the whole way to a video and says how far it got.

| What it says | What to do |
| --- | --- |
| This isn't a module for Starumi | It was made for another app. Starumi only reads the format below. |
| This isn't a module, or its JSON has a mistake in it | The link may lead to a web page. On GitHub, open the file of the module and take the address of that. |
| The module is missing “…” | Whoever wrote the module has to add it. [Write a module](#write-a-module) says where it belongs. |
| Could not reach the server | Check that the server is on, and that the iPhone is in the same Wi-Fi. In the Settings of the iPhone, under Apps and Starumi, Local Network has to be on. |
| The server doesn't use https | Away from home, an address without encryption only works when you tap Connect. A VPN such as Tailscale is safer. |
| The certificate of the server isn't trusted | Nobody vouches for a certificate that a server made itself. If the server is yours, tap Trust when Starumi asks. Only Apple's player still refuses it then. |
| The server has another certificate than before | If you changed it, sign in again and tap Trust. If you didn't, you may be connected to somebody else's server. |
| The server rejected the sign-in details | Check the API key. It may have been deleted on the server. |
| No video address was found | The answer has no address where the module looks for it. Whoever wrote the module has to correct it. |
| There is no video where the module says that it is | The same, or the video was deleted from the library. |

Episodes from a module can't be downloaded or cast to a TV yet.

## Write a module

The ones above are good to start from: [jellyfin.json](modules/jellyfin.json) and [emby.json](modules/emby.json). Put your file anywhere that has an `https://` address, or pick it with Choose from Files.

```json
{
  "formatVersion": 2,
  "id": "org.example.library",
  "name": "My library",
  "version": "1.0.0",
  "author": "Your name",
  "icon": "",
  "source": {
    "defaultBaseUrl": "https://library.example.org",
    "allowCustomBaseUrl": true,
    "timeoutSeconds": 12
  },
  "auth": {
    "type": "token",
    "fields": [
      { "key": "baseUrl", "label": "Server address", "secret": false, "required": false },
      { "key": "token", "label": "Access token", "secret": true, "required": true }
    ],
    "inject": { "location": "header", "name": "Authorization", "prefix": "Bearer ", "fieldKey": "token" }
  },
  "requests": {
    "search": {
      "path": "/search",
      "query": { "q": "{{query}}", "year": "{{year}}" },
      "mapping": { "itemsPath": "results", "id": "id", "title": "title", "year": "year" }
    },
    "episodes": {
      "path": "/shows/{{showId}}/episodes",
      "mapping": { "itemsPath": "episodes", "id": "id", "title": "title", "season": "season", "episode": "number" }
    },
    "stream": {
      "path": "/episodes/{{episodeId}}/play",
      "mapping": { "url": "videoUrl" }
    }
  }
}
```

### The module itself

| Name | What it is |
| --- | --- |
| `formatVersion` | 1 or 2. Both are read in the same way. |
| `id` | Tells the module from others. It never changes. |
| `name`, `author` | What people see. |
| `version` | Such as `1.0.0`. A higher one at the same address is offered as an update. |
| `icon` | The `https://` address of a small picture. Can be left out. |
| `source.defaultBaseUrl` | The address that every request starts with. Without it, people are asked for the address of their server. |
| `source.allowCustomBaseUrl` | With `false`, nobody can enter another address. |
| `source.timeoutSeconds` | How long the server has for each answer, from 2 to 60 seconds. It is 12 when this is left out. |

### Signing in

`auth.fields` are what people are asked for. Each has a `key` and a `label`. The one with the key `baseUrl` is the address of the server. A `secret` one is hidden while people type it. Those that are `required` have to be filled in, and `help` is a line beneath them, such as where to find a key.

`auth.inject` says which of them goes along with every request, in a `header` or as a parameter in the `query`. The value of the field stands behind the `prefix`. A server that needs nothing has no `auth`.

This format can't sign in with a user name and a password. Use a key or a token that the server gives out.

### The requests

Each has a `path`, and can have a `query` and `headers`.

- **`search`** looks for shows. Its `mapping` needs `id` and `title`. `originalTitle` and `year` help to find the right one. Test it asks without a title first, and most libraries then answer with all that they have.
- **`episodes`** lists the episodes of `{{showId}}`. Its `mapping` needs `id`. `season` and `episode` say which one it is, and season 0 is for specials. `title` and `aired`, the day it came out, help to tell the seasons apart. A film has no list of episodes, and is played with its own id.
- **`stream`** says where the video of `{{episodeId}}` is. Its `mapping` needs `url`.

A `mapping` says where things are in the answer: `Name`, or `MediaSources[0].Id`. `itemsPath` leads to the list. When the answer itself is the list, `itemsPath` is empty.

For `stream` there is more:

| Name | What it is |
| --- | --- |
| `url` | Where the address is in the answer. With names in braces it is the address itself, such as `/Videos/{{episodeId}}/stream?static=true`. An address that starts with `/` is on the module's own server. |
| `headersPath` | Where the answer has headers that the video needs. |
| `headers` | Headers for the video, each with a place in the answer or a fixed text. |
| `subtitlesPath` | Where the list of subtitles is, for those that aren't in the video itself. |
| `subtitleUrl`, `subtitleLang`, `subtitleLabel` | Where each of them has its address, its language and its name. |

Jellyfin and Emby have two things of their own. `MediaSources[0].Path` is where a video is on the server's disk, which is no address. As the `url` it stands for the address they hand the video out at. And with `DeliveryUrl` as the `subtitleUrl`, subtitles that lie beside a video are found as well.

### Names in braces

They can be used in `path`, `query`, `headers` and `url`.

| Name | What it stands for |
| --- | --- |
| `{{query}}` | The title to look for. |
| `{{year}}` | The year the show came out, when that is known. |
| `{{showId}}` | The `id` that `search` has found. |
| `{{episodeId}}` | The `id` that `episodes` has found. |
| `{{auth.token}}` | What was entered for the field with the key `token`. `{{token}}` is the same. |

A parameter or a header is left out when there is nothing to put in the place of its names.

## Security and network rules

- Addresses in the internet need `https://`. At home, `http://` will do: `localhost`, names that end in `.local`, `.lan` or `.home`, and `10.x.x.x`, `172.16.x.x` to `172.31.x.x` and `192.168.x.x`. For any other server without encryption, Starumi asks when you sign in, and what you decide goes for that one server only. It is the same with a certificate that a server made itself.
- What is entered in a `secret` field is kept in the Keychain of the iPhone. It is never written to a file or to the log.
- What you sign in with only goes to the module's own server, not even to where that server sends Starumi.
- An update that uses another server, or wants to sign in differently, starts without the old sign-in.
- Every request has a limit of time, so a slow server never holds up the app or another module.

## A list of modules

Whoever has several modules can keep a list of them. It is added with its link in the same way, and shows what can be added from it, one by one or with Add all.

```json
{
  "name": "My modules",
  "author": "Your name",
  "modules": [
    {
      "id": "org.example.library",
      "name": "My library",
      "version": "1.0.0",
      "author": "Your name",
      "url": "https://example.org/modules/my-library.json"
    }
  ]
}
```

`url` is the address of the module, or the name of a file beside the list. [repository.json](modules/repository.json) is one with the two modules above.
