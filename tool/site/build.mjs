// Draws the pictures of the website into docs/site.
//
//   npm i playwright lucide-static @fontsource/zen-maru-gothic @fontsource/righteous @fontsource/berkshire-swash sharp
//   node tool/site/build.mjs
//
// The pictures in docs/site/look-*.webp and upscale-*.webp aren't drawn here.
// They went through the app's own shaders, see STARUMI.md.
import { createRequire } from 'node:module';
import { mkdirSync, writeFileSync, readFileSync, copyFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { posters, scene, wide, sea, svg, paperStar, glow } from './art.mjs';
import { makeScreens } from './screens.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const out = join(here, '../../docs/site');
const modules = process.env.SITE_MODULES ?? join(process.cwd(), 'node_modules');
const require = createRequire(join(modules, 'x.js'));
const { chromium } = require('playwright');
const sharp = require('sharp');
mkdirSync(out, { recursive: true });
const font = join(modules, '@fontsource/zen-maru-gothic/files/zen-maru-gothic-latin-900-normal.woff2');
copyFileSync(font, join(out, 'zen-maru-gothic-900.woff2'));
for (const name of ['righteous', 'berkshire-swash']) copyFileSync(join(modules, `@fontsource/${name}/files/${name}-latin-400-normal.woff2`), join(out, `${name}.woff2`));

const browser = await chromium.launch();
const page = await browser.newPage();
const face = `@font-face{font-family:'Zen Maru Gothic';font-weight:900;src:url(zen-maru-gothic-900.woff2)}@font-face{font-family:Righteous;src:url(righteous.woff2)}@font-face{font-family:'Berkshire Swash';src:url(berkshire-swash.woff2)}`;
const file = join(out, '.draw.html');
const draw = async (name, html, w, h, scale = 2, quality = 86) => {
  // From a file, so that it finds the pictures beside it.
  writeFileSync(file, `<!doctype html><meta charset=utf-8><style>${face}${readFileSync(join(here, 'screens.css'), 'utf8')}body{background:transparent}</style>${html}`);
  const context = await browser.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: scale });
  const tab = await context.newPage();
  await tab.goto(pathToFileURL(file).href);
  await tab.evaluate(() => document.fonts.ready);
  const png = await tab.screenshot({ omitBackground: true });
  await context.close();
  await sharp(png).webp({ quality, smartSubsample: true }).toFile(join(out, `${name}.webp`));
  return png;
};

await draw('scene', `<div style="width:1600px;height:900px">${scene()}</div>`, 1600, 900, 1, 90);
await draw('wide', `<div style="width:2000px;height:900px">${wide()}</div>`, 2000, 900, 1, 88);
const [shine, lamp] = glow('#ffcf7d', 0.8);
const lights = [[1290, 150, 20, 8], [1890, 470, 30, 12], [2230, 210, 24, -14], [700, 90, 16, 30], [2050, 690, 18, 0], [180, 660, 20, 24]];
await draw('sea', `<div style="width:2400px;height:1300px">${svg(2400, 1300, `${sea(2400, 1300, { horizon: 0.74, moon: [0.62, 0.2, 0.07], count: 330, low: '#f0906a' })}<defs>${shine}</defs>${lights.map(([x, y, r, t]) => `<circle cx="${x}" cy="${y}" r="${r * 4.4}" fill="${lamp}"/>${paperStar(x, y, r, t)}`).join('')}`)}</div>`, 2400, 1300, 1, 82);
for (const [name, make] of Object.entries(posters)) {
  await draw(name, `<div style="width:300px;height:450px">${make()}</div>`, 300, 450, 2, 84);
}
if (process.argv[2] !== 'art') {
  for (const [name, html] of Object.entries(makeScreens(join(modules, 'lucide-static/icons')))) {
    const lying = html.includes('screen wide');
    const [w, h, scale] = name.startsWith('win-') ? [1280, 800, 1.6] : lying ? [874, 402, 2.2] : [402, 874, 2.2];
    await draw(`app-${name}`, html, w, h, scale);
  }
}
if (process.argv[2] !== 'art') {
  // Those in the README are put together from the others.
  const css = `<style>
  .phone{position:relative;border-radius:54px;overflow:hidden;border:5px solid #0b0d0f;box-shadow:0 0 0 2px #6b777a}.phone img{display:block;width:100%}
  .flat{display:flex;gap:26px;padding:4px}.flat .phone{flex:1;border-radius:36px;border-width:4px}
  .window{position:relative;border-radius:16px;overflow:hidden;box-shadow:0 0 0 1.5px #6b777a,0 26px 60px rgba(0,0,0,.55)}.window img{display:block;width:100%}
  .banner{position:relative;width:1600px;height:1040px;overflow:hidden;border-radius:28px;background:url(sea.webp) 20% 40%/2400px auto;color:#fff}
  .banner h1{position:absolute;left:0;right:0;top:64px;text-align:center;font:88px/96px Righteous;letter-spacing:0;color:#8fe3e0;white-space:nowrap}.banner h1 span{font:92px/100px 'Berkshire Swash';color:#fff3dd}
  .banner p{position:absolute;left:0;right:0;top:276px;text-align:center;font:27px/38px Inter;color:#d6e4e2}
  .banner .window{position:absolute;left:170px;top:364px;width:1160px}.banner .phone{position:absolute;left:1170px;top:430px;width:290px;border-radius:46px}
  .both{position:relative}.both>*{position:absolute}
  .tiles{display:grid;grid-template-columns:repeat(4,1fr);gap:14px}.tiles div{position:relative;height:216px;border-radius:18px;overflow:hidden}.tiles img{width:100%;height:100%;object-fit:cover;object-position:50% 70%}.tiles b,.half b{position:absolute;left:12px;bottom:12px;padding:4px 13px;border-radius:15px;background:rgba(4,16,26,.8);color:#fff;font:600 17px/24px Inter}
  .half{position:relative;width:1600px;height:800px;border-radius:24px;overflow:hidden}.half img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;object-position:50% 30%}.half .after{clip-path:inset(0 0 0 50%)}.half i{position:absolute;left:798px;top:0;bottom:0;width:4px;background:#fff}.half b{font-size:24px;line-height:34px;border-radius:20px}.half b+b{left:auto;right:12px}
  </style>`;
  const phone = (name, cls = '') => `<div class="phone ${cls}"><img src="app-${name}.webp"></div>`;
  const window = (name, style = '') => `<div class="window" style="${style}"><img src="app-win-${name}.webp"></div>`;
  await draw('banner', `${css}<div class="banner"><h1>Your anime,<br><span>beautifully played</span></h1><p>Browse, keep track, and play your own videos with live upscaling, on iPhone and Windows.</p>${window('discover')}${phone('show')}</div>`, 1600, 1040, 1, 88);
  await draw('readme-windows', `${css}<div class="both">${window('show', 'left:560px;top:20px;width:1010px')}${window('discover', 'left:30px;top:200px;width:1010px')}</div>`, 1600, 890, 1, 88);
  await draw('readme-phones', `${css}<div class="flat">${['discover', 'show', 'below', 'library'].map((n) => phone(n)).join('')}</div>`, 1600, 832, 1, 88);
  await draw('readme-player', `${css}<div class="both">${window('player', 'left:330px;top:20px;width:1240px')}<div class="phone" style="left:30px;top:548px;width:660px;border-radius:38px"><img src="app-player.webp"></div></div>`, 1600, 890, 1, 88);
  await draw('readme-upscaling', `${css}<div class="half"><img src="upscale-before.webp"><img class="after" src="upscale-after.webp"><i></i><b>480p video</b><b>Quality</b></div>`, 1600, 800, 1, 88);
  await draw('readme-looks', `${css}<div class="tiles">${[['original', 'Original'], ['vivid', 'Vivid'], ['sunset', 'Sunset'], ['dark', 'Dark'], ['neon', 'Neon'], ['pastel', 'Pastel'], ['retro', 'Retro'], ['noir', 'Black and white']].map(([k, n]) => `<div><img src="look-${k}.webp"><b>${n}</b></div>`).join('')}</div>`, 1600, 446, 1, 86);
}
if (process.argv[2] !== 'art') {
  // For altstore.json. AltStore may not know webp, so these are JPEG and PNG.
  for (const name of ['discover', 'show', 'below', 'library', 'player']) {
    await sharp(join(out, `app-${name}.webp`)).flatten({ background: '#000' }).jpeg({ quality: 88 }).toFile(join(out, `store-${name}.jpg`));
  }
  await sharp(join(here, '../../ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png')).resize(512).png().toFile(join(out, 'store-icon.png'));
  await sharp(join(out, 'sea.webp')).resize(1200, 800, { fit: 'cover', position: 'right' }).jpeg({ quality: 86 }).toFile(join(out, 'store-header.jpg'));
  // GitHub shows no buttons in a README, only pictures that are links.
  for (const [name, text, look] of [['altstore', 'Add to AltStore', 'background:#ffd08a;color:#1d1206'], ['sidestore', 'Add to SideStore', 'background:#0e3a44;color:#fff'], ['windows', 'Get it for Windows', 'background:#0e3a44;color:#fff']]) {
    await draw(`button-${name}`, `<div style="width:200px;height:52px;border-radius:26px;display:grid;place-items:center;font:650 18px/1 Inter,sans-serif;${look}">${text}</div>`, 200, 52, 3, 92);
  }
}
await browser.close();
(await import('node:fs')).rmSync(file);
await import('./small.mjs');
