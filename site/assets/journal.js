'use strict';
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const root = document.documentElement;
const store = {
  get(k) { try { return localStorage.getItem(k); } catch { return null; } },
  set(k, v) { try { localStorage.setItem(k, v); } catch { /* хранилище недоступно: сайт работает без запоминания */ } },
};
const motionQuery = matchMedia('(prefers-reduced-motion: reduce)');
const reduced = motionQuery.matches;
const coarse = matchMedia('(pointer: coarse)').matches;
const buzz = ms => { if (coarse) navigator.vibrate?.(ms); };
root.classList.add('js');
function revealImage(image) {
  image.classList.remove('media-pending');
  image.classList.add('media-ready');
}
for (const image of $$('img[data-l], .hero .phone img')) {
  image.classList.add('media-pending');
  const reveal = () => revealImage(image);
  image.addEventListener('load', reveal, { once: true });
  image.addEventListener('error', reveal, { once: true });
  if (image.complete) {
    if (image.naturalWidth) image.decode?.().catch(() => {}).finally(reveal);
    else reveal();
  }
}

/* ---------- уведомление ---------- */
let toastTimer;
function toast(text) {
  let el = $('.toast');
  if (!el) { el = document.createElement('div'); el.className = 'toast'; el.setAttribute('role', 'status'); document.body.append(el); }
  el.textContent = text;
  requestAnimationFrame(() => el.classList.add('on'));
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove('on'), 2200);
}

/* ---------- режим и цвет ---------- */
const palettes = JSON.parse($('#palettes')?.textContent || '[]');
const isDark = () => root.dataset.mode ? root.dataset.mode === 'dark' : matchMedia('(prefers-color-scheme: dark)').matches;
const standardSchemes = {
  light: { surface: '#fbf8ff', surface2: '#efedf4', surface3: '#e3e1e9', ink: '#1b1b21', ink2: '#45464f', line: '#767680', primary: '#4f5b92', onPrimary: '#ffffff', pc: '#ccd4f6', onPc: '#374379', pop1: '#dfe1f9', pop2: '#ccd4f6', pop3: '#e3e1e9' },
  dark: { surface: '#121318', surface2: '#1f1f25', surface3: '#34343a', ink: '#e3e1e9', ink2: '#c6c5d0', line: '#90909a', primary: '#b8c3ff', onPrimary: '#202c61', pc: '#374379', onPc: '#dde1ff', pop1: '#424659', pop2: '#374379', pop3: '#34343a' },
};
let activePaletteId = null;
function applyStandardScheme() {
  const vars = ['surface', 'surface2', 'surface3', 'ink', 'ink2', 'line', 'primary', 'on-primary', 'pc', 'on-pc', 'pop1', 'pop2', 'pop3'];
  if (activePaletteId !== 'default') { vars.forEach(name => root.style.removeProperty(`--${name}`)); return; }
  const scheme = standardSchemes[isDark() ? 'dark' : 'light'];
  for (const [name, value] of Object.entries(scheme)) root.style.setProperty(`--${name.replace('onPrimary', 'on-primary').replace('onPc', 'on-pc')}`, value);
}

function swapImages() {
  const dark = isDark();
  for (const img of $$('img[data-d]')) {
    const next = dark ? img.dataset.d : img.dataset.l;
    if (img.getAttribute('src') !== next) img.src = next;
  }
  for (const a of $$('a[data-d]')) a.href = dark ? a.dataset.d : a.dataset.l;
  for (const pic of $$('picture.mode-pic')) {
    const source = $('source', pic), img = $('img', pic);
    if (!root.dataset.mode) { source.media = '(prefers-color-scheme: dark)'; continue; }
    source.media = dark ? 'all' : 'not all';
    if (!dark && img.dataset.l && img.getAttribute('src') !== img.dataset.l) img.src = img.dataset.l;
  }
  const viewer = $('[data-viewer]');
  if (viewer?.open) viewer.dispatchEvent(new Event('repaint'));
}
function setMode(mode) {
  if (mode === 'auto') delete root.dataset.mode; else root.dataset.mode = mode;
  store.set('journal-mode', mode);
  for (const b of $$('[data-mode-set]')) b.setAttribute('aria-pressed', String(b.dataset.modeSet === mode));
  applyStandardScheme();
  swapImages();
}
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => { applyStandardScheme(); swapImages(); });

function oklch(hex) {
  const v = [0, 2, 4].map(i => parseInt(hex.slice(i, i + 2), 16) / 255).map(x => x <= .04045 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4);
  const [r, g, b] = v;
  const l = Math.cbrt(.4122214708 * r + .5363325363 * g + .0514459929 * b);
  const m = Math.cbrt(.2119034982 * r + .6806995451 * g + .1073969566 * b);
  const s = Math.cbrt(.0883024619 * r + .2817188376 * g + .6299787005 * b);
  const L = .2104542553 * l + .793617785 * m - .0040720468 * s;
  const A = 1.9779984951 * l - 2.428592205 * m + .4505937099 * s;
  const B = .0259040371 * l + .7827717662 * m - .8086757660 * s;
  return { h: (Math.atan2(B, A) * 180 / Math.PI + 360) % 360, c: Math.hypot(A, B), L };
}
function setPalette(id, silent) {
  const p = palettes.find(x => x.id === id) || palettes[0];
  if (!p) return;
  const { h, c } = oklch(p.seed);
  const chroma = p.id === 'mono' ? 0 : Math.min(.17, Math.max(.07, c * .85));
  activePaletteId = p.id;
  root.style.setProperty('--h', h.toFixed(1));
  root.style.setProperty('--c', chroma.toFixed(3));
  applyStandardScheme();
  store.set('journal-palette', p.id);
  store.set('journal-hue', JSON.stringify({ h: h.toFixed(1), c: chroma.toFixed(3) }));
  for (const b of $$('[data-palette]')) b.setAttribute('aria-pressed', String(b.dataset.palette === p.id));
  for (const el of $$('[data-palette-name]')) el.textContent = p.name;
  for (const img of $$('[data-themed-home]')) {
    const pattern = img.dataset.themedHome;
    img.dataset.l = pattern.replace(/\{mode\}/g, 'light').replace('{id}', p.id);
    img.dataset.d = pattern.replace(/\{mode\}/g, 'dark').replace('{id}', p.id);
    const pic = img.closest('picture');
    if (pic) { const s = $('source', pic); s.srcset = img.dataset.d; }
  }
  swapImages();
  if (!silent) buzz(10);
}
function swatches(into) {
  const compact = into.dataset.swatchesMode === 'compact';
  const visible = compact ? palettes.slice(0, 6) : palettes;
  for (const p of visible) {
    const b = document.createElement('button');
    b.type = 'button'; b.className = 'sw'; b.dataset.palette = p.id;
    b.style.setProperty('--seed', '#' + p.seed);
    b.title = p.name; b.setAttribute('aria-label', p.name);
    b.addEventListener('click', () => { setPalette(p.id); toast(p.name); });
    into.append(b);
  }
  if (compact && palettes.length > visible.length) {
    const more = document.createElement('button');
    more.type = 'button'; more.className = 'palette-more'; more.dataset.openSheet = '';
    more.textContent = `Ещё ${palettes.length - visible.length}`;
    more.setAttribute('aria-label', 'Открыть все палитры');
    into.append(more);
  }
}
for (const holder of $$('[data-swatches]')) swatches(holder);
for (const b of $$('[data-mode-set]')) b.addEventListener('click', () => setMode(b.dataset.modeSet));
setMode(store.get('journal-mode') || 'auto');
setPalette(store.get('journal-palette') || palettes[0]?.id, true);
const randomPalette = $('[data-random-palette]');
const resetPalette = $('[data-reset-palette]');
randomPalette?.addEventListener('click', () => {
  if (palettes.length < 2) return;
  const choices = palettes.filter(p => p.id !== 'default');
  const source = globalThis.crypto?.getRandomValues ? crypto.getRandomValues(new Uint32Array(1))[0] : Date.now();
  const picked = choices[source % choices.length];
  setPalette(picked.id);
  toast(`Палитра: ${picked.name}`);
});
resetPalette?.addEventListener('click', () => { setPalette('default'); toast('Стандартная палитра'); });

/* ---------- карусель светлой/тёмной демонстрации ---------- */
const themeCarousel = $('[data-theme-carousel]');
if (themeCarousel) {
  const cards = $$('[data-theme-card]', themeCarousel);
  const dots = $$('[data-theme-slide]');
  let current = Math.max(0, cards.findIndex(card => card.classList.contains('is-active')));
  const render = next => {
    current = (next + cards.length) % cards.length;
    cards.forEach((card, i) => { card.classList.toggle('is-active', i === current); card.setAttribute('aria-hidden', String(i !== current)); });
    dots.forEach((dot, i) => dot.setAttribute('aria-current', String(i === current)));
  };
  $$('[data-theme-prev]').forEach(button => button.addEventListener('click', () => { render(current - 1); buzz(8); }));
  $$('[data-theme-next]').forEach(button => button.addEventListener('click', () => { render(current + 1); buzz(8); }));
  dots.forEach((dot, i) => dot.addEventListener('click', () => render(i)));
  render(current);
}

/* ---------- диалоги: оформление ---------- */
const sheet = $('[data-sheet]');
for (const b of $$('[data-open-sheet]')) b.addEventListener('click', () => sheet?.showModal());
sheet?.addEventListener('click', e => { if (e.target === sheet || e.target.closest('[data-close]')) sheet.close(); });

/* ---------- плавающая навигация ---------- */
const pill = $('.pill');
if (pill) {
  const dot = $('i', pill);
  const move = el => {
    if (!el) { dot.classList.remove('on'); return; }
    dot.classList.add('on');
    dot.style.width = el.offsetWidth + 'px';
    dot.style.transform = `translateX(${el.offsetLeft}px)`;
  };
  const current = () => $('[aria-current=page]', pill);
  dot.classList.add('snap'); move(current()); requestAnimationFrame(() => requestAnimationFrame(() => dot.classList.remove('snap')));
  for (const a of $$('a', pill)) { a.addEventListener('pointerenter', () => move(a)); a.addEventListener('focus', () => move(a)); }
  pill.addEventListener('pointerleave', () => move(current()));
  addEventListener('resize', () => { dot.classList.add('snap'); move(current()); requestAnimationFrame(() => requestAnimationFrame(() => dot.classList.remove('snap'))); });
  document.fonts?.ready.then(() => { dot.classList.add('snap'); move(current()); requestAnimationFrame(() => dot.classList.remove('snap')); });
}

/* ---------- появление при прокрутке ---------- */
if ('IntersectionObserver' in window) {
  const io = new IntersectionObserver(entries => {
    for (const e of entries) if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target); }
  }, { rootMargin: '0px 0px -8% 0px', threshold: .08 });
  for (const el of $$('.rv')) io.observe(el);
} else for (const el of $$('.rv')) el.classList.add('in');

/* ---------- копирование ---------- */
for (const b of $$('[data-copy]')) b.addEventListener('click', async () => {
  const field = document.getElementById(b.dataset.copy);
  try { await navigator.clipboard.writeText(field.value); toast('Скопировано'); buzz(12); }
  catch { field.focus(); field.select(); toast('Нажмите Ctrl+C, чтобы скопировать'); }
});
for (const b of $$('[data-share]')) {
  if (!navigator.share) { b.hidden = true; continue; }
  b.addEventListener('click', () => navigator.share({ title: document.title, url: location.href }).catch(() => {}));
}

/* ---------- вкладки ---------- */
function tabs(group) {
  const list = $('[role=tablist]', group);
  const buttons = $$('[data-tab]', list);
  const panes = $$('[data-pane]', group).filter(p => p.closest('[data-tabs]') === group);
  const param = group.dataset.param;
  const seen = new Set();
  function show(id, focus) {
    if (!panes.some(p => p.dataset.pane === id)) return false;
    for (const b of buttons) { const on = b.dataset.tab === id; b.setAttribute('aria-selected', String(on)); b.tabIndex = on ? 0 : -1; if (on && focus) b.focus(); }
    for (const p of panes) p.hidden = p.dataset.pane !== id;
    if (param) { const u = new URL(location); u.searchParams.set(param, id); history.replaceState(null, '', u); }
    if (!seen.has(id)) { seen.add(id); group.dispatchEvent(new CustomEvent('first-show', { detail: id })); }
    return true;
  }
  buttons.forEach((b, i) => {
    b.addEventListener('click', () => { show(b.dataset.tab); buzz(8); });
    b.addEventListener('keydown', e => {
      const step = { ArrowRight: 1, ArrowLeft: -1, Home: -buttons.length, End: buttons.length }[e.key];
      if (!step) return;
      e.preventDefault();
      const next = e.key === 'Home' ? 0 : e.key === 'End' ? buttons.length - 1 : (i + step + buttons.length) % buttons.length;
      show(buttons[next].dataset.tab, true);
    });
  });
  const wanted = (param && new URLSearchParams(location.search).get(param)) || buttons.find(b => b.getAttribute('aria-selected') === 'true')?.dataset.tab || buttons[0]?.dataset.tab;
  show(wanted);
  group.tabsShow = show;
  return { show, panes };
}
const groups = $$('[data-tabs]').map(g => ({ g, api: tabs(g) }));
function goHash() {
  const id = decodeURIComponent(location.hash.slice(1));
  const el = id && document.getElementById(id);
  if (!el) return;
  for (const { g, api } of groups) {
    const pane = api.panes.find(p => p === el || p.contains(el));
    if (pane) api.show(pane.dataset.pane);
  }
  const fold = el.closest('details') || (el.tagName === 'DETAILS' ? el : null);
  if (fold) fold.open = true;
  if (el.tagName === 'DETAILS') el.open = true;
  requestAnimationFrame(() => el.scrollIntoView({ block: 'start', behavior: reduced ? 'auto' : 'smooth' }));
}
addEventListener('hashchange', goHash);

/* ---------- один учебный день ---------- */
const story = $('[data-story]');
if (story) {
  const chapters = $$('[data-chapter]', story);
  const phones = $$('[data-phone]', story);
  const pick = i => {
    chapters.forEach((c, n) => c.setAttribute('aria-selected', String(n === i)));
    phones.forEach((p, n) => { p.classList.toggle('off', n !== i); p.setAttribute('aria-hidden', String(n !== i)); });
  };
  chapters.forEach((c, i) => {
    c.addEventListener('click', () => { pick(i); buzz(10); });
    c.addEventListener('keydown', e => {
      const d = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[e.key];
      if (!d) return;
      e.preventDefault();
      const n = (i + d + chapters.length) % chapters.length;
      pick(n); chapters[n].focus();
    });
  });
  let x0 = null;
  $('.screens', story).addEventListener('pointerdown', e => { x0 = e.clientX; });
  $('.screens', story).addEventListener('pointerup', e => {
    if (x0 === null) return;
    const dx = e.clientX - x0; x0 = null;
    if (Math.abs(dx) < 40) return;
    const cur = chapters.findIndex(c => c.getAttribute('aria-selected') === 'true');
    pick((cur + (dx < 0 ? 1 : -1) + chapters.length) % chapters.length);
  });
  pick(0);
}

/* ---------- карусель ---------- */
for (const rail of $$('[data-rail]')) {
  const prev = $('[data-rail-prev]'), next = $('[data-rail-next]');
  const step = () => (rail.querySelector('figure')?.getBoundingClientRect().width || 240) * 2;
  const sync = () => {
    if (prev) prev.disabled = rail.scrollLeft < 8;
    if (next) next.disabled = rail.scrollLeft + rail.clientWidth > rail.scrollWidth - 8;
  };
  prev?.addEventListener('click', () => rail.scrollBy({ left: -step(), behavior: reduced ? 'auto' : 'smooth' }));
  next?.addEventListener('click', () => rail.scrollBy({ left: step(), behavior: reduced ? 'auto' : 'smooth' }));
  rail.addEventListener('scroll', sync, { passive: true }); sync();
  let down = null, moved = false;
  rail.addEventListener('pointerdown', e => { if (e.pointerType !== 'mouse') return; down = { x: e.clientX, s: rail.scrollLeft }; moved = false; });
  addEventListener('pointermove', e => {
    if (!down) return;
    const dx = e.clientX - down.x;
    if (Math.abs(dx) > 5) { moved = true; rail.classList.add('drag'); }
    rail.scrollLeft = down.s - dx;
  });
  addEventListener('pointerup', () => { down = null; rail.classList.remove('drag'); });
  rail.addEventListener('click', e => { if (moved) { e.preventDefault(); e.stopPropagation(); moved = false; } }, true);
}

/* ---------- просмотр снимков ---------- */
const viewer = $('[data-viewer]');
if (viewer) {
  let group = [], index = 0, opener = null;
  const paint = () => {
    const a = group[index];
    const img = $('img', viewer);
    img.src = isDark() && a.dataset.d ? a.dataset.d : a.dataset.l || a.href;
    img.alt = a.dataset.label || '';
    $('[data-count]', viewer).textContent = `${index + 1} из ${group.length}`;
    $('[data-label]', viewer).textContent = a.dataset.label || '';
    $('[data-step="-1"]', viewer).disabled = index === 0;
    $('[data-step="1"]', viewer).disabled = index === group.length - 1;
  };
  const go = d => { const n = index + d; if (n < 0 || n >= group.length) return; index = n; paint(); };
  viewer.addEventListener('repaint', paint);
  document.addEventListener('click', e => {
    const a = e.target.closest('[data-zoom]');
    if (!a || e.ctrlKey || e.metaKey || e.shiftKey) return;
    e.preventDefault();
    opener = a;
    const scope = a.closest('[data-zoom-group]') || document;
    group = $$('[data-zoom]', scope).filter(x => x.getClientRects().length);
    index = Math.max(0, group.indexOf(a));
    paint(); viewer.showModal(); buzz(10);
  });
  for (const b of $$('[data-step]', viewer)) b.addEventListener('click', () => go(Number(b.dataset.step)));
  $('[data-close]', viewer).addEventListener('click', () => viewer.close());
  viewer.addEventListener('keydown', e => { if (e.key === 'ArrowRight') go(1); if (e.key === 'ArrowLeft') go(-1); });
  viewer.addEventListener('click', e => { if (e.target === viewer) viewer.close(); });
  let x0 = null;
  viewer.addEventListener('pointerdown', e => { x0 = e.clientX; });
  viewer.addEventListener('pointerup', e => { if (x0 !== null && Math.abs(e.clientX - x0) > 50) go(e.clientX < x0 ? 1 : -1); x0 = null; });
  viewer.addEventListener('close', () => opener?.focus({ preventScroll: true }));
}

/* ---------- поиск и фильтры ---------- */
for (const box of $$('[data-filter-box]')) {
  const input = $('[data-filter]', box);
  const items = $$('[data-search]', box);
  const kinds = $$('[data-kind]', box);
  const empty = $('[data-empty]', box);
  const count = $('[data-count-out]', box);
  const run = () => {
    const term = input ? input.value.trim().toLowerCase() : '';
    const kind = kinds.find(k => k.getAttribute('aria-pressed') === 'true')?.dataset.kind || '';
    let shown = 0;
    for (const it of items) {
      const hit = it.dataset.search.toLowerCase().includes(term) && (!kind || it.dataset.cat === kind || it.dataset.search.toLowerCase().split(' ').includes(kind));
      it.hidden = !hit; if (hit) shown++;
    }
    if (empty) empty.hidden = shown !== 0;
    if (count) count.textContent = shown;
  };
  input?.addEventListener('input', run);
  for (const k of kinds) k.addEventListener('click', () => { kinds.forEach(x => x.setAttribute('aria-pressed', String(x === k))); run(); });
  run();
}

/* ---------- установка ---------- */
const install = $('[data-install]');
if (install) {
  const state = { platform: 'ios', channel: 'stable' };
  const q = new URLSearchParams(location.search);
  const ua = navigator.userAgent;
  state.platform = q.get('platform') || (/android/i.test(ua) ? 'android' : 'ios');
  state.channel = q.get('channel') || 'stable';
  const render = () => {
    if (!$(`[data-platform="${state.platform}"]`)) state.platform = 'ios';
    if (!$(`[data-channel="${state.channel}"]`)) state.channel = 'stable';
    for (const el of $$('[data-platform],[data-channel]', install)) {
      el.hidden = Boolean((el.dataset.platform && el.dataset.platform !== state.platform) || (el.dataset.channel && el.dataset.channel !== state.channel));
    }
    for (const b of $$('[data-set-platform]')) b.setAttribute('aria-pressed', String(b.dataset.setPlatform === state.platform));
    for (const b of $$('[data-set-channel]')) b.setAttribute('aria-pressed', String(b.dataset.setChannel === state.channel));
    const u = new URL(location); u.searchParams.set('platform', state.platform); u.searchParams.set('channel', state.channel);
    history.replaceState(null, '', u);
  };
  for (const b of $$('[data-set-platform]')) b.addEventListener('click', () => { state.platform = b.dataset.setPlatform; render(); buzz(10); });
  for (const b of $$('[data-set-channel]')) b.addEventListener('click', () => { state.channel = b.dataset.setChannel; render(); buzz(10); });
  render();
  const alias = { classic: 'classic-', ipa: 'ipa-', apk: 'apk-', obtainium: 'obtainium-' };
  const jump = () => {
    const raw = location.hash.slice(1);
    const target = alias[raw] ? alias[raw] + state.channel : raw;
    const el = target && document.getElementById(target);
    if (!el) return;
    const owner = el.closest('[data-platform]');
    if (owner) { state.platform = owner.dataset.platform; render(); }
    el.closest('details')?.setAttribute('open', '');
    requestAnimationFrame(() => el.scrollIntoView({ block: 'start', behavior: reduced ? 'auto' : 'smooth' }));
  };
  jump();
  addEventListener('hashchange', jump);
  const hint = $('#update');
  const parse = t => /^v(\d+)\.(\d+)\.(\d+)$/.exec(t || '');
  const asked = parse(q.get('version'));
  if (hint && q.get('from') === 'app' && asked) {
    const have = parse(hint.dataset.stable);
    const diff = have && asked.slice(1).map((n, i) => Number(n) - Number(have[i + 1])).find(Boolean);
    hint.hidden = false;
    if (diff > 0) {
      hint.textContent = `${q.get('version')}: ${hint.dataset.pending}`;
      for (const a of $$('a[href$=".apk"],a[href$=".ipa"]')) a.hidden = true;
    } else hint.textContent = hint.dataset.ready;
  }
}

/* ---------- справка и форма ---------- */
const help = $('[data-help]');
if (help) {
  const g = groups.find(x => x.g === help);
  help.addEventListener('first-show', e => {
    if (e.detail !== 'feedback') return;
    const src = $('meta[name=feedback-src]')?.content;
    if (src) { const s = document.createElement('script'); s.src = src; document.head.append(s); }
  });
}

/* ---------- командная палитра ---------- */
const pal = $('[data-palette-dialog]');
if (pal) {
  const input = $('input', pal), list = $('ul', pal);
  let data = null, shown = [], cur = 0;
  const load = async () => {
    if (data) return;
    try { data = await (await fetch($('meta[name=search-index]').content)).json(); } catch { data = []; }
  };
  const draw = () => {
    const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
    shown = data.filter(d => words.every(w => (d.t + ' ' + d.k).toLowerCase().includes(w))).slice(0, 40);
    list.replaceChildren(...shown.map((d, i) => {
      const li = document.createElement('li'); const a = document.createElement('a');
      a.href = d.u; a.setAttribute('role', 'option'); a.setAttribute('aria-selected', String(i === cur));
      a.innerHTML = '<span></span><small></small>'; a.firstChild.textContent = d.t; a.lastChild.textContent = d.k;
      li.append(a); return li;
    }));
    if (!shown.length) { const li = document.createElement('li'); li.className = 'empty'; li.textContent = 'Ничего не найдено'; list.replaceChildren(li); }
  };
  const open = async () => { await load(); cur = 0; input.value = ''; draw(); pal.showModal(); input.focus(); };
  for (const b of $$('[data-open-palette]')) b.addEventListener('click', open);
  input.addEventListener('input', () => { cur = 0; draw(); });
  input.addEventListener('keydown', e => {
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); cur = (cur + (e.key === 'ArrowDown' ? 1 : -1) + shown.length) % Math.max(shown.length, 1); draw(); $('[aria-selected=true]', list)?.scrollIntoView({ block: 'nearest' }); }
    if (e.key === 'Enter' && shown[cur]) location.href = shown[cur].u;
  });
  pal.addEventListener('click', e => { if (e.target === pal) pal.close(); });
  addEventListener('keydown', e => {
    const typing = /input|textarea|select/i.test(e.target.tagName);
    if ((e.key === 'k' && (e.ctrlKey || e.metaKey)) || (e.key === '/' && !typing)) { e.preventDefault(); pal.open ? pal.close() : open(); }
  });
}

/* ---------- hero: 3D-карусель экранов и звонок ---------- */
const stage = $('.stage');
const carousel = $('[data-phone-carousel]');
if (carousel) {
  const cards = $$('[data-phone-card]', carousel);
  const dots = $$('[data-phone-slide]');
  const caption = $('[data-phone-caption]');
  const count = $('[data-phone-count]');
  let current = Math.max(0, cards.findIndex(card => card.classList.contains('is-active')));
  let timer;
  const index = value => (value + cards.length) % cards.length;
  const render = (next, announce = true) => {
    if (!cards.length) return;
    current = index(next);
    const previous = index(current - 1), following = index(current + 1);
    cards.forEach((card, i) => {
      card.classList.toggle('is-active', i === current);
      card.classList.toggle('is-prev', i === previous);
      card.classList.toggle('is-next', i === following);
      card.setAttribute('aria-hidden', String(i !== current));
    });
    dots.forEach((dot, i) => {
      dot.classList.toggle('is-active', i === current);
      dot.setAttribute('aria-current', String(i === current));
    });
    if (caption) caption.textContent = cards[current].dataset.label || '';
    if (count) count.textContent = `${String(current + 1).padStart(2, '0')}/${String(cards.length).padStart(2, '0')}`;
    if (announce) carousel.setAttribute('aria-label', `Экран Journal: ${cards[current].dataset.label || ''}`);
  };
  const arm = () => {
    clearTimeout(timer);
    if (reduced || cards.length < 2 || document.hidden) return;
    timer = setTimeout(() => { render(current + 1); arm(); }, 6000);
  };
  const move = next => { render(next); arm(); buzz(8); };
  for (const button of $$('[data-phone-prev]')) button.addEventListener('click', () => move(current - 1));
  for (const button of $$('[data-phone-next]')) button.addEventListener('click', () => move(current + 1));
  dots.forEach((dot, i) => dot.addEventListener('click', () => move(i)));
  carousel.addEventListener('keydown', e => {
    if (e.key === 'ArrowLeft') { e.preventDefault(); move(current - 1); }
    if (e.key === 'ArrowRight') { e.preventDefault(); move(current + 1); }
  });
  const pause = () => clearTimeout(timer);
  const resume = () => arm();
  stage?.addEventListener('pointerenter', pause, { passive: true });
  stage?.addEventListener('pointerleave', resume, { passive: true });
  stage?.addEventListener('focusin', pause);
  stage?.addEventListener('focusout', e => { if (!stage.contains(e.relatedTarget)) resume(); });
  document.addEventListener('visibilitychange', () => document.hidden ? pause() : arm());
  render(current, false);
  arm();
}
if (stage && !reduced && matchMedia('(hover: hover)').matches) {
  const phone = $('[data-phone-carousel]', stage) || $('.phone', stage);
  stage.addEventListener('pointermove', e => {
    const r = stage.getBoundingClientRect();
    const x = (e.clientX - r.left) / r.width - .5, y = (e.clientY - r.top) / r.height - .5;
    phone.style.transform = `perspective(900px) rotate(${5 - x * 4}deg) rotateY(${x * 10}deg) rotateX(${-y * 8}deg)`;
  });
  stage.addEventListener('pointerleave', () => { phone.style.transform = ''; });
}
const forty = $('.hero .n');
forty?.addEventListener('click', () => {
  forty.classList.remove('spin'); void forty.offsetWidth; forty.classList.add('spin');
  buzz([30, 40, 30]); toast('Звонок. Пара закончилась.');
});

/* ---------- возврат на страницу из архива ---------- */
goHash();
