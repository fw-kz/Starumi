// Plays the videos in a folder that a computer shares with Caddy. The folder
// has one for each show, with the episodes in it.
//
// Fill in the address of the computer, here and in folder.json.
const computer = 'http://192.168.1.20:8080';

const isVideo = (name) => /\.(mkv|mp4|m4v|mov|webm|avi|ts)$/i.test(name);
const isSubtitles = (name) => /\.(srt|ass|ssa|vtt)$/i.test(name);
const withoutEnding = (name) => name.replace(/\.[^.]+$/, '');

// What is in a folder. Names of folders end in "/".
async function list(path) {
  const answer = await fetchv2(computer + path, { 'Accept': 'application/json' });
  if (answer.status !== 200) throw new Error(`The computer refused (${answer.status})`);
  return (await answer.json()).map((entry) => entry.name);
}

const pathOf = (folder, name) =>
    folder + name.split('/').map(encodeURIComponent).join('/');

// The names people give their folders have more in them than the title, so all
// of them are handed over. Starumi knows which is which.
async function searchResults(title) {
  const folders = (await list('/')).filter((name) => name.endsWith('/'));
  return JSON.stringify(folders.map((name) => ({
    title: name
        .slice(0, -1)
        // Who made it, how good it is, and which episodes there are.
        .replace(/^\[[^\]]*\]\s*(?=\S)/, '')
        .replace(/[\[(][^\])]*(\d{3,4}p|bd|web|batch|\d+\s*-\s*\d+)[^\])]*[\])]/gi, '')
        .trim(),
    href: pathOf('/', name),
  })));
}

async function extractEpisodes(folder) {
  const videos = (await list(folder)).filter(isVideo);
  // Starumi reads the number of the episode in the name.
  return JSON.stringify(videos.map((name) => ({
    number: name,
    href: pathOf(folder, name),
  })));
}

async function extractStreamUrl(path) {
  const cut = path.lastIndexOf('/') + 1;
  const folder = path.slice(0, cut);
  const name = decodeURIComponent(path.slice(cut));
  const names = await list(folder);
  if (!names.includes(name)) return JSON.stringify({ streams: [] });
  return JSON.stringify({
    stream: computer + path,
    // Those that share its name, with a language in between or not.
    subtitles: names
        .filter((other) => isSubtitles(other) &&
            `${withoutEnding(other)}.`.startsWith(`${withoutEnding(name)}.`))
        .map((other) => ({
          label: withoutEnding(other).slice(withoutEnding(name).length + 1),
          url: computer + pathOf(folder, other),
        })),
  });
}
