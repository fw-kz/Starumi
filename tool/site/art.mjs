// The pictures on the website and in the README. The shows are made up, and
// everything is drawn here, so that nobody else's covers are needed.

let ids = 0;
const uid = () => `g${++ids}`;
const grad = (stops, x1 = 0, y1 = 0, x2 = 0, y2 = 1) => {
  const id = uid();
  const list = stops.map(([o, c]) => `<stop offset="${o}" stop-color="${c}"/>`).join('');
  return [`<linearGradient id="${id}" x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}">${list}</linearGradient>`, `url(#${id})`];
};
const glow = (colour, inner = 0.9) => {
  const id = uid();
  return [`<radialGradient id="${id}"><stop offset="0" stop-color="${colour}" stop-opacity="${inner}"/><stop offset=".45" stop-color="${colour}" stop-opacity="${inner * 0.28}"/><stop offset="1" stop-color="${colour}" stop-opacity="0"/></radialGradient>`, `url(#${id})`];
};
const random = (seed) => () => ((seed = (seed * 16807) % 2147483647) - 1) / 2147483646;
export const svg = (w, h, body, extra = '') => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" ${extra}>${body}</svg>`;

const stars = (w, h, count, seed, colour = '#fff') => {
  const r = random(seed);
  return Array.from({ length: count }, () => {
    const s = r();
    return `<circle cx="${(r() * w).toFixed(1)}" cy="${(r() ** 1.4 * h).toFixed(1)}" r="${(0.7 + s ** 4 * 2.6).toFixed(2)}" fill="${colour}" opacity="${(0.25 + r() * 0.7).toFixed(2)}"/>`;
  }).join('');
};

// A folded paper star, light on one side of each fold.
export const paperStar = (x, y, r, turn = 0, light = '#ffe9b0', dark = '#f2a65a', line = '') => {
  const p = (i, k) => {
    const a = ((i * 36 - 90 + turn) * Math.PI) / 180;
    return [(x + Math.cos(a) * r * k).toFixed(1), (y + Math.sin(a) * r * k).toFixed(1)];
  };
  let out = '';
  for (let i = 0; i < 5; i++) {
    const tip = p(i * 2, 1), a = p(i * 2 - 1, 0.5), b = p(i * 2 + 1, 0.5);
    out += `<path d="M${x} ${y}L${a}L${tip}Z" fill="${dark}"/><path d="M${x} ${y}L${tip}L${b}Z" fill="${light}"/>`;
  }
  const edge = Array.from({ length: 10 }, (_, i) => p(i, i % 2 ? 0.5 : 1)).join('L');
  return out + (line ? `<path d="M${edge}Z" fill="none" stroke="${line}" stroke-width="${r * 0.07}" stroke-linejoin="round"/>` : '');
};

const wave = (w, y, amp, len, seed) => {
  const r = random(seed);
  let d = `M0 ${y}`;
  for (let x = 0; x < w; x += len) d += `q${len / 4} ${-amp * (0.6 + r() * 0.7)} ${len / 2} 0t${len / 2} 0`;
  return d;
};

// The night sea that the name speaks of: stars above, their light below.
export const sea = (w, h, { horizon = 0.62, moon = [0.74, 0.3, 0.085], top = '#06151f', mid = '#0f4653', low = '#ff9a6e', water = '#0b3944', deep = '#04121a', count = 150, seed = 7 } = {}) => {
  const hy = h * horizon, [mx, my, mr] = [moon[0] * w, moon[1] * h, moon[2] * h];
  const [d1, sky] = grad([[0, top], [0.55, mid], [0.86, '#4f8f8c'], [1, low]]);
  const [d2, sheet] = grad([[0, '#4c8482'], [0.12, water], [1, deep]]);
  const [d3, halo] = glow('#fff0cf', 0.75);
  const r = random(seed + 3);
  let track = '';
  for (let i = 0; i < 26; i++) {
    const t = i / 26, y = hy + 6 + t ** 1.5 * (h - hy);
    const half = mr * (0.28 + t * 1.5) * (0.5 + r() * 0.7);
    track += `<path d="M${mx - half} ${y}q${half} ${-3 - t * 5} ${half * 2} 0q${-half} ${3 + t * 5} ${-half * 2} 0" fill="#ffe9bd" opacity="${(0.75 - t * 0.55).toFixed(2)}"/>`;
  }
  let ripples = '';
  for (let i = 0; i < 9; i++) {
    const y = hy + (i + 0.6) ** 1.6 * (h - hy) / 34;
    ripples += `<path d="${wave(w, y, 2 + i, 90 + i * 26, seed + i)}" fill="none" stroke="#7fc0bb" stroke-width="${1 + i * 0.25}" opacity="${0.34 - i * 0.03}"/>`;
  }
  return `<defs>${d1}${d2}${d3}</defs><rect width="${w}" height="${h}" fill="${sky}"/>${stars(w, hy * 0.85, count, seed)}
  <circle cx="${mx}" cy="${my}" r="${mr * 3.4}" fill="${halo}"/><circle cx="${mx}" cy="${my}" r="${mr}" fill="#fff4dc"/>
  <circle cx="${mx - mr * 0.3}" cy="${my - mr * 0.2}" r="${mr * 0.2}" fill="#f1dfba"/><circle cx="${mx + mr * 0.32}" cy="${my + mr * 0.3}" r="${mr * 0.13}" fill="#f1dfba"/>
  <rect y="${hy}" width="${w}" height="${h - hy}" fill="${sheet}"/>${ripples}${track}`;
};

const cloud = (x, y, s, colour, o = 1) =>
  `<path transform="translate(${x} ${y}) scale(${s})" opacity="${o}" fill="${colour}" d="M0 40c6-20 34-24 44-8 10-30 62-34 74 0 22-10 44 4 42 20 26-4 40 14 34 28H-20c-10-20 4-40 20-40Z"/>`;

const island = (x, y, s, colour) =>
  `<g transform="translate(${x} ${y}) scale(${s})"><path d="M0 0c30-34 70-30 92-52 24-26 66-22 88 6 26 4 46 30 84 46Z" fill="${colour}"/>${[[70, -12], [96, -18], [118, -10], [140, -22], [166, -12], [190, -8]].map(([a, b]) => `<rect x="${a}" y="${b}" width="5" height="6" fill="#ffd98f"/>`).join('')}</g>`;

// Nagi, who folds the stars. 400 wide, standing on y = 560.
export const nagi = (x, y, s) => `<g transform="translate(${x} ${y}) scale(${s})" stroke="#1c1426" stroke-width="5" stroke-linejoin="round" stroke-linecap="round">
  <path d="M92 214c-26 60-40 112-70 150 40 0 60-14 74-30-4 26-12 44-22 60 36-6 64-30 78-62Z" fill="#23536b"/>
  <path d="M308 206c30 50 66 84 112 96-30 14-62 10-84-2 12 22 34 38 58 48-44 6-88-12-112-46Z" fill="#23536b"/>
  <path d="M112 372c-34 40-52 120-56 200v260h290v-260c-4-84-24-160-58-200-50 26-126 26-176 0Z" fill="#fbf3e6"/>
  <path d="M112 372c-34 40-52 120-56 200v260h62v-260c0-70 10-130 30-186Z" fill="#dccfd2" stroke="none"/>
  <path d="M112 372c-34 40-52 120-56 200v260h290v-260c-4-84-24-160-58-200" fill="none"/>
  <path d="M124 366c40 56 114 56 154 0l28 22c-26 44-66 70-105 74-39-4-79-30-105-74Z" fill="#23536b"/>
  <path d="M106 388c30 34 62 52 95 56 33-4 65-22 95-56" fill="none" stroke="#fbf3e6" stroke-width="4"/>
  <path d="M172 330h58v46c-14 20-44 20-58 0Z" fill="#f6c9b2"/><path d="M172 340c20 18 40 18 58 0v20c-20 14-40 12-58 0Z" fill="#dd9c8c" stroke="none"/>
  <path d="M104 196c-6 84 40 156 97 156s103-72 97-156c-10-70-184-70-194 0Z" fill="#ffe0cc"/>
  <path d="M110 232c0-20 6-34 14-46 20 22 60 34 96 30 24-2 50-12 66-28 8 14 10 28 8 48 4-16 6-28 4-44-10-60-182-60-194 0-2 14 0 26 6 40Z" fill="#eab3a2" stroke="none"/>
  <path d="M201 44c-84-4-134 58-124 146 2 26 8 52 20 74 4-26 10-48 26-66 4 14 12 24 24 32-2-16 2-30 10-42 12 16 30 26 52 30-6-10-8-20-6-30 18 18 42 26 66 24 8 14 18 34 22 54 14-22 24-50 26-76 10-88-34-142-116-146Z" fill="#2f7f8f"/>
  <path d="M201 44c-84-4-134 58-124 146 2 26 8 52 20 74 4-26 10-48 26-66-8-60 14-110 78-154Z" fill="#256878" stroke="none"/>
  <path d="M132 98c30-28 86-36 124-14-34-8-88-4-124 14Z" fill="#8fd6d2" stroke="none"/>
  <path d="M201 44c-84-4-134 58-124 146 2 26 8 52 20 74 4-26 10-48 26-66 4 14 12 24 24 32-2-16 2-30 10-42 12 16 30 26 52 30-6-10-8-20-6-30 18 18 42 26 66 24 8 14 18 34 22 54 14-22 24-50 26-76 10-88-34-142-116-146Z" fill="none"/>
  <path d="M196 46c-6-22 8-36 26-34-8 8-8 20-4 32" fill="#2f7f8f"/>
  ${[[150, 1], [250, -1]].map(([cx, m]) => `<g transform="translate(${cx} 262) scale(${m} 1)">
    <ellipse cx="0" cy="2" rx="23" ry="30" fill="#fff" stroke="none"/><ellipse cx="2" cy="3" rx="18" ry="27" fill="#7a3b1f" stroke="none"/>
    <path d="M-16 8c4 30 32 30 36 0-8 8-26 8-36 0Z" fill="#f0a04b" stroke="none"/><ellipse cx="2" cy="1" rx="7" ry="12" fill="#1c1426" stroke="none"/>
    <circle cx="${m * -5}" cy="-10" r="7" fill="#fff" stroke="none"/><circle cx="${m * 7}" cy="15" r="3.6" fill="#fff" stroke="none"/>
    <path d="M-27-10c8-24 40-26 52-6" fill="none" stroke-width="7"/><path d="M-27-10l-8-6" stroke-width="5"/><path d="M-12 33c8 4 18 4 26 0" fill="none" stroke-width="3"/>
    <path d="M-16-42c10-7 24-8 34-3" fill="none" stroke-width="4"/></g>`).join('')}
  <ellipse cx="140" cy="306" rx="17" ry="8" fill="#ff9c8f" opacity=".65" stroke="none"/><ellipse cx="262" cy="306" rx="17" ry="8" fill="#ff9c8f" opacity=".65" stroke="none"/>
  <path d="M199 292l-4 8" stroke-width="3.5"/><path d="M184 317c10 11 26 11 36 0-6 18-30 18-36 0Z" fill="#c4495a" stroke-width="3.5"/>
  <path d="M116 560c10-40 32-70 62-84l18 26c-22 14-34 34-38 58Z" fill="#fbf3e6"/><path d="M290 560c-10-40-32-70-62-84l-18 26c22 14 34 34 38 58Z" fill="#fbf3e6"/>
  <path d="M172 478c10-14 26-12 32 4 6-16 22-18 32-4 2 14-10 26-32 28-22-2-34-14-32-28Z" fill="#ffe0cc"/>
</g>`;

// The scene that plays in the player.
export const scene = (w = 1600, h = 900) => {
  const k = h / 900;
  const [d, lamp] = glow('#ffcf7d', 0.85);
  const lights = [[1180, 190, 30, 12], [1330, 420, 40, -14], [250, 210, 34, 20], [120, 470, 26, -8], [430, 90, 20, 30], [1010, 90, 18, 4], [1500, 170, 22, 24], [330, 560, 22, 40], [1470, 640, 30, 10]];
  return svg(w, h, `<g transform="scale(${w / 1600} ${k})">${sea(1600, 900, { horizon: 0.66, moon: [0.2, 0.3, 0.1], count: 200 })}<defs>${d}</defs>
  ${cloud(1010, 430, 1.7, '#e99a83', 0.55)}${cloud(1240, 470, 1.2, '#f7bd98', 0.6)}${cloud(420, 480, 1.1, '#e99a83', 0.45)}${island(1110, 598, 1.5, '#123540')}${island(560, 597, 0.8, '#1a4a55')}
  ${lights.map(([x, y, r, t]) => `<circle cx="${x}" cy="${y}" r="${r * 4}" fill="${lamp}"/>${paperStar(x, y, r, t)}`).join('')}
  <circle cx="808" cy="708" r="300" fill="${lamp}" opacity=".6"/>${nagi(566, 236, 1.24)}<circle cx="816" cy="776" r="160" fill="${lamp}" opacity=".9"/>${paperStar(816, 776, 70, 6, '#fff2c9', '#ffb765', '#1c1426')}
</g>`, 'preserveAspectRatio="xMidYMid slice"');
};

// The wide picture of the same show. Its name goes at the left.
export const wide = (w = 2000, h = 900) => {
  const [d, lamp] = glow('#ffcf7d', 0.85);
  const lights = [[1000, 150, 26, 12], [1700, 130, 34, -10], [1880, 420, 28, 20], [820, 420, 22, 30], [1560, 60, 18, 4], [420, 110, 20, 24], [180, 330, 24, -6], [640, 60, 14, 10], [1030, 610, 22, 0]];
  return svg(w, h, `${sea(2000, 900, { horizon: 0.66, moon: [0.38, 0.24, 0.05], count: 260 })}<defs>${d}</defs>
  ${cloud(1590, 440, 1.6, '#e99a83', 0.5)}${cloud(700, 480, 1.1, '#e99a83', 0.4)}${island(1720, 598, 1.4, '#123540')}
  ${lights.map(([x, y, r, t]) => `<circle cx="${x}" cy="${y}" r="${r * 4}" fill="${lamp}"/>${paperStar(x, y, r, t)}`).join('')}
  <circle cx="1330" cy="650" r="300" fill="${lamp}" opacity=".6"/>${nagi(1090, 150, 1.22)}<circle cx="1337" cy="690" r="150" fill="${lamp}" opacity=".9"/>${paperStar(1337, 684, 66, 6, '#fff2c9', '#ffb765', '#1c1426')}`, 'preserveAspectRatio="xMidYMid slice"');
};

const poster = (body) => svg(300, 450, body, 'preserveAspectRatio="xMidYMid slice"');

export const posters = {
  // For the large pages, where the title covers the lower half.
  key: () => {
    const [d, lamp] = glow('#ffcf7d', 0.8);
    return poster(`${sea(300, 450, { horizon: 0.6, moon: [0.17, 0.2, 0.045], count: 80 })}<defs>${d}</defs>
    ${[[246, 70, 13, 10], [44, 176, 11, 20], [268, 168, 10, -8], [104, 44, 7, 0], [30, 262, 8, 14], [272, 262, 8, 30]].map(([x, y, r, t]) => `<circle cx="${x}" cy="${y}" r="${r * 4}" fill="${lamp}"/>${paperStar(x, y, r, t)}`).join('')}
    ${nagi(52, 28, 0.5)}<circle cx="153" cy="250" r="80" fill="${lamp}"/>${paperStar(153, 246, 27, 6, '#fff2c9', '#ffb765', '#1c1426')}`);
  },
  stars: () => {
    const [d, lamp] = glow('#ffcf7d', 0.8);
    return poster(`${sea(300, 450, { horizon: 0.72, moon: [0.24, 0.17, 0.05], count: 70 })}<defs>${d}</defs>
    ${[[230, 90, 14, 10], [60, 190, 11, 20], [264, 200, 10, -8], [120, 60, 8, 0], [36, 290, 9, 14]].map(([x, y, r, t]) => `<circle cx="${x}" cy="${y}" r="${r * 4}" fill="${lamp}"/>${paperStar(x, y, r, t)}`).join('')}
    ${nagi(28, 112, 0.62)}<circle cx="153" cy="384" r="84" fill="${lamp}"/>${paperStar(153, 382, 34, 6, '#fff2c9', '#ffb765', '#1c1426')}`);
  },
  lighthouse: () => {
    const [d, s] = grad([[0, '#2b2f63'], [0.6, '#c0617b'], [1, '#ffc27a']]);
    const [d2, b] = grad([[0, '#fff3c4'], [1, '#fff3c400']], 0, 0, 1, 0);
    return poster(`<defs>${d}${d2}</defs><rect width="300" height="450" fill="${s}"/>${stars(300, 200, 40, 5)}<path d="M176 128L320 60v150Z" fill="${b}" opacity=".85"/><path d="M144 128L-20 90v90Z" fill="#fff3c4" opacity=".25"/>
    ${cloud(-10, 250, 0.7, '#f08f86', 0.8)}${cloud(180, 280, 0.8, '#ffb48c', 0.8)}<path d="M0 372q75-22 150 0t150 0v78H0Z" fill="#3b2a5c"/><path d="M70 392c10-44 40-62 88-64 50 2 76 24 88 64Z" fill="#241a40"/>
    <path d="M134 330l10-176h32l10 176Z" fill="#fff"/><path d="M160 154h16l10 176h-26Z" fill="#d9c9d8"/><path d="M142 190h36l2 34h-40Zm-4 70h44l2 34h-48Z" fill="#e2495b"/><path d="M160 190h18l2 34h-20Zm0 70h22l2 34h-24Z" fill="#b8324f"/>
    <rect x="138" y="146" width="44" height="9" rx="2" fill="#241a40"/><rect x="146" y="116" width="28" height="30" fill="#fff6cf"/><path d="M140 118l20-24 20 24Z" fill="#e2495b"/><path d="M160 94l20 24h-20Z" fill="#b8324f"/><path d="M0 410q75-18 150 0t150 0v40H0Z" fill="#1b1433"/>`);
  },
  fox: () => {
    const [d, s] = grad([[0, '#ffd9a0'], [1, '#f47b4b']]);
    return poster(`<defs>${d}</defs><rect width="300" height="450" fill="${s}"/><circle cx="150" cy="150" r="88" fill="#fff1cf"/><path d="M0 250c60-60 120-50 160-20s90 10 140-30v250H0Z" fill="#d9502f"/><path d="M0 320c70-40 130-30 180 0s80 10 120-10v140H0Z" fill="#9e2f2b"/>
    <g transform="translate(0 40)"><path d="M224 372c60-6 70-90 30-116 6 30-14 52-46 56Z" fill="#fff4e4"/><path d="M212 374c44 0 62-40 48-86-4 26-24 40-54 42Z" fill="#f28a3c"/><path d="M92 384c-6-70 20-120 60-120s74 50 68 120Z" fill="#f28a3c"/><path d="M152 264c40 0 74 50 68 120h-40c6-50-4-90-28-120Z" fill="#cf6428"/><path d="M128 384c-4-40 6-70 24-84 18 14 28 44 24 84Z" fill="#fff4e4"/>
    <path d="M84 150l12 62c-16 40 20 78 56 78s72-38 56-78l12-62-42 34h-52Z" fill="#f28a3c"/><path d="M220 150l-12 62c10 26-4 52-24 66 10-30 6-62-6-94Z" fill="#cf6428"/><path d="M96 168l8 34 18-16Zm112 0l-8 34-18-16Z" fill="#4a1d22"/><path d="M98 222c14 10 38 12 54 34 16-22 40-24 54-34 4 40-26 68-54 68s-58-28-54-68Z" fill="#fff4e4"/>
    <path d="M116 224c6 8 14 8 20 0m32 0c6 8 14 8 20 0" fill="none" stroke="#4a1d22" stroke-width="5" stroke-linecap="round"/><path d="M144 256h16l-8 9Z" fill="#4a1d22"/></g>
    ${[[40, 70, 20], [250, 60, -30], [270, 180, 50], [24, 200, -10], [200, 30, 80], [100, 40, 10], [60, 300, 40], [280, 300, 0]].map(([x, y, t]) => `<path transform="translate(${x} ${y}) rotate(${t})" d="M0-12l4 8 8-4-2 9 8 3-8 4 1 8-9-4-1 8-3-8-8 4 2-9-9-2 8-5-4-8 8 3Z" fill="#c23a2b"/>`).join('')}`);
  },
  bakery: () => {
    const [d, s] = grad([[0, '#14233f'], [1, '#3c4f7c']]);
    const [d2, w] = glow('#ffcf7d', 0.9);
    return poster(`<defs>${d}${d2}</defs><rect width="300" height="450" fill="${s}"/>${stars(300, 120, 30, 9)}<path d="M0 90h60V40h50v60h90V60h60v40h40v350H0Z" fill="#101a31"/>${[[74, 58], [90, 76], [214, 78], [234, 78], [20, 110], [276, 120]].map(([x, y]) => `<rect x="${x}" y="${y}" width="9" height="12" fill="#ffd98f"/>`).join('')}
    <circle cx="150" cy="280" r="220" fill="${w}"/><rect x="36" y="150" width="228" height="236" fill="#7a3f35"/><rect x="36" y="150" width="40" height="236" fill="#5f2f2c"/><rect x="60" y="222" width="122" height="104" fill="#ffe3a3"/><rect x="196" y="222" width="48" height="164" fill="#3a2230"/><rect x="204" y="232" width="32" height="70" fill="#ffd98f"/>
    ${[0, 1, 2, 3, 4, 5].map((i) => `<path d="M${36 + i * 38} 170h38v26a19 15 0 0 1-38 0Z" fill="${i % 2 ? '#fff4e4' : '#e25c4a'}"/>`).join('')}<path d="M60 278h122v6H60Z" fill="#a5623c"/>
    ${[[80, 270], [112, 268], [146, 270], [78, 318], [114, 316], [152, 318]].map(([x, y]) => `<path d="M${x - 16} ${y + 8}c-2-20 36-20 34 0Z" fill="#d98a3f"/><path d="M${x - 8} ${y - 3}l5 7m5-9l5 7m4-6l4 6" stroke="#fff0cf" stroke-width="2.4"/>`).join('')}
    <path d="M0 386h300v64H0Z" fill="#1b2644"/><path d="M60 386h122l30 64H30Z" fill="#ffcf7d" opacity=".28"/><path d="M212 372c0-18 26-18 26 0v14h-26Z" fill="#14101c"/><path d="M212 366l3-12 8 7h4l8-7 3 12Z" fill="#14101c"/><circle cx="220" cy="369" r="2" fill="#ffd98f"/><circle cx="230" cy="369" r="2" fill="#ffd98f"/>`);
  },
  orbit: () => {
    const [d, s] = grad([[0, '#0b0b12'], [1, '#1f3140']]);
    const [d2, p] = grad([[0, '#ffcf9b'], [0.5, '#e56b57'], [1, '#6a2a4c']], 0, 0, 1, 1);
    return poster(`<defs>${d}${d2}</defs><rect width="300" height="450" fill="${s}"/>${stars(300, 460, 120, 21)}<g transform="rotate(-20 178 160)"><path d="M20 160a158 34 0 0 1 316 0" fill="none" stroke="#e8c9a4" stroke-width="13"/><circle cx="178" cy="160" r="98" fill="${p}"/><path d="M88 122c60 20 130 16 178-6l8 26c-60 20-130 24-192 4Zm-4 60c60 22 130 20 186 0l-10 24c-50 16-114 16-164-2Z" fill="#ffe0b8" opacity=".35"/><path d="M20 160a158 34 0 0 0 316 0" fill="none" stroke="#fbe3c0" stroke-width="13"/><path d="M34 172a158 34 0 0 0 290 0" fill="none" stroke="#b98a78" stroke-width="4"/></g>
    <path d="M0 400c60-30 110-34 160-20s90 6 140-14v84H0Z" fill="#0d1820"/><g transform="translate(66 262)"><rect x="-4" y="62" width="70" height="60" rx="14" fill="#8fa3ad"/><path d="M6 130c-6-60 10-76 28-76s34 16 28 76Z" fill="#f2f5f4"/><path d="M34 54c18 0 34 16 28 76H42c4-30 2-56-8-76Z" fill="#c4ced2"/><circle cx="34" cy="34" r="32" fill="#f2f5f4"/><path d="M34 2a32 32 0 0 1 0 64c14-18 14-46 0-64Z" fill="#c4ced2"/><rect x="12" y="16" width="44" height="34" rx="17" fill="#12222c"/><path d="M20 26c4-6 12-7 18-6" stroke="#8fd6d2" stroke-width="4" fill="none" stroke-linecap="round"/><path d="M12 130h18v22H12Zm26 0h18v22H38Z" fill="#dfe6e6"/></g>`);
  },
  moss: () => {
    const [d, s] = grad([[0, '#d8ecc0'], [1, '#4c8a5c']]);
    return poster(`<defs>${d}</defs><rect width="300" height="450" fill="${s}"/><path d="M20 0h26v450H20Zm60 0h16v450H80Zm150 0h30v450h-30Zm-30 0h12v450h-12Z" fill="#6aa676" opacity=".6"/><path d="M120 0l-80 450h200L180 0Z" fill="#f4ffd9" opacity=".35"/>
    <path d="M40 450c0-90 40-130 110-130s110 40 110 130Z" fill="#8a9a9c"/><path d="M150 320c70 0 110 40 110 130h-70c4-60-8-104-40-130Z" fill="#5f7074"/><path d="M82 316c-14-120 10-190 68-190s82 70 68 190c-40 26-96 26-136 0Z" fill="#aab9ba"/><path d="M150 126c58 0 82 70 68 190-14 10-30 15-46 18 14-70 8-150-22-208Z" fill="#768a8d"/>
    <path d="M94 222h112v22c-30 14-82 14-112 0Z" fill="#17211f"/><circle cx="126" cy="235" r="6" fill="#eaffb0"/><circle cx="174" cy="235" r="6" fill="#eaffb0"/><path d="M146 244h8v80h-8Z" fill="#5f7074"/>${[116, 128, 172, 184].map((x) => `<circle cx="${x}" cy="${282}" r="4" fill="#33443f"/><circle cx="${x}" cy="${298}" r="4" fill="#33443f"/>`).join('')}
    <path d="M84 190c4-50 30-76 66-76 30 0 52 16 62 44-14 4-22-6-32-4-4 16-18 12-24 4-10 18-24 10-30 8-2 18-20 14-24 14-4 14-14 14-18 10Z" fill="#4f9a4a"/><path d="M84 190c4-50 30-76 66-76-30 14-46 34-50 66-4 14-12 14-16 10Z" fill="#3a7a3c"/><path d="M40 420c14-50 44-70 70-74-4 20 10 26 22 20-6 20 8 28 20 22-14 36-60 50-112 32Z" fill="#4f9a4a"/>
    <path d="M150 116c0-26 4-40 14-50" stroke="#2f6b35" stroke-width="4" fill="none"/><path d="M164 66c-2-18 10-28 26-28 0 18-10 28-26 28Zm-8 22c-16 0-24-8-26-22 16 0 24 8 26 22Z" fill="#6cc04e"/>`);
  },
  rain: () => {
    const [d, s] = grad([[0, '#20303f'], [1, '#6f97a6']]);
    const r = random(33);
    return poster(`<defs>${d}</defs><rect width="300" height="450" fill="${s}"/><path d="M0 170h40v-50h46v80h30v-40h50v30h60v-70h40v60h34v270H0Z" fill="#31495a"/><path d="M0 330l300-60v180H0Z" fill="#1a2733"/>
    <path d="M-20 300L190 196c14-6 30-4 44 6l52 44c10 8 12 20 8 32l-14 42L-20 420Z" fill="#f4c542"/><path d="M236 204l50 42c10 8 12 20 8 32l-14 42-64 26c14-50 18-96 20-142Z" fill="#d99a24"/><path d="M-20 392L280 320l-6 20L-20 440Z" fill="#c4452f"/>
    ${[[0, 300], [44, 279], [88, 258], [132, 237]].map(([x, y]) => `<path d="M${x} ${y + 10}l34-16v40l-34 14Z" fill="#fff6d8"/><path d="M${x + 12} ${y + 40}c0-22 14-24 14-4v2Z" fill="#6d5a4a"/>`).join('')}<path d="M186 226l40-12-4 74-38 14Z" fill="#cfe6ea"/><path d="M240 218l40 32-10 34-34-6Z" fill="#b9d5da"/><circle cx="268" cy="306" r="8" fill="#fff6d8"/>
    <path d="M160 0l-30 200M230 0l20 200" stroke="#14202b" stroke-width="3"/>${Array.from({ length: 70 }, () => { const x = r() * 330, y = r() * 450, l = 14 + r() * 18; return `<path d="M${x.toFixed(0)} ${y.toFixed(0)}l${(-l * 0.3).toFixed(0)} ${l.toFixed(0)}" stroke="#d9f0f4" stroke-width="1.6" opacity="${(0.25 + r() * 0.4).toFixed(2)}"/>`; }).join('')}`);
  },
};
export { glow };
