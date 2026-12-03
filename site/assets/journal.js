function preference(key, value) {
  try {
    if (value === undefined) return localStorage.getItem(key);
    localStorage.setItem(key, value);
  } catch { /* Pages also work when storage is unavailable. */ }
}
const mode = document.querySelector('select[data-mode]');
if (mode) {
  mode.value = preference('journal-mode') || 'auto';
  const apply = () => { document.documentElement.dataset.mode = mode.value; };
  apply();
  mode.addEventListener('change', () => { preference('journal-mode', mode.value); apply(); });
}
for (const link of document.querySelectorAll('[data-language]')) {
  link.search = location.search;
  link.hash = location.hash;
  link.addEventListener('click', () => preference('journal-language', link.dataset.language));
}
document.addEventListener('keydown', event => {
  if (event.key !== 'Escape') return;
  for (const details of document.querySelectorAll('header details[open]')) {
    details.open = false;
    details.querySelector('summary').focus();
  }
});
const themes = document.querySelector('[data-themes]');
if (themes) {
  const buttons = [...themes.querySelectorAll('[data-palette]')];
  const dark = themes.querySelector('[data-demo-dark]');
  let selected = buttons[0];
  function show(button) {
    selected.setAttribute('aria-pressed', 'false');
    selected = button;
    selected.setAttribute('aria-pressed', 'true');
    themes.querySelector('[data-preview]').src = dark.checked ? button.dataset.dark : button.dataset.light;
    themes.querySelector('[data-name]').textContent = button.title;
    themes.querySelector('[data-icon-preview]').src = button.dataset.icon;
  }
  for (const button of buttons) button.addEventListener('click', () => show(button));
  dark.addEventListener('change', () => show(selected));
}
for (const button of document.querySelectorAll('[data-copy]')) {
  button.addEventListener('click', async () => {
    const field = document.getElementById(button.dataset.copy);
    try { await navigator.clipboard.writeText(field.value); button.textContent = button.dataset.done; }
    catch { field.focus(); field.select(); }
  });
}
for (const filter of document.querySelectorAll('[data-filter]')) {
  const channel = document.querySelector('[data-channel]');
  const empty = document.querySelector('[data-empty]');
  function refresh() {
    let matches = 0;
    const term = filter.value.trim().toLowerCase();
    for (const row of document.querySelectorAll('[data-search]')) {
      const value = row.dataset.search.toLowerCase();
      row.hidden = !value.includes(term) || Boolean(channel?.value && !value.split(' ').includes(channel.value));
      if (!row.hidden) matches++;
    }
    if (empty) empty.hidden = matches !== 0;
    for (const album of document.querySelectorAll('details:has(.shots)')) {
      album.open = Boolean(term && album.querySelector('[data-search]:not([hidden])'));
    }
  }
  filter.addEventListener('input', refresh);
  channel?.addEventListener('change', refresh);
}

const updateHint = document.querySelector('[data-tag][data-pending]');
if (updateHint) {
  const query = new URLSearchParams(location.search);
  const tag = query.get('version') || '';
  const parts = /^v(\d+)\.(\d+)\.(\d+)$/.exec(tag);
  const current = /^v(\d+)\.(\d+)\.(\d+)$/.exec(updateHint.dataset.tag);
  if (query.get('from') === 'app' && parts && current) {
    const difference = parts.slice(1).map((n,i) => Number(n) - Number(current[i+1])).find(Boolean);
    if (difference > 0) {
      updateHint.append(document.createElement('br'), tag + ' · ' + updateHint.dataset.pending);
      for (const link of document.querySelectorAll('a[href$=".apk"],a[href$=".ipa"]')) link.hidden = true;
    }
  }
}

const viewer = document.querySelector('[data-viewer]');
if (viewer?.showModal) {
  let source, group, index;
  const paint = () => {
    const anchor = group[index];
    const label = anchor.querySelector('img').alt;
    const image = viewer.querySelector('img');
    image.src = anchor.href;
    image.alt = label;
    viewer.querySelector('figcaption').textContent = label;
    viewer.querySelector('[data-step="-1"]').disabled = index === 0;
    viewer.querySelector('[data-step="1"]').disabled = index === group.length-1;
  };
  document.addEventListener('click', event => {
    const link = event.target.closest('[data-zoom]');
    if (!link || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    source = link;
    const scope = link.closest('.shots') || link.closest('section');
    group = [...scope.querySelectorAll('[data-zoom]')].filter(a=>a.getClientRects().length);
    index = group.indexOf(link);
    paint();
    viewer.showModal();
  });
  for (const button of viewer.querySelectorAll('[data-step]')) button.onclick = () => {
    index += Number(button.dataset.step);
    paint();
  };
  viewer.addEventListener('close', () => source?.focus({preventScroll:true}));
}

const handoff = document.querySelector('.handoff');
if (handoff) {
  const field = handoff.querySelector('input');
  const base = field.value;
  function updateHandoff() {
    const id = location.hash.slice(1);
    const step = ['classic','first','ipa','update'].includes(id) && document.getElementById(id) ? id : '';
    field.value = base+(step ? '#'+step : '');
    handoff.querySelector('img').src = base+'qr'+(step ? '-'+step : '')+'.png';
  }
  updateHandoff();
  window.addEventListener('hashchange', updateHandoff);
}
