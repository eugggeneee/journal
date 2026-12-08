// Проверка реального Pages-артефакта под префиксом /journal/.
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const http = require('node:http');
const { gzipSync } = require('node:zlib');
const { chromium, firefox, webkit } = require('playwright');

async function preview(root) {
  const mime = { '.html':'text/html; charset=utf-8', '.js':'text/javascript', '.css':'text/css',
    '.woff2':'font/woff2', '.woff':'font/woff', '.txt':'text/plain', '.webp':'image/webp', '.png':'image/png', '.json':'application/json' };
  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, 'http://localhost');
      if (!url.pathname.startsWith('/journal/')) throw new Error('prefix');
      let file = path.resolve(root, '.' + decodeURIComponent(url.pathname.slice(8)));
      if (!file.startsWith(root + path.sep) && file !== root) throw new Error('outside build');
      if (url.pathname.endsWith('/')) file = path.join(file, 'index.html');
      const body = await fs.readFile(file);
      if (/\.(html|css|js|json)$/.test(file) && /\bgzip\b/.test(req.headers['accept-encoding'] || '')) {
        res.writeHead(200, { 'Content-Type':mime[path.extname(file)], 'Content-Encoding':'gzip', Vary:'Accept-Encoding' });
        res.end(gzipSync(body));
        return;
      }
      res.writeHead(200, { 'Content-Type':mime[path.extname(file)] || 'application/octet-stream' });
      res.end(body);
    } catch {
      res.writeHead(404, { 'Content-Type':'text/html; charset=utf-8' });
      res.end(await fs.readFile(path.join(root,'404.html')));
    }
  });
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
  return server;
}

async function run() {
  const root = path.resolve(process.argv[2]);
  const captures = path.resolve(process.argv[3]);
  await fs.mkdir(captures, { recursive:true });
  const data = JSON.parse(await fs.readFile(path.join(root,'build.json'),'utf8'));
  const server = await preview(root);
  const base = 'http://127.0.0.1:' + server.address().port + '/journal/';
  try {
    const engines = process.env.BROWSER_ENGINES
      ? process.env.BROWSER_ENGINES.split(',').map(name => ({ chromium, firefox, webkit }[name.trim()])).filter(Boolean)
      : [chromium, firefox, webkit];
    for (const engine of engines) {
      const browser = await engine.launch();
      try {
        const page = await browser.newPage({ locale:'ru-RU' });
        page.setDefaultTimeout(30000);
        page.setDefaultNavigationTimeout(30000);
        const errors = [];
        page.on('pageerror', e => errors.push(e.message));
        await page.goto(base);
        assert.equal(await page.locator('html').getAttribute('lang'),'ru');

        // Одна страница установки принимает параметры платформы и канала.
        if (data.channels.stable) {
          await page.goto(base+'install/?platform=ios&from=app&version=v999.0.0#update');
          assert.ok((await page.locator('#update').textContent()).includes('v999.0.0'));
        }
        for (const old of ['ru/','bel/','en/','ios/','android/','feedback/','privacy/','gallery/']) {
          const response = await page.goto(base+old);
          assert.equal(response.status(), 404, old+' must not be a legacy page');
        }

        // поиск и лайтбокс
        await page.goto(base+'releases/');
        await page.locator('[data-filter]').fill('no-such-release');
        assert.ok(await page.locator('[data-empty]').isVisible());
        // активный пункт меню и лайтбокс на главной
        await page.goto(base);
        assert.equal(await page.locator('.dock a, .pill a').count(), 8, 'menu must keep exactly four sections');
        const activeNav = page.locator('.pill a[aria-current="page"]');
        if (await activeNav.isVisible()) {
          assert.equal(await activeNav.innerText(), 'Главная');
          assert.ok(await activeNav.evaluate(el => getComputedStyle(el).backgroundColor !== 'rgba(0, 0, 0, 0)'));
        }
        const firstImage = page.locator('.rail [data-zoom]').first();
        await firstImage.scrollIntoViewIfNeeded();
        await firstImage.click();
        await page.locator('dialog[open]').waitFor();
        assert.equal(await page.locator('[data-original]').getAttribute('href'), await firstImage.evaluate(a => a.href));
        await page.keyboard.press('Escape');
        assert.ok(await firstImage.evaluate(e => document.activeElement === e));

        // палитра перекрашивает сайт, режим переключается
        await page.goto(base);
        assert.equal(await page.locator('.brand').innerText(), 'Journal');
        assert.equal(await page.locator('.brand-mark img').count(), 1);
        assert.ok(await page.locator('.app-icon img').getAttribute('data-l'));
        assert.equal(await page.locator('[data-phone-carousel]').count(), 0);
        assert.equal(await page.locator('a[href*="gallery/"]').count(), 0, 'removed screens page must not be linked');
        assert.equal(await page.locator('[data-theme-card]:visible').count(), 2);
        const hue = () => page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--h'));
        const before = await hue();
        await page.locator('[data-open-sheet]').first().click();
        assert.equal(await page.locator('.sheet [data-palette]').count(), 0);
        await page.locator('.sheet [data-random-palette]').click();
        await page.waitForFunction(previous => getComputedStyle(document.documentElement).getPropertyValue('--h').trim() !== previous, before);
        assert.notEqual(await hue(), before);
        assert.equal(await page.locator('[data-theme-card]:visible').count(), 1);
        assert.doesNotMatch(await page.locator('[data-theme-panel]').getAttribute('class'), /is-standard/);
        await page.locator('.sheet [data-mode-set=dark]').click();
        await page.waitForFunction(() => document.documentElement.getAttribute('data-mode') === 'dark');
        assert.equal(await page.locator('html').getAttribute('data-mode'),'dark');
        for (const width of [320, 1440]) {
          await page.setViewportSize({width, height:850});
          if (width === 320) {
            const tops = await page.locator('.sheet [data-mode-set]').evaluateAll(buttons => buttons.map(b => b.offsetTop));
            assert.equal(new Set(tops).size, 1, 'appearance modes must share one row on mobile');
          }
          assert.ok(await page.locator('[data-theme-card]:visible img').evaluate(img => {
            const photo = img.getBoundingClientRect();
            const panel = img.closest('[data-theme-panel]').getBoundingClientRect();
            return photo.top >= panel.top && photo.bottom <= panel.bottom && photo.right <= panel.right && photo.left >= panel.left;
          }), 'theme preview must fit inside the panel at ' + width);
        }
        await page.locator('.sheet [data-close]').click();
        // The visible restore action returns the standard two-card presentation.
        await page.locator('[data-reset-palette]:visible').first().click();
        await page.waitForFunction(() => document.querySelectorAll('[data-theme-card]:not([hidden])').length === 2);
        assert.equal(await page.locator('[data-theme-card]:visible').count(), 2);
        assert.match(await page.locator('[data-theme-panel]').getAttribute('class'), /is-standard/);
        await page.locator('[data-random-palette]').first().click();
        await page.evaluate(() => {
          localStorage.setItem('journal-palette', 'default');
          localStorage.removeItem('journal-hue');
        });

        // командная палитра
        await page.goto(base + '?qa-reset=' + Date.now(), { waitUntil: 'networkidle' });
        await page.locator('[data-reset-palette]:visible').first().click();
        await page.waitForFunction(() => document.querySelector('[data-theme-panel]')?.classList.contains('is-standard'));
        await page.keyboard.press('/');
        await page.locator('[data-palette-dialog] input').fill('apk');
        assert.ok(await page.locator('[data-palette-dialog] li a').first().isVisible());
        await page.keyboard.press('Escape');

        // страница 404 и отсутствие горизонтальной прокрутки
        await page.goto(base+'test-missing/');
        await page.locator('text=4:04').waitFor();
        for (const route of ['','install/','releases/','help/']) {
          for (const width of [320,360,390,430,768,1024,1440,1920]) {
            await page.setViewportSize({width,height:850});
            await page.goto(base+route);
            await page.evaluate(() => document.fonts.ready);
            assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), engine.name()+' overflow '+route+' at '+width);
          if (!route && width === 390) {
            assert.equal(await page.locator('.dock').evaluate(el => getComputedStyle(el).boxShadow), 'none', 'mobile dock must not cast a light shadow');
            assert.match(await page.locator('meta[name="viewport"]').getAttribute('content'), /interactive-widget=resizes-content/);
            assert.equal(await page.locator('.phone-pic img').getAttribute('fetchpriority'), 'high', 'hero frame is the LCP image');
            assert.match(await page.locator('.phone-pic img').getAttribute('srcset'), /\/journal\/assets\/hero-home-light-/);
            assert.equal(await page.locator('.dock a').count(), 4);
            assert.ok(await page.locator('link[rel="manifest"]').count());
          }
            if (engine === chromium && !route) await page.screenshot({path:path.join(captures,'cover-'+width+'.png')});
          }
        }
        await page.setViewportSize({width:844,height:390});
        await page.goto(base+'install/');
        await page.locator('html').evaluate(el => el.style.fontSize='200%');
        assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'landscape large text');
        await page.setViewportSize({width:1280,height:850});

        // каждый канал и платформа дают свои файлы
        for (const platform of ['ios','android']) {
          for (const [channel,release] of Object.entries(data.channels)) {
            await page.goto(base+'install/?platform='+platform+'&channel='+channel);
            const ext = platform === 'ios' ? '.ipa' : '.apk';
            const links = page.locator('[data-platform="'+platform+'"][data-channel="'+channel+'"] a[href$="'+ext+'"]:visible');
            if (!release.assets[platform]) { assert.equal(await links.count(),0); continue; }
            const url = await links.first().getAttribute('href');
            assert.equal(url.includes('-beta.'),channel === 'beta');
            assert.equal(new URL(url).hostname,'github.com');
          }
        }

        // зашифрованное обращение
        await page.goto(base+'help/#feedback');
        await page.locator('[name=message]').fill('Journal synthetic delivery check');
        await page.locator('button[type=submit]').click();
        await page.locator('[data-next]:visible').waitFor();
        assert.match(await page.locator('[data-envelope]').inputValue(),/^Journal\/1 /);
        const outgoing = await page.locator('[data-issue]').getAttribute('href');
        assert.ok(!decodeURIComponent(outgoing).includes('synthetic'));
        if (engine === chromium) await fs.writeFile(path.join(captures,'test-envelope.txt'),await page.locator('[data-envelope]').inputValue());
        await page.locator('[name=message]').fill('Journal QA. '.repeat(460));
        await page.locator('button[type=submit]').click();
        await page.locator('[data-next]:visible').waitFor();
        assert.equal(new URL(await page.locator('[data-issue]').getAttribute('href')).searchParams.has('body'),false);
        assert.ok((await page.locator('[data-envelope]').inputValue()).length > 5700);
        await page.locator('form[data-feedback]').evaluate(form => { form.dataset.key='invalid'; });
        await page.locator('button[type=submit]').click();
        await page.locator('[data-next]').waitFor({state:'hidden'});
        assert.match(await page.locator('[role=status]').innerText(),/Шифрование не удалось/);

        // без JavaScript все ссылки на файлы и ответы остаются в HTML
        const plain = await browser.newPage({javaScriptEnabled:false});
        await plain.goto(base+'install/');
        assert.ok(await plain.locator('a[href$=".ipa"]').count() >= (data.channels.stable?.assets.ios ? 1 : 0));
        await plain.goto(base+'help/');
        assert.ok(await plain.locator('details#refresh').count() === 1);
        assert.deepEqual(errors,[]);
        if (engine === chromium) await require('./performance.cjs').measure(browser,base,captures);
        console.log(engine.name()+': размеры, канонические маршруты, палитры, поиск, установка, шифрование и HTML без JavaScript прошли');
      } finally { await browser.close(); }
    }
  } finally { server.close(); }
}
run().catch(err => { console.error(err); process.exitCode=1; });
