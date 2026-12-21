/* Поиск остаётся в браузере. Единственный сохранённый параметр — выбранная тема. */
(() => {
  'use strict';
  const doc = document;
  const root = doc.documentElement;
  root.classList.add('js');

  const themeButton = doc.querySelector('[data-theme-toggle]');
  const darkQuery = window.matchMedia('(prefers-color-scheme: dark)');
  const themeKey = 'journal-docs.theme';
  const themes = new Set(['light', 'dark']);
  let theme = null;
  try { theme = localStorage.getItem(themeKey); } catch { /* Хранилище необязательно. */ }
  function applyTheme() {
    if (themes.has(theme)) root.dataset.theme = theme;
    else delete root.dataset.theme;
    const dark = themes.has(theme) ? theme === 'dark' : darkQuery.matches;
    if (themeButton) {
      themeButton.setAttribute('aria-pressed', String(dark));
      themeButton.setAttribute('aria-label', 'Тёмная тема');
      themeButton.title = dark ? 'Включить светлую тему' : 'Включить тёмную тему';
    }
  }
  applyTheme();
  darkQuery.addEventListener('change', applyTheme);
  themeButton?.addEventListener('click', () => {
    theme = (themes.has(theme) ? theme === 'dark' : darkQuery.matches) ? 'light' : 'dark';
    applyTheme();
    try { localStorage.setItem(themeKey, theme); } catch { /* Действует на текущей странице. */ }
  });
  window.addEventListener('storage', (event) => {
    if (event.key === themeKey || event.key === null) {
      theme = event.newValue;
      applyTheme();
    }
  });

  // В узком окне оглавление раскрывается в потоке, не перекрывая документ.
  const menuButton = doc.querySelector('[data-menu-toggle]');
  const rail = doc.querySelector('.rail');
  const compact = window.matchMedia('(max-width: 800px)');
  let menuScroll = null;
  function setMenu(open, restore = false) {
    if (!rail || !menuButton) return;
    if (open) menuScroll = { top: window.scrollY, left: window.scrollX };
    rail.toggleAttribute('data-open', open);
    menuButton.setAttribute('aria-expanded', String(open));
    if (!open) {
      if (restore) {
        menuButton.focus({ preventScroll: true });
        if (menuScroll) window.scrollTo({ ...menuScroll, behavior: 'instant' });
      }
      menuScroll = null;
    }
  }
  if (menuButton && rail) {
    rail.id ||= 'docs-navigation';
    menuButton.setAttribute('aria-controls', rail.id);
    menuButton.setAttribute('aria-expanded', 'false');
    menuButton.addEventListener('click', () => {
      const open = !rail.hasAttribute('data-open');
      setMenu(open, !open);
      if (open) rail.querySelector('a[href]')?.focus();
    });
    rail.addEventListener('keydown', (event) => {
      if (event.key === 'Escape' && compact.matches) {
        event.preventDefault();
        setMenu(false, true);
      }
    });
    rail.addEventListener('click', (event) => {
      if (compact.matches && event.target.closest('a[href]')) setMenu(false);
    });
    compact.addEventListener('change', () => setMenu(false));
  }

  // Полноценные таблицы можно пролистать внутри колонки вместо всей страницы.
  for (const table of doc.querySelectorAll('.content table')) {
    if (table.parentElement?.matches('.table-scroll,.table-wrap')) continue;
    const wrap = doc.createElement('div');
    wrap.className = 'table-scroll';
    table.before(wrap);
    wrap.append(table);
    const resize = () => {
      if (wrap.scrollWidth > wrap.clientWidth + 2) {
        wrap.tabIndex = 0;
        wrap.setAttribute('role', 'region');
        wrap.setAttribute('aria-label', table.caption?.textContent.trim() || 'Таблица с горизонтальной прокруткой');
      } else {
        wrap.removeAttribute('tabindex');
        wrap.removeAttribute('role');
        wrap.removeAttribute('aria-label');
      }
    };
    resize();
    if ('ResizeObserver' in window) new ResizeObserver(resize).observe(wrap);
  }

  const field = doc.querySelector('[data-search]');
  const results = doc.querySelector('[data-results]');
  if (!field || !results) return;
  const form = field.closest('form');
  const region = field.closest('.search,.search-box,.search-wrap,form') || field.parentElement;
  const rootPath = root.dataset.root || './';
  const base = new URL(rootPath.endsWith('/') ? rootPath : rootPath + '/', location.href);
  const normalize = (v) => String(v ?? '').toLocaleLowerCase('ru').replace(/ё/g, 'е').normalize('NFKC');
  const tokens = (v) => normalize(v).match(/[\p{L}\p{N}]+/gu) || [];
  const status = doc.createElement('span');
  status.className = 'sr-only';
  status.setAttribute('role', 'status');
  status.setAttribute('aria-live', 'polite');
  region.append(status);
  results.id ||= 'docs-search-results';
  field.setAttribute('aria-controls', results.id);
  if (!field.hasAttribute('aria-label') && !field.labels?.length) field.setAttribute('aria-label', 'Поиск по документации');
  field.setAttribute('autocomplete', 'off');
  let load = null;
  let revision = 0;

  function href(value) {
    if (typeof value !== 'string' || !value.trim()) return null;
    let url;
    try { url = new URL(value, base); } catch { return null; }
    if (!['http:', 'https:'].includes(url.protocol) || url.origin !== base.origin || !url.pathname.startsWith(base.pathname)) return null;
    return url.href;
  }
  function index() {
    if (load) return load;
    load = fetch(new URL('search-index.json', base), { credentials: 'same-origin' })
      .then((r) => { if (!r.ok) throw new Error('index unavailable'); return r.json(); })
      .then((raw) => {
        const pages = Array.isArray(raw) ? raw : raw.pages;
        if (!Array.isArray(pages)) throw new Error('invalid index');
        return pages.flatMap((page) => {
          const url = href(page.url ?? page.href ?? page.path);
          if (!page.title || !url) return [];
          const summary = page.summary || page.description || page.excerpt || '';
          const body = page.body || page.text || page.content || '';
          const section = page.section || page.group || '';
          return [{ title: String(page.title), url, summary: String(summary), section: String(section),
            titleKey: normalize(page.title), shortKey: normalize([section, summary].join(' ')), bodyKey: normalize(body) }];
        });
      }).catch((err) => { load = null; throw err; });
    return load;
  }
  function hide() {
    ++revision;
    results.hidden = true;
    results.replaceChildren();
    status.textContent = '';
  }
  function note(message) {
    results.hidden = false;
    const el = doc.createElement('p');
    el.textContent = message;
    results.replaceChildren(el);
    status.textContent = message;
  }
  async function search() {
    const turn = ++revision;
    const query = field.value.trim();
    const parts = tokens(query).slice(0, 12);
    if (!parts.length) { hide(); return; }
    let entries;
    try { entries = await index(); }
    catch {
      if (turn === revision) note('Поиск не загрузился. Откройте раздел в оглавлении или повторите поиск.');
      return;
    }
    if (turn !== revision) return;
    const phrase = normalize(query);
    const scored = [];
    for (const entry of entries) {
      let score = entry.titleKey === phrase ? 60 : entry.titleKey.includes(phrase) ? 18 : 0;
      let ok = true;
      for (const part of parts) {
        if (entry.titleKey.includes(part)) score += 12;
        else if (entry.shortKey.includes(part)) score += 5;
        else if (entry.bodyKey.includes(part)) score += 1;
        else { ok = false; break; }
      }
      if (ok) scored.push({ entry, score });
    }
    scored.sort((a, b) => b.score - a.score || a.entry.title.localeCompare(b.entry.title, 'ru'));
    if (!scored.length) { note('Ничего не найдено. Попробуйте другое слово, например «расписание».'); return; }
    const fragment = doc.createDocumentFragment();
    for (const { entry } of scored.slice(0, 12)) {
      const link = doc.createElement('a');
      link.href = entry.url;
      const title = doc.createElement('strong');
      title.textContent = entry.title;
      link.append(title);
      const label = entry.section || entry.summary;
      if (label && label !== entry.title) {
        const sub = doc.createElement('small');
        sub.textContent = label;
        link.append(sub);
      }
      if (results.matches('ul,ol')) {
        const li = doc.createElement('li');
        li.append(link); fragment.append(li);
      } else fragment.append(link);
    }
    results.replaceChildren(fragment);
    results.hidden = false;
    status.textContent = scored.length > 12 ? 'Показаны первые 12 результатов' : 'Результатов: ' + scored.length;
  }
  hide();
  field.addEventListener('input', search);
  field.addEventListener('focus', () => { if (field.value.trim()) search(); });
  field.addEventListener('keydown', (event) => {
    if (event.isComposing) return;
    if (event.key === 'ArrowDown' && !results.hidden) {
      const first = results.querySelector('a');
      if (first) { event.preventDefault(); first.focus(); }
    } else if (event.key === 'Escape') { event.preventDefault(); hide(); }
    else if (event.key === 'Enter' && !form && !results.hidden) {
      const first = results.querySelector('a');
      if (first) { event.preventDefault(); first.click(); }
    }
  });
  results.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') { event.preventDefault(); field.focus(); hide(); return; }
    if (!['ArrowDown', 'ArrowUp'].includes(event.key)) return;
    const links = Array.from(results.querySelectorAll('a'));
    const i = links.indexOf(doc.activeElement);
    if (i < 0) return;
    event.preventDefault();
    if (!i && event.key === 'ArrowUp') field.focus();
    else links[Math.min(links.length - 1, i + (event.key === 'ArrowDown' ? 1 : -1))].focus();
  });
  form?.addEventListener('submit', (event) => {
    event.preventDefault();
    if (!results.hidden) results.querySelector('a')?.click();
    else search();
  });
  function within(target) { return target && (region.contains(target) || results.contains(target)); }
  doc.addEventListener('focusin', (event) => { if (!within(event.target)) hide(); });
  doc.addEventListener('pointerdown', (event) => { if (!within(event.target)) hide(); });
  doc.addEventListener('keydown', (event) => {
    if (event.defaultPrevented || event.isComposing || event.altKey || event.ctrlKey || event.metaKey ||
        event.target.closest('input,textarea,select,[contenteditable="true"]')) return;
    if (event.key === '/') { event.preventDefault(); field.focus(); }
  });
})();
