function preference(key, value) {
  try {
    if (value === undefined) return localStorage.getItem(key);
    localStorage.setItem(key, value);
  } catch { /* Pages also work when storage is unavailable. */ }
}
const mode = document.querySelector('[data-mode]');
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
  filter.addEventListener('input', () => {
    for (const row of document.querySelectorAll('[data-search]'))
      row.hidden = !row.dataset.search.toLowerCase().includes(filter.value.trim().toLowerCase());
  });
}
