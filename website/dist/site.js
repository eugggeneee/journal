'use strict';

const repo = 'https://github.com/eugggeneee/journal';
const gallery = 'https://raw.githubusercontent.com/eugggeneee/journal/ee743bb7f187c10712f15f4766e5807342619379/pack/stable/ios';
const media = matchMedia('(prefers-color-scheme: dark)');
const root = document.documentElement;
const themeSwitch = document.querySelector('.theme');

function savedTheme() {
  try {
    const value = localStorage.getItem('journal-theme');
    return value === 'light' || value === 'dark' ? value : 'system';
  } catch { return 'system'; }
}

function applyTheme(mode) {
  const resolved = mode === 'system' ? (media.matches ? 'dark' : 'light') : mode;
  root.dataset.theme = mode;
  if (themeSwitch) {
    themeSwitch.setAttribute('aria-pressed', String(resolved === 'dark'));
    const next = resolved === 'dark' ? 'светлую' : 'тёмную';
    themeSwitch.setAttribute('aria-label', 'Включить ' + next + ' тему');
    themeSwitch.title = themeSwitch.getAttribute('aria-label');
  }
  for (const img of document.querySelectorAll('img[data-shot]')) {
    const kind = img.dataset.shot;
    if (!/^(home-default|schedule|grades)$/.test(kind)) continue;
    const frame = img.closest('picture');
    if (frame) frame.querySelector('source')?.remove();
    img.onerror = () => {
      img.onerror = null;
      img.src = 'assets/' + kind + '-' + resolved + '.webp';
    };
    img.src = gallery + '/' + resolved + '/' + kind + '-framed-' + resolved + '.webp';
  }
}

themeSwitch?.addEventListener('click', () => {
  const current = root.dataset.theme === 'system'
    ? (media.matches ? 'dark' : 'light') : root.dataset.theme;
  const next = current === 'dark' ? 'light' : 'dark';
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
if (alt && location.origin === 'https://eugggeneee.github.io' && location.pathname.startsWith('/journal/')) {
  const field = document.getElementById('altstore-url');
  const status = document.querySelector('[data-alt-status]');
  fetch(endpoint).then(response => response.ok ? response.json() : null).then(source => {
    if (!source?.apps?.some(app => app.bundleIdentifier === 'eugggeneee.journal' && app.versions?.length)) return;
    field.value = endpoint;
    document.querySelector('[data-copy="altstore-url"]').disabled = false;
    alt.disabled = false;
    alt.addEventListener('click', () => location.href = 'altstore-classic://source?url=' + encodeURIComponent(endpoint));
    status.textContent = 'Источник содержит только стабильные версии Journal.';
  }).catch(() => {});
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
      const [name, description] = descriptions[key];
      for (const pick of picks) pick.setAttribute('aria-pressed', String(pick === button));
      feature.querySelector('[data-feature-title]').textContent = name;
      feature.querySelector('[data-feature-copy]').textContent = description;
      featuredImg.dataset.shot = key;
      featuredImg.alt = name + ' Journal';
      applyTheme(root.dataset.theme);
      if (!matchMedia('(prefers-reduced-motion: reduce)').matches && Element.prototype.animate) {
        motion?.cancel();
        motion = feature.querySelector('.feature-display').animate([
          {transform:'translateY(12px) scale(.972)'}, {transform:'translateY(-2px) scale(1.007)', offset:.74}, {transform:'none'}
        ], {duration:420,easing:'cubic-bezier(.22,1,.36,1)'});
      }
    });
  }
}
