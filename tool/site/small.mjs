// Makes the pictures of the website quick to show: a smaller copy of each for
// screens that need no more, small ones of the looks for the row of buttons,
// and a blurred stand-in inside the page for as long as a picture is on its way.
//
//   node tool/site/small.mjs        (build.mjs ends with it, too)
import { createRequire } from 'node:module';
import { readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const site = join(here, '../../docs/site');
const sharp = createRequire(join(process.env.SITE_MODULES ?? join(process.cwd(), 'node_modules'), 'x.js'))('sharp');

for (const file of readdirSync(site)) {
  if (/^look-[a-z]+\.webp$/.test(file)) {
    await sharp(join(site, file)).resize(192, 144, { fit: 'cover' }).webp({ quality: 78 }).toFile(join(site, file.replace('.webp', '-small.webp')));
  }
}
const index = join(site, '../index.html');
let page = readFileSync(index, 'utf8');
const found = new Set([...page.matchAll(/<img (?:style="[^"]*" )?src="site\/(app-[a-z-]+?)\.webp"/g)].map((m) => m[1]));
for (const name of found) {
  const picture = sharp(join(site, `${name}.webp`));
  const { width, height } = await picture.metadata();
  const small = width < height ? 480 : name.startsWith('app-win') ? 1200 : 1080;
  await picture.clone().resize(small).webp({ quality: 84, smartSubsample: true }).toFile(join(site, `${name}-${small}.webp`));
  const soft = await picture.clone().resize(width < height ? 9 : 20).webp({ quality: 40 }).toBuffer();
  page = page.replaceAll(new RegExp(`<img (?:style="[^"]*" )?src="site/${name}\\.webp"(?: srcset="[^"]*")?`, 'g'),
    `<img style="background-image:url(data:image/webp;base64,${soft.toString('base64')})" src="site/${name}.webp" srcset="site/${name}-${small}.webp ${small}w, site/${name}.webp ${width}w"`);
}
writeFileSync(index, page);
