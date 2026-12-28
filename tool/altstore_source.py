"""Writes docs/altstore.json, the source from which AltStore and SideStore
install Starumi and learn of new versions.

    python3 tool/altstore_source.py Starumi-1.0.1.ipa 2026-12-28 'What is new'

Adds the version in that file, or replaces it, and takes the app's permissions
from it. AltStore refuses to install an app that asks for others than the source
says. The same file has to be in the release named after its version already,
under its own name, because both apps load it from there and compare it.
"""
import hashlib, json, pathlib, plistlib, sys, zipfile

SITE = 'https://fw-kz.github.io/Starumi/'
RELEASES = 'https://github.com/fw-kz/Starumi/releases/download/'
OUT = pathlib.Path(__file__).parent.parent / 'docs/altstore.json'

path, date, news = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
with zipfile.ZipFile(path) as ipa:
    info = plistlib.loads(ipa.read('Payload/Runner.app/Info.plist'))
version = info['CFBundleShortVersionString']
assert path.name == f'Starumi-{version}.ipa', 'The release needs the file under this name'

old = json.loads(OUT.read_text())['apps'][0]['versions'] if OUT.exists() else []
versions = [v for v in old if v['version'] != version] + [{
    'version': version,
    'buildVersion': info['CFBundleVersion'],
    'date': date,
    'localizedDescription': news,
    'downloadURL': f'{RELEASES}{version}/{path.name}',
    'size': path.stat().st_size,
    'sha256': hashlib.sha256(path.read_bytes()).hexdigest(),
    'minOSVersion': info['MinimumOSVersion'],
}]
# The first one counts as the latest.
versions.sort(key=lambda v: [int(n) for n in v['version'].split('.')], reverse=True)

OUT.write_text(json.dumps({
    'name': 'Starumi',
    'identifier': 'app.starumi.source',
    'subtitle': 'Your anime, beautifully played.',
    'description': 'Starumi for iPhone, and each new version of it.',
    'iconURL': SITE + 'site/store-icon.png',
    'headerURL': SITE + 'site/store-header.jpg',
    'website': SITE,
    'sourceURL': SITE + 'altstore.json',
    'tintColor': '#FF5B77',
    'featuredApps': [info['CFBundleIdentifier']],
    'apps': [{
        'name': 'Starumi',
        'bundleIdentifier': info['CFBundleIdentifier'],
        'developerName': 'fw-kz',
        'subtitle': 'Your anime, beautifully played.',
        'localizedDescription': (
            'Browse anime, keep track of what you watch, and play your own videos with live upscaling.\n\n'
            '• Live Anime4K upscaling, made for the exact size of your screen\n'
            '• 19 colour looks, or one of your own\n'
            '• Skips openings and endings\n'
            '• Several sound tracks and subtitles\n'
            '• Watch Together with Syncplay\n'
            '• Show pages in the colours of their cover\n\n'
            'Starumi comes with no videos. Add the ones you have the right to watch: from Files, Photos, a link or your own server.\n\n'
            'Free and open source under the GPL-3.0, and based on Kazumi. The pictures are mock-ups with made-up shows.'),
        'iconURL': SITE + 'site/store-icon.png',
        'tintColor': '#FF5B77',
        'category': 'entertainment',
        'screenshots': [
            {'imageURL': f'{SITE}site/store-{name}.jpg', 'width': w, 'height': h}
            for name, w, h in (('discover', 402, 874), ('show', 402, 874), ('player', 874, 402), ('below', 402, 874), ('library', 402, 874))
        ],
        'versions': versions,
        'appPermissions': {
            # Whoever signs the app gives it the usual ones. It asks for no others.
            'entitlements': [],
            'privacy': {key: text for key, text in sorted(info.items()) if key.endswith('UsageDescription')},
        },
    }],
    'news': [],
}, indent=2, ensure_ascii=False) + '\n')
print(version, 'is in', OUT)
