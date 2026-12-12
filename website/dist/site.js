'use strict';

const repo = 'https://github.com/eugggeneee/journal';
const media = matchMedia('(prefers-color-scheme: dark)');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
const root = document.documentElement;
const themeSwitch = document.querySelector('.theme');
const markTextures = [...document.querySelectorAll('.letter-photo[data-glyph]')];
const stageShots = [...document.querySelectorAll('img[data-shot]')];
const stableTag = /^v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?$/;
const validScene = new Set(['home-default', 'schedule', 'grades', 'absences']);
const defaultPalette = '3B5BDB';
const assetDirectory = new URL('assets/', document.baseURI);
let liveShots;
let releaseTag;

function savedTheme() {
  try {
    const value = localStorage.getItem('journal-theme');
    return value === 'light' || value === 'dark' ? value : 'system';
  } catch { return 'system'; }
}
function resolvedTheme(mode = root.dataset.theme) {
  return mode === 'system' ? (media.matches ? 'dark' : 'light') : mode;
}
function localShot(value) {
  if (typeof value !== 'string' || !/^assets\/(?:[a-z0-9_-]+\/)*[a-z0-9._-]+\.webp$/i.test(value)) return null;
  const url = new URL(value, document.baseURI);
  return url.href.startsWith(assetDirectory.href) ? url.href : null;
}
function variant(key, theme, seed) {
  if (!liveShots || liveShots.tag !== releaseTag) return null;
  const item = (palette) => liveShots.palettes?.[palette]?.[theme];
  const get = entry => typeof key === 'number' ? entry?.wordmark?.[key - 1] : entry?.screens?.[key];
  return localShot(get(item(seed))) ?? localShot(get(item(defaultPalette)));
}
function applyImages() {
  const theme = resolvedTheme();
  const seed = root.dataset.palette || defaultPalette;
  for (const img of stageShots) {
    const key = img.dataset.shot;
    if (!validScene.has(key)) continue;
    const fallback = new URL('assets/' + key + '-' + theme + '.webp', document.baseURI).href;
    const target = variant(key, theme, seed) ?? fallback;
    const source = img.closest('picture')?.querySelector('source');
    const sync = (url) => {
      if (source && source.srcset !== url) source.srcset = url;
      if (img.src !== url) img.src = url;
    };
    img.onerror = () => {
      if (img.src === target && target !== fallback) sync(fallback);
    };
    sync(target);
  }
  for (const img of markTextures) {
    if (!img.classList.contains('photo-' + theme)) continue;
    const ordinal = Number(img.dataset.glyph);
    const fallback = new URL('assets/wordmark-' + ordinal + '-' + theme + '.webp', document.baseURI).href;
    const target = variant(ordinal, theme, seed) ?? fallback;
    img.onerror = () => {
      if (img.getAttribute('href') === target && target !== fallback) img.setAttribute('href', fallback);
    };
    if (img.getAttribute('href') !== target) img.setAttribute('href', target);
  }
}
function applyTheme(mode) {
  root.dataset.theme = mode;
  themeSwitch?.setAttribute('aria-pressed', String(resolvedTheme(mode) === 'dark'));
  applyImages();
}
themeSwitch?.addEventListener('click', () => {
  const next = resolvedTheme() === 'dark' ? 'light' : 'dark';
  try { localStorage.setItem('journal-theme', next); } catch {}
  applyTheme(next);
});
media.addEventListener('change', () => {
  if (root.dataset.theme === 'system') applyTheme('system');
});
applyTheme(savedTheme());


function updateRelease(release) {
  if (release.prerelease !== false || release.draft !== false ||
      !/^v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?$/.test(release.tag_name) ||
      !Array.isArray(release.assets)) return;
  const tag = release.tag_name;
  releaseTag = tag;
  applyImages();
  const stableUrl = repo + '/releases/tag/' + tag;
  for (const node of document.querySelectorAll('[data-release],[data-release-graphic]')) node.textContent = tag.slice(1);
  for (const node of document.querySelectorAll('[data-release-link]')) node.href = stableUrl;
  for (const node of document.querySelectorAll('[data-asset]')) {
    const slug = node.dataset.asset;
    const ext = slug === 'android' ? 'apk' : 'ipa';
    const name = 'Journal-' + tag + '-' + slug + '.' + ext;
    const url = repo + '/releases/download/' + tag + '/' + name;
    node.href = release.assets.some(a => a.name === name && a.browser_download_url === url && a.state === 'uploaded')
      ? url : stableUrl;
  }
}

const api = 'https://api.github.com/repos/eugggeneee/journal/releases/latest';
const timeout = () => typeof AbortSignal.timeout === 'function' ? AbortSignal.timeout(6000) : undefined;
const getJson = (url, options = {}) => fetch(url, {signal: timeout(), ...options})
  .then(response => response.ok ? response.json() : null).catch(() => null);
(async () => {
  const live = getJson(api, {headers: {Accept: 'application/vnd.github+json'}});
  if (stageShots.length || markTextures.length) {
    getJson('gallery.json').then(value => {
      if (value?.schema !== 'journal-site-gallery/v1' || !stableTag.test(value.tag) || !value.palettes) return;
      liveShots = value;
      applyImages();
    });
  }
  const snap = await getJson('release.json');
  if (snap && /^v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?$/.test(snap.tag)) {
    const tag = snap.tag;
    updateRelease({draft:false, prerelease:false, tag_name:tag, assets:[
      {name:'Journal-'+tag+'-android.apk',browser_download_url:snap.android,state:'uploaded'},
      {name:'Journal-'+tag+'-ios.ipa',browser_download_url:snap.ios,state:'uploaded'}
    ]});
  }
  const release = await live;
  if (release) updateRelease(release);
})();

const endpoint = 'https://eugggeneee.github.io/journal/altstore.json';
const alt = document.querySelector('[data-altstore]');
if (alt) {
  const field = document.getElementById('altstore-url');
  const status = document.querySelector('[data-alt-status]');
  const copy = document.querySelector('[data-copy="altstore-url"]');
  if (field && copy) {
    field.value = endpoint;
    copy.disabled = false;
  }
  getJson('altstore.json').then(source => {
    const verified = Array.isArray(source?.apps) && source.apps.some(app =>
      app.bundleIdentifier === 'eugggeneee.journal' && Array.isArray(app.versions) && app.versions.length &&
      app.versions.every(version => stableTag.test('v' + version.version)));
    if (!verified) {
      if (status) status.textContent = 'Не удалось проверить источник. Можно скачать IPA из стабильного релиза ниже.';
      return;
    }
    alt.disabled = false;
    alt.addEventListener('click', () => location.href = 'altstore-classic://source?url=' + encodeURIComponent(endpoint));
    if (status) status.textContent = 'Источник содержит только стабильные версии Journal.';
  });
}

const obtainium = document.querySelector('[data-obtainium]');
if (obtainium) {
  const config = {
    id: 'eugggeneee.journal',
    url: repo,
    author: 'eugggeneee',
    name: 'Journal',
    additionalSettings: JSON.stringify({includePrereleases: false}),
  };
  obtainium.href = 'obtainium://app/' + encodeURIComponent(JSON.stringify(config));
}

for (const button of document.querySelectorAll('button[data-copy]')) {
  button.addEventListener('click', async () => {
    const field = document.getElementById(button.dataset.copy);
    const status = document.getElementById('copy-status');
    if (!field) return;
    try {
      await navigator.clipboard.writeText(field.value);
      button.textContent = 'Скопировано';
      if (status) status.textContent = 'Адрес скопирован';
      setTimeout(() => { button.textContent = 'Копировать'; }, 1400);
    } catch {
      field.focus();
      field.select();
      if (status) status.textContent = 'Адрес выделен. Скопируй его вручную.';
    }
  });
}

const feature = document.querySelector('.experience-visual');
if (feature) {
  const picks = [...feature.querySelectorAll('[data-feature]')];
  const featuredImg = feature.querySelector('.feature-img img');
  const descriptions = {
    schedule: ['Расписание', 'Время занятий, кабинеты, преподаватели и звонки. Ранее загруженное расписание доступно без подключения к сети.'],
    grades: ['Отметки', 'Внесённые отметки, средний балл и распределение по предметам.'],
    'home-default': ['Главная', 'Ближайшие занятия, время до звонка и сводка учебного дня.'],
  };
  let motion;
  for (const button of picks) {
    button.addEventListener('click', () => {
      if (button.getAttribute('aria-pressed') === 'true') return;
      const key = button.dataset.feature;
      if (!descriptions[key] || !featuredImg) return;
      const [name, description] = descriptions[key];
      for (const pick of picks) pick.setAttribute('aria-pressed', String(pick === button));
      feature.querySelector('[data-feature-title]').textContent = name;
      feature.querySelector('[data-feature-copy]').textContent = description;
      featuredImg.dataset.shot = key;
      featuredImg.alt = name + ' Journal';
      applyImages();
      if (!reducedMotion.matches && Element.prototype.animate) {
        motion?.cancel();
        motion = feature.querySelector('.feature-display').animate([
          {transform:'translateY(12px) scale(.972)'}, {transform:'translateY(-2px) scale(1.007)', offset:.74}, {transform:'none'}
        ], {duration:420,easing:'cubic-bezier(.22,1,.36,1)'});
      }
    });
  }
}

const seedButtons = [...document.querySelectorAll('.seed')];
const seedName = document.querySelector('[data-seed-name]');
function hexToHs(hex) {
  const [r, g, b] = [0, 2, 4].map(i => parseInt(hex.slice(i, i + 2), 16) / 255);
  const max = Math.max(r, g, b), min = Math.min(r, g, b), d = max - min, l = (max + min) / 2;
  const s = d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1));
  let h = 0;
  if (d) h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [Math.round((h * 60 + 360) % 360), s < .08 ? 4 : Math.round(Math.min(60, Math.max(30, s * 100)))];
}
for (const button of seedButtons) {
  button.addEventListener('click', () => {
    if (button.hasAttribute('data-default')) {
      delete root.dataset.seed;
      root.style.removeProperty('--h');
      root.style.removeProperty('--s');
    } else {
      const [h, s] = hexToHs(button.dataset.seed);
      root.style.setProperty('--h', h);
      root.style.setProperty('--s', s + '%');
      root.dataset.seed = '1';
    }
    root.dataset.palette = button.dataset.seed;
    applyImages();
    for (const other of seedButtons) other.setAttribute('aria-pressed', String(other === button));
    if (seedName) seedName.textContent = button.dataset.name;
  });
}

const timer = document.querySelector('[data-timer]');
if (timer) {
  const initial = 12 * 60 + 34;
  const start = Date.now();
  let interval;
  function tick() {
    const left = Math.max(0, initial - Math.floor((Date.now() - start) / 1000));
    timer.textContent = String(Math.floor(left / 60)).padStart(2, '0') + ':' + String(left % 60).padStart(2, '0');
    if (!left) clearInterval(interval);
  }
  function sync() {
    clearInterval(interval);
    if (!reducedMotion.matches && !document.hidden) {
      tick();
      if (Date.now() - start < initial * 1000) interval = setInterval(tick, 1000);
    }
  }
  document.addEventListener('visibilitychange', sync);
  reducedMotion.addEventListener('change', sync);
  sync();
}
