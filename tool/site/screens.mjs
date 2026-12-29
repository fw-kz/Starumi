// Drawings of the app's pages for the website, with shows that are made up.
// They follow the real pages closely, so change them when those change.
import { readFileSync } from 'node:fs';

/** @param {string} icons a folder with the icons of lucide-static (ISC) */
export const makeScreens = (icons) => {
  const i = (name, size = 22, fill = false) => readFileSync(`${icons}/${name}.svg`, 'utf8')
    .replace(/<!--.*?-->/s, '').replace(/class="[^"]*"/, '')
    .replace(/width="24"/, `width="${size}"`).replace(/height="24"/, `height="${size}"`)
    .replace(/stroke-width="2"/, 'stroke-width="2.1"').replace(/fill="none"/, `fill="${fill ? 'currentColor' : 'none'}"`);
  const img = (name, style = '') => `<img src="${name}.webp" style="${style}">`;
  const status = (dark = false) => `<div class="status" style="color:${dark ? '#000' : '#fff'}"><b>9:41</b><span class="island"></span><span class="right"><svg width="18" height="12" viewBox="0 0 18 12" fill="currentColor"><rect y="8" width="3" height="4" rx="1"/><rect x="5" y="5.5" width="3" height="6.5" rx="1"/><rect x="10" y="3" width="3" height="9" rx="1"/><rect x="15" width="3" height="12" rx="1"/></svg><svg width="26" height="13" viewBox="0 0 26 13" fill="none"><rect x=".5" y=".5" width="22" height="12" rx="3.6" stroke="currentColor" opacity=".45"/><rect x="2" y="2" width="17" height="9" rx="2.3" fill="currentColor"/><path d="M24 4.4v4.2c1.1-.4 1.1-3.8 0-4.2Z" fill="currentColor" opacity=".5"/></svg></span></div>`;
  const tabs = (active) => `<nav class="tabs">${[['Discover', 'tv'], ['Library', 'square-stack'], ['Settings', 'settings'], ['Search', 'search']].map(([n, ic]) => `<span class="${n === active ? 'on' : ''}">${i(ic, 23, false)}<small>${n}</small></span>`).join('')}</nav>`;
  const round = (ic, size = 44, extra = '') => `<span class="round" style="width:${size}px;height:${size}px;${extra}">${i(ic, size * 0.48)}</span>`;
  const card = (name, title, extra = '') => `<div class="card">${img(name)}${extra}<b>${title}</b></div>`;
  const page = (body, { cls = '', style = '' } = {}) => `<div class="screen ${cls}" style="${style}">${body}</div>`;

  const discover = page(`<div class="fade"></div>${status()}
    <div class="bar">${'<svg width="40" height="40" viewBox="96 112 880 880"><circle cx="654" cy="648" r="262" fill="#fff"/><path d="M394.900 217.600C407.210 192.320 431.670 175.170 459.630 172.230 487.590 169.280 515.090 180.950 532.400 203.100L600.600 290.400C610.490 303.050 624.900 311.360 640.800 313.600L750.500 329C778.330 332.920 802.180 350.890 813.610 376.570 825.030 402.250 822.420 432 806.700 455.300L744.800 547.100C735.780 560.430 732.300 576.750 735.100 592.600L754.400 701.600C759.290 729.290 749.560 757.550 728.660 776.360 707.750 795.170 678.630 801.880 651.600 794.100L545.200 763.600C529.750 759.180 513.180 760.940 499 768.500L401.200 820.500C376.370 833.690 346.500 833.160 322.160 819.090 297.820 805.020 282.450 779.400 281.500 751.300L277.600 640.700C277.050 624.620 270.280 609.380 258.700 598.200L179 521.300C158.790 501.770 150.070 473.200 155.930 445.720 161.780 418.230 181.390 395.700 207.800 386.100L311.900 348.200C327 342.700 339.360 331.550 346.400 317.100Z" fill="#8fa9ab" fill-opacity=".72" stroke="#fff" stroke-width="22"/></svg>'}<span class="grow"></span>${i('square-play', 24)}${i('bell', 24)}</div>
    <div class="chips"><span>Series</span><span>Films</span><span>New &amp; Hot</span><span>Categories</span></div>
    <div class="hero">${img('key')}<div class="shade"></div><span class="tag">Trending now</span><span class="dots"><i></i><i class="on"></i><i></i><i></i><i></i></span>
      <h1>Harbour of<br>Paper Stars</h1><p>Adventure &nbsp;•&nbsp; Mystery &nbsp;•&nbsp; Sea</p><div class="row"><span class="play">${i('play', 18, true)} Play</span>${round('plus', 50)}</div></div>
    <h2>Top 10 right now ${i('chevron-right', 17)}</h2>
    <div class="top">${[['1', 'fox'], ['2', 'orbit'], ['3', 'moss']].map(([n, p]) => `<span class="num">${n}</span>${img(p)}`).join('')}</div>${tabs('Discover')}`,
    { style: 'background:linear-gradient(#1f5661,#0c1d22 62%,#07090a)' });

  const episodes = [['The First Fold', 24], ['Letters Under the Pier', 24], ['A Lamp for Nagi', 24], ['Low Tide', 23], ['What the Moon Kept', 24]];
  const show = page(`<div class="cover">${img('key')}<div class="shade"></div></div>${status()}
    <div class="bar over">${round('chevron-left')}<span class="grow"></span>${round('plus')}${round('ellipsis')}</div>
    <div class="about"><h1>Harbour of<br>Paper Stars</h1><p class="meta">2026 &nbsp;·&nbsp; 12 episodes &nbsp;·&nbsp; ★ 8.7</p><span class="play wide">${i('play', 18, true)} Resume episode 3</span>
    <div class="seg"><span class="on">Overview</span><span>Characters</span><span>Related</span><span>Staff</span></div>
    <p class="text">Every night, Nagi folds the wishes of her harbour town into paper stars and lets them go. Then one comes back.</p>
    <h2 class="plain">Episodes <em>·&nbsp; 12</em><span class="grow"></span>${i('search', 21)}${i('plus', 24)}${i('list-filter', 22)}</h2>
    ${episodes.slice(0, 3).map(([n], k) => `<div class="ep"><div><b class="${k < 2 ? 'seen' : ''}">${n}</b><small>Episode ${k + 1}${k < 2 ? ' &nbsp;·&nbsp; Watched' : ' &nbsp;·&nbsp; Last watched'}</small></div>${k < 2 ? i('check', 16) : ''}<span class="go">${i('play', 13, true)}</span></div>`).join('')}</div>`,
    { cls: 'tint' });

  const still = (pos, zoom) => `<span class="still"><img src="scene.webp" style="object-position:${pos};transform:scale(${zoom})"></span>`;
  const below = page(`<div class="black">${status()}</div><div class="video">${img('scene')}</div>
    <div class="below"><p class="over-title">Harbour of Paper Stars</p><h1>A Lamp for Nagi</h1><p class="meta left">Episode 3 &nbsp;·&nbsp; 24 min &nbsp;·&nbsp; 18 Jan 2026</p>
    <p class="text">The star that came back is still warm. Nagi rows out to find who sent it.</p>
    <span class="next">${i('skip-forward', 17, true)}<b>Next</b><em>4. Low Tide</em></span>
    <h2 class="plain">Episodes <em>·&nbsp; 12</em><span class="grow"></span>${i('search', 21)}${i('layout-grid', 21)}${i('plus', 24)}</h2>
    ${[['Letters Under the Pier', 2, 'fox', 'Watched'], ['A Lamp for Nagi', 3, '', 'on'], ['Low Tide', 4, 'lighthouse', ''], ['What the Moon Kept', 5, 'rain', '']].map(([n, k, p, s]) => `<div class="thumb"><span class="still">${s === 'on' ? `${img('scene')}<i class="bars"><u></u><u></u><u></u><u></u></i>` : img(p, 'object-position:50% 40%')}</span><div><b class="${s === 'Watched' ? 'seen' : ''}">${n}</b><small>${s === 'on' ? 'Playing &nbsp;·&nbsp; ' : ''}Episode ${k} &nbsp;·&nbsp; 24 min${s === 'Watched' ? ' &nbsp;·&nbsp; Watched' : ''}</small></div></div>`).join('')}</div>`,
    { style: 'background:#131314' });

  const library = page(`${status(true)}<div class="bar big"><h1>Library</h1><span class="grow"></span>${round('search')}${round('ellipsis')}</div>
    <div class="chips"><span class="on">All</span><span>Watching</span><span>Plan to watch</span><span>Watched</span></div>
    <div class="grid">${[['stars', 'Harbour of Paper Stars', '8.7'], ['orbit', 'Orbit Nine', '8.1'], ['fox', 'Fox Season', '8.4'], ['bakery', 'Midnight Bakery', '7.9'], ['moss', 'The Moss Knight', '8.2'], ['lighthouse', 'The Last Lamp', '7.8'], ['rain', 'Rainy Line 5', '8.0']].map(([p, t, r]) => card(p, t, `<span class="rate">★ ${r}</span>`)).join('')}</div>${tabs('Library')}`,
    { cls: 'light' });

  const controls = (more = '') => `${img('scene')}<div class="scrim"></div><div class="wtop">${round('chevron-left', 46)}<span class="cap">${i('camera')}${i('lock-open')}</span><span class="grow"></span><span class="cap">${i('fast-forward')}${i('check')}${i('ellipsis')}</span></div>${more}`;
  const player = page(controls(`<div class="mid"><span class="round" style="width:62px;height:62px"><i class="ten">${i('rotate-ccw', 34)}<b>10</b></i></span><span class="round" style="width:88px;height:88px">${i('pause', 44, true)}</span><span class="round" style="width:62px;height:62px"><i class="ten">${i('rotate-cw', 34)}<b>10</b></i></span></div>
    <span class="skip">Skip opening ${i('skip-forward', 16, true)}</span>
    <div class="wbottom"><div class="wrow"><div><small>Episode 3 · A Lamp for Nagi</small><h1>Harbour of Paper Stars</h1></div><span class="grow"></span><span class="cap">${i('sparkles')}${i('palette')}${i('gauge')}${i('captions')}${i('ratio')}</span><span class="cap">${i('list-video')}${i('skip-forward', 22, true)}</span></div>
    <div class="time"><span>1:32</span><u><i></i></u><span>−22:28</span></div></div>`), { cls: 'wide' });

  const looks = [['original', 'Original'], ['clear', 'Crisp'], ['vivid', 'Vivid'], ['sunset', 'Sunset'], ['night', 'Night'], ['retro', 'Retro']];
  const colour = page(`${img('look-sunset')}<div class="pane"><header><h3>Colour</h3><span class="grow"></span>${round('contrast', 34)}${round('x', 34)}</header>
    <div class="looks">${looks.map(([k, n]) => `<span class="${k === 'sunset' ? 'on' : ''}">${img(`look-${k}`)}<small>${n}</small></span>`).join('')}</div>
    <div class="list"><div class="slider"><b>Strength</b><em>80%</em><u><i style="width:80%"></i><s style="left:76%"></s></u></div>${['Light', 'Colour balance', 'Colour by colour', 'Curves', 'Effects'].map((n) => `<div class="line">${n}${i('chevron-right', 16)}</div>`).join('')}</div></div>`, { cls: 'wide' });

  // The same shows in the window of a PC. See DesktopFrame and WideShow.
  const star = `<svg width="40" height="40" viewBox="96 112 880 880"><circle cx="654" cy="648" r="262" fill="#fff"/><path d="M394.900 217.600C407.210 192.320 431.670 175.170 459.630 172.230 487.590 169.280 515.090 180.950 532.400 203.100L600.600 290.400C610.490 303.050 624.900 311.360 640.800 313.600L750.500 329C778.330 332.920 802.180 350.890 813.610 376.570 825.030 402.250 822.420 432 806.700 455.300L744.800 547.100C735.780 560.430 732.300 576.750 735.100 592.600L754.400 701.600C759.290 729.290 749.560 757.550 728.660 776.360 707.750 795.170 678.630 801.880 651.600 794.100L545.200 763.600C529.750 759.180 513.180 760.940 499 768.500L401.200 820.500C376.370 833.690 346.500 833.160 322.160 819.090 297.820 805.020 282.450 779.400 281.500 751.300L277.600 640.700C277.050 624.620 270.280 609.380 258.700 598.200L179 521.300C158.790 501.770 150.070 473.200 155.930 445.720 161.780 418.230 181.390 395.700 207.800 386.100L311.900 348.200C327 342.700 339.360 331.550 346.400 317.100Z" fill="#8fa9ab" fill-opacity=".72" stroke="#fff" stroke-width="22"/></svg>`;
  const buttons = (ink = '#fff') => `<div class="wbtn"><span><svg width="10" height="10" stroke="${ink}" stroke-width="1.1"><path d="M0 5h10"/></svg></span><span><svg width="11" height="11" fill="none" stroke="${ink}" stroke-width="1.1"><rect x=".6" y=".6" width="9.6" height="9.6" rx="1.6"/></svg></span><span><svg width="11" height="11" stroke="${ink}" stroke-width="1.1"><path d="M.5.5l10 10M10.500.5l-10 10"/></svg></span></div>`;
  const side = (on) => `<div class="side"><i></i>${[['house', 6, true], ['search', 60, false], ['bookmark', 114, true], ['download', 168, false], ['puzzle', 231, true], ['settings', 285, false]].map(([ic, y, fill]) => `<span class="${ic === on ? 'on' : ''}" style="top:${y}px">${i(ic, 21, fill)}</span>`).join('')}</div>`;
  const win = (body, { cls = '', style = '', on = 'house', hasSide = true, ink } = {}) => `<div class="win ${cls}" style="${style}">${body}${buttons(ink)}${hasSide ? `<span class="star">${star.replace(/width="40" height="40"/, 'width="34" height="34"')}</span>${side(on)}` : ''}</div>`;
  const chips = `<div class="chips"><span>Series</span><span>Films</span><span>New &amp; Hot</span><span>Categories${i('chevron-down', 15)}</span></div>`;

  const winDiscover = win(`<div class="wbody">${chips}<span class="bell">${i('bell', 23)}</span>
    <div class="whero">${img('wide')}<div class="wshade"></div><span class="tag">Trending now</span><span class="dots"><i class="on"></i><i></i><i></i><i></i><i></i></span>
      <div class="wtext"><h1>Harbour of<br>Paper Stars</h1><b>Adventure &nbsp;•&nbsp; Mystery &nbsp;•&nbsp; Sea</b><p>Every night, Nagi folds the wishes of her harbour town into paper stars and lets them go. Then one comes back.</p><div class="btns"><span class="play">${i('play', 18, true)} Play</span>${round('plus', 50)}</div></div></div>
    <h2>Top 10 right now ${i('chevron-right', 17)}</h2>
    <div class="top">${[['1', 'fox'], ['2', 'orbit'], ['3', 'moss'], ['4', 'bakery'], ['5', 'lighthouse'], ['6', 'rain']].map(([n, p]) => `<span class="num">${n}</span>${img(p)}`).join('')}</div></div>`,
    { style: 'background:linear-gradient(#1f5661,#0f2a31 52%,#0a1417)' });

  const winShow = win(`<div class="wcover">${img('wide')}<div class="wshade"></div></div>
    <div class="wbar">${round('chevron-left')}<span class="grow"></span>${round('plus')}${round('ellipsis')}</div>${img('stars', '').replace('<img', '<img class="wposter"')}
    <div class="wtext" style="left:102px;bottom:372px"><h1>Harbour of<br>Paper Stars</h1><b>2026 &nbsp;·&nbsp; 12 episodes &nbsp;·&nbsp; ★ 8.7</b><div class="btns" style="margin-top:14px"><span class="play" style="background:#f7cf95">${i('play', 18, true)} Resume episode 3</span></div></div>
    <div class="seg"><span class="on">Overview</span><span>Characters</span><span>Related</span><span>Staff</span></div>
    <div class="wlist"><p class="text">Every night, Nagi folds the wishes of her harbour town into paper stars and lets them go. Then one comes back, still warm, with a wish that isn't from her town.</p>
    <div class="tags"><span>Adventure</span><span>Mystery</span><span>Sea</span><span>Small town</span><span>Coming of age</span></div>
    <h2 class="plain">Episodes <em>·&nbsp; 12</em><span class="grow"></span>${i('search', 21)}${i('plus', 24)}${i('list-filter', 22)}</h2>
    ${episodes.slice(0, 2).map(([n], k) => `<div class="ep"><div><b class="seen">${n}</b><small>Episode ${k + 1} &nbsp;·&nbsp; Watched</small></div>${i('check', 16)}<span class="go">${i('play', 13, true)}</span></div>`).join('')}</div>`,
    { style: 'background:#0c242b' });

  const ten = (ic) => `<i class="ten">${i(ic, 21)}<b>10</b></i>`;
  const winPlayer = win(`<div class="wplay">${img('scene')}<div class="scrim"></div>
    <div class="wtop">${round('chevron-left', 46)}${round('camera', 46)}<span class="grow"></span><span class="cap">${i('fast-forward')}${i('check')}${i('ellipsis')}</span></div>
    <div class="wbottom"><div class="wrow"><div><small>Episode 3 · A Lamp for Nagi</small><h1>Harbour of Paper Stars</h1></div><span class="grow"></span><span class="cap">${i('volume-2')}<span class="vol"><i></i></span></span><span class="cap">${i('sparkles')}${i('palette')}${i('gauge')}${i('captions')}${i('ratio')}</span><span class="cap">${i('list-video')}${i('skip-forward', 21, true)}${i('maximize-2', 20)}</span></div>
    <div class="line2"><span class="cap">${i('pause', 21, true)}${ten('rotate-ccw')}${ten('rotate-cw')}</span><div class="time"><span>9:12</span><u><i style="width:38%"></i></u><span>−14:48</span></div></div></div></div>`, { cls: 'dark', hasSide: false, style: 'background:#000' });

  return { discover, show, below, library, player, colour, 'win-discover': winDiscover, 'win-show': winShow, 'win-player': winPlayer };
};
