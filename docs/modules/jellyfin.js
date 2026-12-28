// Plays the shows and films on your own Jellyfin or Emby server.
//
// Fill in these two, and the address in jellyfin.json as well.

// What you open the server with.
const server = 'http://192.168.1.20:8096';

// You make a key on the page of the server, under Dashboard and API Keys.
const key = '';

const headers = {
  'Authorization': `MediaBrowser Token="${key}"`,
  'X-Emby-Token': key,
};

async function ask(path, query) {
  const parts = Object.entries(query)
      .map(([name, value]) => `${name}=${encodeURIComponent(value)}`);
  const answer = await fetchv2(`${server}${path}?${parts.join('&')}`, headers);
  if (answer.status === 401) throw new Error('The server doesn\'t know this key');
  if (answer.status !== 200) throw new Error(`The server refused (${answer.status})`);
  return (await answer.json()).Items;
}

async function searchResults(title) {
  const found = await ask('/Items', {
    SearchTerm: title,
    IncludeItemTypes: 'Series,Movie',
    Recursive: true,
    Fields: 'ProductionYear',
    Limit: 20,
  });
  return JSON.stringify(found.map((item) => ({
    // Shows of the same name are told apart by the year.
    title: item.ProductionYear ? `${item.Name} (${item.ProductionYear})` : item.Name,
    image: `${server}/Items/${item.Id}/Images/Primary`,
    href: `${item.Type}/${item.Id}`,
  })));
}

async function extractDetails(href) {
  const [item] = await ask('/Items', { Ids: href.split('/')[1], Fields: 'Overview' });
  return JSON.stringify([{
    description: item.Overview ?? '',
    aliases: item.OriginalTitle ?? '',
    airdate: String(item.ProductionYear ?? ''),
  }]);
}

async function extractEpisodes(href) {
  const [type, id] = href.split('/');
  // A film is its only episode.
  if (type === 'Movie') return JSON.stringify([{ number: 1, href: id }]);
  const found = await ask(`/Shows/${id}/Episodes`, { IsMissing: false });
  return JSON.stringify(found
      // Emby lists those without a video as well.
      .filter((item) => item.LocationType !== 'Virtual')
      .map((item) => ({
        number: item.IndexNumber,
        season: item.ParentIndexNumber,
        title: item.Name,
        href: item.Id,
      })));
}

async function extractStreamUrl(id) {
  const [item] = await ask('/Items', { Ids: id, Fields: 'MediaSources' });
  if (!item) return JSON.stringify({ streams: [] });
  return JSON.stringify({
    // There can be a file for each quality.
    streams: item.MediaSources.map((source) => ({
      title: source.Name,
      streamUrl: `${server}/Videos/${id}/stream?static=true&mediaSourceId=${source.Id}`,
      headers,
      // Those in the video itself are there anyway.
      subtitles: source.MediaStreams
          .filter((track) => track.Type === 'Subtitle' && track.IsExternal && track.IsTextSubtitleStream)
          .map((track) => ({
            label: track.Title || track.DisplayTitle,
            language: track.Language,
            url: `${server}/Videos/${id}/${source.Id}/Subtitles/${track.Index}/Stream.${track.Codec}`,
          })),
    })),
  });
}
