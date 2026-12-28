"""A tiny site for the simulator: a video, a page that isn't one, the modules
of the app's guide, and a server that answers them the way Jellyfin does."""
import http.server, json, os, queue, re, socketserver, sys, threading, time
from urllib.parse import parse_qs, unquote

HERE = os.path.dirname(os.path.abspath(__file__))
# Kept in memory: on a busy Mac, reading it from the disk once took 40 seconds.
with open(os.path.join(HERE, 'v.mp4'), 'rb') as f:
    VIDEO = f.read()
MODULES = {}
for name in os.listdir(os.path.join(HERE, '..', 'starumi', 'docs', 'modules')):
    with open(os.path.join(HERE, '..', 'starumi', 'docs', 'modules', name), encoding='utf-8') as f:
        # Filled in, as the guide asks people to do it.
        MODULES[name] = (f.read().replace('http://192.168.1.20:8096', 'http://127.0.0.1:8765')
                         .replace("const key = ''", "const key = '0123456789abcdef'").encode())
# One with a mistake in its script.
MODULES['endless.json'] = json.dumps({
    'sourceName': 'Endless', 'author': {'name': 'Lab'}, 'version': '1.0', 'baseUrl': 'http://127.0.0.1:8765',
    'searchBaseUrl': 'http://127.0.0.1:8765/%s', 'scriptUrl': 'endless.js', 'asyncJS': True}).encode()
MODULES['endless.js'] = b"""async function searchResults(title) { while (true) {} }
async function extractDetails(id) { return '[]'; }
async function extractEpisodes(id) { return '[]'; }
async function extractStreamUrl(id) { return ''; }
"""
# One whose site is like many real ones: the first server is down, the second
# leads on, wants to know who sent people, and gives out its video in encrypted
# parts that are named like pictures.
MODULES['wild.json'] = json.dumps({
    'sourceName': 'Wild', 'author': {'name': 'Lab'}, 'version': '1.0', 'baseUrl': 'http://127.0.0.1:8765',
    'searchBaseUrl': 'http://127.0.0.1:8765/%s', 'scriptUrl': 'wild.js', 'asyncJS': True}).encode()
MODULES['wild.js'] = b"""const home = 'http://127.0.0.1:8765';
async function searchResults(title) { return JSON.stringify([{ title: "Frieren: Beyond Journey's End", image: '', href: '/w/1' }]); }
async function extractDetails(id) { return JSON.stringify([{ description: '', aliases: '', airdate: '2023' }]); }
async function extractEpisodes(id) { return JSON.stringify([1, 2, 3].map((n) => ({ href: '/w/1/' + n, number: n }))); }
async function extractStreamUrl(id) {
  const headers = { Referer: home + '/w/' };
  const works = { title: 'Works', streamUrl: home + '/wild/go', headers };
  const down = { title: 'Down', streamUrl: home + '/wild/gone.m3u8', headers };
  return JSON.stringify({ streams: id.endsWith('/1') ? [down, works] : [works], subtitles: '' });
}
"""
WILD = {name: open(os.path.join(HERE, 'wild', name), 'rb').read() for name in os.listdir(os.path.join(HERE, 'wild'))}
TOKEN = '0123456789abcdef'
SUBTITLES = '1\n00:00:00,500 --> 00:09:00,000\nThese subtitles come from the server ({})\n'
SHOWS = [{'Id': 's1', 'Name': "Frieren: Beyond Journey's End", 'ProductionYear': 2023, 'Type': 'Series'}]
EPISODES = [{'Id': f'e{n}', 'Name': f'Episode {n}', 'IndexNumber': n, 'ParentIndexNumber': 1,
             'PremiereDate': day + 'T00:00:00.0000000Z'}
            for n, day in enumerate(['2023-09-29', '2023-09-29', '2023-09-29', '2023-09-29', '2023-10-06', '2023-10-13'], 1)]
LINES = queue.SimpleQueue()


def write_lines():
    """Beside the answers, so that none of them waits for the disk."""
    while True:
        sys.stderr.write(LINES.get())
        sys.stderr.flush()


def subtitle(index, language, name):
    return {'Index': index, 'Codec': 'subrip', 'Type': 'Subtitle', 'IsExternal': True, 'IsTextSubtitleStream': True,
            'DisplayTitle': name + ' - SUBRIP - External', 'Language': language}


class Site(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def page(self, body):
        data = f'<!doctype html><html><head><meta charset="utf-8"></head><body>{body}</body></html>'.encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(data)

    def answer(self, code, data, kind='application/json'):
        data = data if isinstance(data, bytes) else json.dumps(data).encode()
        self.send_response(code)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(data)

    def log_message(self, form, *args):
        signed = 'signed in' if TOKEN in (self.headers.get('Authorization') or '') else 'nobody'
        LINES.put(f"{self.log_date_time_string()} {signed} [{self.headers.get('User-Agent')}] {self.headers.get('Range') or ''} {form % args}\n")

    def do_POST(self):
        sent = self.rfile.read(int(self.headers.get('Content-Length') or 0))
        if self.path != '/Users/AuthenticateByName':
            return self.answer(404, {})
        who = json.loads(sent)
        if (who.get('Username'), who.get('Pw')) != ('kaito', 'pass word'):
            return self.answer(401, {})
        self.answer(200, {'User': {'Id': 'u1', 'Name': 'kaito'}, 'AccessToken': TOKEN, 'ServerId': 'lab'})

    def library(self, path, query):
        """What Jellyfin says, or None for everything else here."""
        # The tour asks for a server that has had enough.
        if os.path.exists('/tmp/lab-signals/off') and not os.path.exists('/tmp/lab-signals/on'):
            return self.answer(503, {}) or True
        parts = [unquote(p) for p in path.strip('/').split('/')]
        if parts[0] == 'modules':
            file = MODULES.get(parts[-1])
            return self.answer(200 if file else 404, file or {}) or True
        if parts[0] not in ('Items', 'Shows', 'Videos'):
            return None
        if TOKEN not in (self.headers.get('Authorization') or ''):
            return self.answer(401, {}) or True
        query = {name.lower(): value for name, value in query.items()}
        if parts == ['Items'] and 'ids' in query:
            one = query['ids'][0]
            tracks = [{'Index': 2, 'Codec': 'h264', 'Type': 'Video'}, subtitle(0, 'deu', 'German'), subtitle(1, 'eng', 'English')]
            return self.answer(200, {'Items': [{'Id': one, 'ProductionYear': 2023, 'MediaSources': [
                {'Id': f'{size}-{one}', 'Name': size, 'MediaStreams': tracks} for size in ('1080p', '720p')]}]}) or True
        if parts == ['Items']:
            wanted = query.get('searchterm', [''])[0].lower()
            return self.answer(200, {'Items': [s for s in SHOWS if wanted in s['Name'].lower()]}) or True
        if parts[0] == 'Shows':
            return self.answer(200, {'Items': EPISODES}) or True
        if parts[-1] == 'PlaybackInfo':
            return self.answer(200, {'MediaSources': [{'Id': 'source-' + parts[1], 'MediaStreams': [
                {'Index': 2, 'Codec': 'h264', 'Type': 'Video'}, subtitle(0, 'deu', 'German'), subtitle(1, 'eng', 'English')]}]}) or True
        if 'Subtitles' in parts:
            return self.answer(200, SUBTITLES.format(parts[1] + (', German' if parts[4] == '0' else ', English')).encode(), 'application/octet-stream') or True
        return None

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        path, _, query = self.path.partition('?')
        if self.library(path, parse_qs(query)):
            return
        if path.startswith('/wild/'):
            name = path[6:]
            if self.headers.get('Referer') != 'http://127.0.0.1:8765/w/' or 'Mozilla' not in (self.headers.get('User-Agent') or ''):
                return self.answer(403, {})
            if name == 'go':
                self.send_response(302)
                self.send_header('Location', '/wild/v.m3u8')
                self.send_header('Content-Length', '0')
                return self.end_headers()
            data = WILD.get({'key': 'key.bin'}.get(name, name))
            kind = 'image/jpeg' if name.endswith('.jpg') else 'application/vnd.apple.mpegurl' if name.endswith('.m3u8') else 'application/octet-stream'
            return self.answer(200 if data else 404, data or {}, kind)
        if path == '/watch':
            return self.page('A page to watch it on')
        if not path.endswith('.mp4') and not path.startswith('/Videos/'):
            self.send_response(404)
            self.send_header('Content-Length', '0')
            return self.end_headers()
        size = len(VIDEO)
        first, last, code = 0, size - 1, 200
        asked = re.match(r'bytes=(\d*)-(\d*)', self.headers.get('Range', ''))
        if asked:
            code = 206
            if asked[1]:
                first = int(asked[1])
                last = min(last, int(asked[2])) if asked[2] else last
            else:
                first = max(0, size - int(asked[2]))
        self.send_response(code)
        self.send_header('Content-Type', 'video/mp4')
        self.send_header('Accept-Ranges', 'bytes')
        self.send_header('Content-Length', str(last - first + 1))
        if code == 206:
            self.send_header('Content-Range', f'bytes {first}-{last}/{size}')
        self.end_headers()
        if self.command == 'HEAD':
            return
        began, at = time.time(), first
        try:
            while at <= last:
                self.wfile.write(VIDEO[at:min(at + 65536, last + 1)])
                at += 65536
        except (BrokenPipeError, ConnectionResetError):
            pass
        if time.time() - began > 1:
            LINES.put(f"    {min(at, last + 1) - first} bytes took {time.time() - began:.1f} s\n")


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        LINES.put(f"    {client_address[1]} left: {sys.exc_info()[1]}\n")


threading.Thread(target=write_lines, daemon=True).start()
Server(('127.0.0.1', 8765), Site).serve_forever()
