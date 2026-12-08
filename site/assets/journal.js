'use strict';
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const root = document.documentElement;
const store = {
  get(k) { try { return localStorage.getItem(k); } catch { return null; } },
  set(k, v) { try { localStorage.setItem(k, v); } catch { /* хранилище недоступно: сайт работает без запоминания */ } },
};
const motionQuery = matchMedia('(prefers-reduced-motion: reduce)');
const coarse = matchMedia('(pointer: coarse)').matches;
const buzz = ms => { if (coarse) navigator.vibrate?.(ms); };
const motionOff = () => root.dataset.motion === 'off' || motionQuery.matches;
root.classList.add('js');
document.addEventListener('touchstart', () => {}, { passive: true }); // :active на старых iOS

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

/* ---------- формы Material 3 Expressive ---------- */
/* Радиусы форм приходят из scripts/site/shapes.py: одна сетка углов, поэтому морфинг это интерполяция радиусов. */
const shapeData = JSON.parse($('#shapes')?.textContent || '{}');
const shapeState = new WeakMap();
const springEase = t => 1 - Math.exp(-6.2 * t) * Math.cos(7.4 * t);
function shapePath(r) {
  const n = r.length, pts = r.map((v, i) => { const a = i / n * Math.PI * 2 - Math.PI / 2; return [50 + 50 * v * Math.cos(a), 50 + 50 * v * Math.sin(a)]; });
  const mid = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
  const m = mid(pts[n - 1], pts[0]);
  let d = `M${m[0].toFixed(2)} ${m[1].toFixed(2)}`;
  for (let i = 0; i < n; i++) { const e = mid(pts[i], pts[(i + 1) % n]); d += `Q${pts[i][0].toFixed(2)} ${pts[i][1].toFixed(2)} ${e[0].toFixed(2)} ${e[1].toFixed(2)}`; }
  return d + 'Z';
}
const running = new Set();
let loop = 0;
function tick(now) {
  for (const svg of [...running]) {
    const st = shapeState.get(svg), t = Math.min(1, (now - st.start) / st.ms), k = t >= 1 ? 1 : springEase(t);
    st.now = st.from.map((v, i) => v + (st.to[i] - v) * k);
    svg.firstElementChild.setAttribute('d', shapePath(st.now));
    if (t >= 1) running.delete(svg);
  }
  loop = running.size ? requestAnimationFrame(tick) : 0;
}
function morphTo(svg, name, ms = 1000) {
  const to = shapeData[name];
  if (!to || !svg) return;
  const st = shapeState.get(svg) || { now: shapeData[svg.dataset.shape] || to };
  st.from = st.now; st.to = to; st.start = performance.now(); st.ms = motionOff() ? 1 : ms;
  shapeState.set(svg, st);
  svg.dataset.current = name;
  running.add(svg);
  if (!loop) loop = requestAnimationFrame(tick);
}
/* Фоновый круг форм: каждая [data-morph] форма переходит к следующей, пока видна на экране. */
const cycles = new Map();
function startCycle(svg) {
  if (cycles.has(svg) || !svg.dataset.morph) return;
  const names = svg.dataset.morph.split(',').filter(n => shapeData[n]);
  if (names.length < 2) return;
  let i = Math.max(0, names.indexOf(svg.dataset.shape));
  const step = () => {
    if (!document.hidden && !motionOff() && !svg.dataset.hold) { i = (i + 1) % names.length; morphTo(svg, names[i]); }
    cycles.set(svg, setTimeout(step, 3600 + Math.random() * 1800));
  };
  cycles.set(svg, setTimeout(step, 1800 + Math.random() * 1500));
}
function stopCycle(svg) { clearTimeout(cycles.get(svg)); cycles.delete(svg); }
if ('IntersectionObserver' in window) {
  const seen = new IntersectionObserver(entries => {
    for (const e of entries) e.isIntersecting ? startCycle(e.target) : stopCycle(e.target);
  }, { rootMargin: '80px' });
  for (const svg of $$('svg[data-morph]')) if (!svg.closest('.screens')) seen.observe(svg);
}

/* ---------- анимации: пауза для всего сайта ---------- */
function setMotion(mode, silent) {
  if (mode === 'off') root.dataset.motion = 'off'; else delete root.dataset.motion;
  store.set('journal-motion', mode);
  const off = mode === 'off';
  for (const b of $$('[data-motion-set]')) b.setAttribute('aria-pressed', String(b.dataset.motionSet === mode));
  for (const b of $$('[data-motion-toggle]')) {
    b.setAttribute('aria-pressed', String(off));
    const label = off ? b.dataset.off : b.dataset.on;
    b.setAttribute('aria-label', label); b.title = label;
    $('[data-icon-pause]', b).hidden = off; $('[data-icon-play]', b).hidden = !off;
  }
  if (!silent) toast(off ? 'Анимации выключены' : 'Анимации включены');
}
for (const b of $$('[data-motion-set]')) b.addEventListener('click', () => setMotion(b.dataset.motionSet));
for (const b of $$('[data-motion-toggle]')) b.addEventListener('click', () => setMotion(root.dataset.motion === 'off' ? 'auto' : 'off'));
setMotion(store.get('journal-motion') === 'off' ? 'off' : 'auto', true);

/* ---------- режим и цвет ---------- */
const palettes = JSON.parse($('#palettes')?.textContent || '[]');
const isDark = () => root.dataset.mode ? root.dataset.mode === 'dark' : matchMedia('(prefers-color-scheme: dark)').matches;
const swatchCtx = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
function resolved(color) {
  swatchCtx.clearRect(0, 0, 1, 1); swatchCtx.fillStyle = '#000'; swatchCtx.fillStyle = color; swatchCtx.fillRect(0, 0, 1, 1);
  const [r, g, b] = swatchCtx.getImageData(0, 0, 1, 1).data;
  return '#' + [r, g, b].map(x => x.toString(16).padStart(2, '0')).join('');
}
/* Цвет панели браузера совпадает с фоном страницы: на Android и в Safari строка адреса сливается с сайтом. */
function syncThemeColor() {
  const color = resolved(getComputedStyle(root).getPropertyValue('--surface').trim() || (isDark() ? '#121318' : '#fbf8ff'));
  for (const meta of $$('meta[name="theme-color"]')) meta.setAttribute('content', color);
}
/* Стандартная схема совпадает с приложением. Акценты pop1-3, secondary и tertiary остаются выведенными из --h и --c. */
const standardSchemes = {
  light: { surface: '#fbf8ff', surface2: '#efedf4', surface3: '#e3e1e9', ink: '#1b1b21', ink2: '#45464f', outline: '#767680', line: '#c6c5d0', primary: '#4f5b92', 'on-primary': '#ffffff', pc: '#ccd4f6', 'on-pc': '#374379', inv: '#303036', 'on-inv': '#f2f0f7', 'inv-primary': '#b8c3ff' },
  dark: { surface: '#121318', surface2: '#1f1f25', surface3: '#34343a', ink: '#e3e1e9', ink2: '#c6c5d0', outline: '#90909a', line: '#45464f', primary: '#b8c3ff', 'on-primary': '#202c61', pc: '#374379', 'on-pc': '#dde1ff', inv: '#e3e1e9', 'on-inv': '#1b1b21', 'inv-primary': '#4f5b92' },
};
let activePaletteId = null;
function applyStandardScheme() {
  if (activePaletteId !== 'default') { Object.keys(standardSchemes.light).forEach(name => root.style.removeProperty(`--${name}`)); return; }
  for (const [name, value] of Object.entries(standardSchemes[isDark() ? 'dark' : 'light'])) root.style.setProperty(`--${name}`, value);
}

/* Пока кадр грузится, на его месте мерцает тональная заготовка. */
function loading(img) {
  if (img.complete || img.classList.contains('is-loading')) return;
  img.classList.add('is-loading');
  const done = () => img.classList.remove('is-loading');
  img.addEventListener('load', done, { once: true });
  img.addEventListener('error', done, { once: true });
}
for (const img of $$('img[loading="lazy"]')) loading(img);

/* Кадр hero: светлый и тёмный варианты, два размера. Для палитры берётся кадр темы из ветки screenshots. */
function paintHero() {
  const dark = isDark();
  for (const pic of $$('[data-hero-pic]')) {
    const img = $('img', pic), source = $('source', pic);
    const themed = activePaletteId && activePaletteId !== 'default';
    const url = mode => pic.dataset.themed.replace(/\{mode\}/g, mode).replace('{id}', activePaletteId);
    const light = themed ? url('light') : pic.dataset.srcsetL, night = themed ? url('dark') : pic.dataset.srcsetD;
    if (source) {
      source.media = root.dataset.mode ? (dark ? 'all' : 'not all') : '(prefers-color-scheme: dark)';
      if (source.getAttribute('srcset') !== night) source.setAttribute('srcset', night);
    }
    if (img.getAttribute('srcset') !== light) img.setAttribute('srcset', light);
  }
}
function swapImages() {
  const dark = isDark();
  for (const img of $$('img[data-d]')) {
    const next = dark ? img.dataset.d : img.dataset.l;
    if (img.getAttribute('src') !== next) img.src = next;
  }
  for (const a of $$('a[data-d]')) a.href = dark ? a.dataset.d : a.dataset.l;
  for (const pic of $$('picture.mode-pic:not([data-hero-pic])')) {
    const source = $('source', pic), img = $('img', pic);
    if (!root.dataset.mode) { source.media = '(prefers-color-scheme: dark)'; continue; }
    source.media = dark ? 'all' : 'not all';
    if (!dark && img.dataset.l && img.getAttribute('src') !== img.dataset.l) img.src = img.dataset.l;
  }
  paintHero();
  const viewer = $('[data-viewer]');
  if (viewer?.open) viewer.dispatchEvent(new Event('repaint'));
}
/* Смена цвета и темы: круговая волна от места нажатия (View Transitions); без поддержки меняется сразу. */
function withWipe(fn, event) {
  if (!document.startViewTransition || motionOff()) { fn(); return; }
  const box = event?.currentTarget?.getBoundingClientRect?.();
  root.style.setProperty('--wx', `${event?.clientX || (box ? box.left + box.width / 2 : innerWidth / 2)}px`);
  root.style.setProperty('--wy', `${event?.clientY || (box ? box.top + box.height / 2 : innerHeight / 2)}px`);
  root.classList.add('theme-wipe');
  const t = document.startViewTransition(fn);
  t.finished.finally(() => root.classList.remove('theme-wipe'));
}
function setMode(mode, event) {
  const apply = () => {
    if (mode === 'auto') delete root.dataset.mode; else root.dataset.mode = mode;
    store.set('journal-mode', mode);
    for (const b of $$('[data-mode-set]')) b.setAttribute('aria-pressed', String(b.dataset.modeSet === mode));
    applyStandardScheme();
    syncThemeCards(activePaletteId === 'default');
    swapImages();
    syncThemeColor();
  };
  event ? withWipe(apply, event) : apply();
}
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => { applyStandardScheme(); syncThemeCards(activePaletteId === 'default'); swapImages(); syncThemeColor(); });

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
function syncThemeCards(standard) {
  const panel = $('[data-theme-panel]');
  if (!panel) return;
  panel.classList.toggle('is-standard', standard);
  const active = isDark() ? 'dark' : 'light';
  for (const card of $$('[data-theme-card]', panel)) {
    const visible = standard || card.dataset.themeCard === active;
    card.hidden = !visible;
    card.classList.toggle('is-active', visible);
    card.setAttribute('aria-hidden', String(!visible));
  }
}
function setPalette(id, silent, event) {
  const p = palettes.find(x => x.id === id) || palettes[0];
  if (!p) return;
  const apply = () => {
    const { h, c } = oklch(p.seed);
    const chroma = p.id === 'mono' ? 0 : Math.min(.17, Math.max(.07, c * .85));
    activePaletteId = p.id;
    const hueDelta = ((h - oklch('3B5BDB').h + 540) % 360) - 180;
    const iconHue = hueDelta.toFixed(1), iconSat = p.id === 'mono' ? '.12' : '1';
    root.style.setProperty('--icon-hue', iconHue + 'deg');
    root.style.setProperty('--icon-sat', iconSat);
    root.style.setProperty('--h', h.toFixed(1));
    root.style.setProperty('--c', chroma.toFixed(3));
    applyStandardScheme();
    store.set('journal-palette', p.id);
    store.set('journal-hue', JSON.stringify({ h: h.toFixed(1), c: chroma.toFixed(3), ih: iconHue, is: iconSat }));
    syncThemeCards(p.id === 'default');
    for (const item of $$('[data-themed-home]')) {
      const pattern = item.dataset.themedHome;
      item.dataset.l = pattern.replace(/\{mode\}/g, 'light').replace('{id}', p.id);
      item.dataset.d = pattern.replace(/\{mode\}/g, 'dark').replace('{id}', p.id);
    }
    swapImages();
    syncThemeColor();
  };
  event ? withWipe(apply, event) : apply();
  if (!silent) buzz(10);
}
for (const b of $$('[data-mode-set]')) b.addEventListener('click', e => setMode(b.dataset.modeSet, e));
setMode(store.get('journal-mode') || 'auto');
setPalette(store.get('journal-palette') || palettes[0]?.id, true);
for (const randomPalette of $$('[data-random-palette]')) randomPalette.addEventListener('click', e => {
  if (palettes.length < 2) return;
  const choices = palettes.filter(p => p.id !== 'default' && p.id !== activePaletteId);
  if (!choices.length) return;
  const source = globalThis.crypto?.getRandomValues ? crypto.getRandomValues(new Uint32Array(1))[0] : Date.now();
  const picked = choices[source % choices.length];
  setPalette(picked.id, false, e);
  toast(`Палитра: ${picked.name}`);
});
for (const resetPalette of $$('[data-reset-palette]')) resetPalette.addEventListener('click', e => { setPalette('default', false, e); toast('Стандартная палитра'); });

/* ---------- диалоги: «назад» на Android закрывает окно, шторка закрывается свайпом вниз ---------- */
function openDialog(d) {
  if (d.open) return;
  d.showModal();
  history.pushState({ journalDialog: true }, '');
  d._pushed = true;
}
function closeDialog(d) {
  if (!d.open) return;
  if (d.classList.contains('sheet') && !motionOff()) {
    d.classList.add('closing');
    const finish = () => { d.classList.remove('closing'); d.style.transform = ''; d.close(); };
    d.addEventListener('animationend', finish, { once: true });
    setTimeout(() => d.open && finish(), 320);
  } else d.close();
}
addEventListener('popstate', () => {
  for (const d of $$('dialog[open]')) { d._pushed = false; closeDialog(d); }
});
for (const d of $$('dialog')) d.addEventListener('close', () => {
  if (d._pushed) { d._pushed = false; if (history.state?.journalDialog) history.back(); }
});
const sheet = $('[data-sheet]');
for (const b of $$('[data-open-sheet]')) b.addEventListener('click', () => sheet && openDialog(sheet));
sheet?.addEventListener('click', e => { if (e.target === sheet || e.target.closest('[data-close]')) closeDialog(sheet); });
sheet?.addEventListener('cancel', e => { e.preventDefault(); closeDialog(sheet); });
if (sheet) {
  let drag = null;
  sheet.addEventListener('pointerdown', e => {
    if (e.pointerType === 'mouse' || innerWidth >= 700) return;
    if (!e.target.closest('[data-grab]') && !(sheet.scrollTop === 0 && e.clientY - sheet.getBoundingClientRect().top < 64)) return;
    drag = { y: e.clientY, dy: 0, t: performance.now() };
    sheet.setPointerCapture(e.pointerId);
  });
  sheet.addEventListener('pointermove', e => {
    if (!drag) return;
    drag.dy = Math.max(0, e.clientY - drag.y);
    sheet.style.transform = `translateY(${drag.dy}px)`;
  });
  const release = () => {
    if (!drag) return;
    const fast = drag.dy / (performance.now() - drag.t) > .5;
    if (drag.dy > 110 || (fast && drag.dy > 30)) { sheet.style.transform = ''; closeDialog(sheet); }
    else { sheet.style.transition = 'transform .4s var(--spring)'; sheet.style.transform = ''; setTimeout(() => { sheet.style.transition = ''; }, 420); }
    drag = null;
  };
  sheet.addEventListener('pointerup', release);
  sheet.addEventListener('pointercancel', release);
}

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
  buttons.forEach(b => {
    const pane = panes.find(p => p.dataset.pane === b.dataset.tab);
    if (!pane) return;
    b.id ||= `tab-${b.dataset.tab}`;
    pane.setAttribute('role', 'tabpanel');
    pane.setAttribute('aria-labelledby', b.id);
    if (pane.id) b.setAttribute('aria-controls', pane.id);
  });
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
  if (!show(wanted) && buttons.length) show(buttons[0].dataset.tab);
  group.tabsShow = show;
  return { show, panes };
}
const groups = $$('[data-tabs]').map(g => ({ g, api: tabs(g) }));
function goHash() {
  let id;
  try { id = decodeURIComponent(location.hash.slice(1)); }
  catch { return; }
  const el = id && document.getElementById(id);
  if (!el) return;
  for (const { g, api } of groups) {
    const pane = api.panes.find(p => p === el || p.contains(el));
    if (pane) api.show(pane.dataset.pane);
  }
  const fold = el.closest('details') || (el.tagName === 'DETAILS' ? el : null);
  if (fold) fold.open = true;
  if (el.tagName === 'DETAILS') el.open = true;
  requestAnimationFrame(() => el.scrollIntoView({ block: 'start', behavior: motionQuery.matches ? 'auto' : 'smooth' }));
}
addEventListener('hashchange', goHash);

/* ---------- один учебный день ---------- */
const story = $('[data-story]');
if (story) {
  const chapters = $$('[data-chapter]', story);
  const phones = $$('[data-phone]', story);
  const back = $('.back', story);
  let selected = 0;
  const pick = async (i, initial = false) => {
    selected = i;
    chapters.forEach((c, n) => {
      c.setAttribute('aria-selected', String(n === i));
      c.tabIndex = n === i ? 0 : -1;
    });
    if (!initial) morphTo(back, chapters[i].dataset.form, 900);
    const next = $('img', phones[i]);
    if (!initial && !next.complete) {
      next.loading = 'eager';
      try { await next.decode(); } catch { /* В случае ошибки браузер покажет alt. */ }
      if (i !== selected) return;
    }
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
  pick(0, true);
}

/* ---------- карусель ---------- */
for (const rail of $$('[data-rail]')) {
  const prev = $('[data-rail-prev]'), next = $('[data-rail-next]');
  const step = () => {
    const items = rail.children;
    if (items.length < 2) return rail.clientWidth;
    const stride = items[1].offsetLeft - items[0].offsetLeft;
    return stride * Math.max(1, Math.floor(rail.clientWidth / stride));
  };
  const sync = () => {
    if (prev) prev.disabled = rail.scrollLeft < 8;
    if (next) next.disabled = rail.scrollLeft + rail.clientWidth > rail.scrollWidth - 8;
  };
  prev?.addEventListener('click', () => rail.scrollBy({ left: -step(), behavior: motionQuery.matches ? 'auto' : 'smooth' }));
  next?.addEventListener('click', () => rail.scrollBy({ left: step(), behavior: motionQuery.matches ? 'auto' : 'smooth' }));
  rail.addEventListener('scroll', sync, { passive: true });
  addEventListener('resize', sync);
  sync();
  let down = null, moved = false;
  rail.addEventListener('dragstart', e => e.preventDefault());
  rail.addEventListener('pointerdown', e => {
    if (e.pointerType !== 'mouse' || e.button !== 0) return;
    down = { x: e.clientX, s: rail.scrollLeft };
    moved = false;
  });
  addEventListener('pointermove', e => {
    if (!down) return;
    const dx = e.clientX - down.x;
    if (!moved && Math.abs(dx) <= 5) return;
    moved = true;
    rail.classList.add('drag');
    rail.scrollLeft = down.s - dx;
  });
  const finishDrag = () => { down = null; rail.classList.remove('drag'); };
  addEventListener('pointerup', finishDrag);
  addEventListener('pointercancel', finishDrag);
  addEventListener('blur', finishDrag);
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
    $('[data-original]', viewer).href = img.src;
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
    paint(); openDialog(viewer); buzz(10);
  });
  for (const b of $$('[data-step]', viewer)) b.addEventListener('click', () => go(Number(b.dataset.step)));
  $('[data-close]', viewer).addEventListener('click', () => closeDialog(viewer));
  viewer.addEventListener('keydown', e => { if (e.key === 'ArrowRight') go(1); if (e.key === 'ArrowLeft') go(-1); });
  viewer.addEventListener('click', e => { if (e.target === viewer) closeDialog(viewer); });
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
    requestAnimationFrame(() => el.scrollIntoView({ block: 'start', behavior: motionQuery.matches ? 'auto' : 'smooth' }));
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
  const open = async () => { await load(); cur = 0; input.value = ''; draw(); openDialog(pal); input.focus(); };
  for (const b of $$('[data-open-palette]')) b.addEventListener('click', open);
  input.addEventListener('input', () => { cur = 0; draw(); });
  input.addEventListener('keydown', e => {
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); cur = (cur + (e.key === 'ArrowDown' ? 1 : -1) + shown.length) % Math.max(shown.length, 1); draw(); $('[aria-selected=true]', list)?.scrollIntoView({ block: 'nearest' }); }
    if (e.key === 'Enter' && shown[cur]) { pal._pushed = false; location.href = shown[cur].u; }
  });
  pal.addEventListener('click', e => { if (e.target === pal) closeDialog(pal); });
  addEventListener('keydown', e => {
    const typing = /input|textarea|select/i.test(e.target.tagName);
    if ((e.key === 'k' && (e.ctrlKey || e.metaKey)) || (e.key === '/' && !typing)) { e.preventDefault(); pal.open ? closeDialog(pal) : open(); }
  });
}

/* ---------- hero: звонок ---------- */
const forty = $('.hero .n');
const ring = () => {
  const icon = $('.app-icon');
  if (icon) { icon.classList.remove('ring'); void icon.offsetWidth; icon.classList.add('ring'); icon.addEventListener('animationend', () => icon.classList.remove('ring'), { once: true }); }
  forty.classList.remove('spin'); void forty.offsetWidth; forty.classList.add('spin');
  const blobs = $$('.art .blob');
  const home = blobs.map(b => b.dataset.current || b.dataset.shape);
  blobs.forEach(b => { b.dataset.hold = '1'; morphTo(b, 'burst', 600); });
  setTimeout(() => blobs.forEach((b, i) => { delete b.dataset.hold; morphTo(b, home[i], 900); }), 1500);
  buzz([30, 40, 30]); toast('Звонок. Пара закончилась.');
};
forty?.addEventListener('click', ring);
forty?.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); ring(); } });

/* ---------- возврат на страницу из архива ---------- */
goHash();
