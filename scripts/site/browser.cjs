// Проверка реального Pages-артефакта под префиксом /journal/.
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const http = require('node:http');
const { chromium, firefox, webkit } = require('playwright');

async function preview(root) {
  const mime = { '.html':'text/html; charset=utf-8', '.js':'text/javascript', '.css':'text/css',
    '.woff2':'font/woff2', '.webp':'image/webp', '.png':'image/png', '.json':'application/json' };
  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, 'http://localhost');
      if (!url.pathname.startsWith('/journal/')) throw new Error('prefix');
      let file = path.resolve(root, '.' + decodeURIComponent(url.pathname.slice(8)));
      if (!file.startsWith(root + path.sep) && file !== root) throw new Error('outside build');
      if (url.pathname.endsWith('/')) file = path.join(file, 'index.html');
      const body = await fs.readFile(file);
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
    for (const engine of [chromium, firefox, webkit]) {
      const browser = await engine.launch();
      try {
        const page = await browser.newPage({ locale:'be-BY', reducedMotion:'reduce' });
        const errors = [];
        page.on('pageerror', e => errors.push(e.message));
        await page.goto(base);
        await page.waitForURL('**/bel/');
        for (const [locale, slug] of [['ru-RU','ru'],['en-GB','en'],['de-DE','en']]) {
          const other = await browser.newContext({locale});
          const localized = await other.newPage();
          await localized.goto(base);
          await localized.waitForURL('**/'+slug+'/');
          await other.close();
        }
        if (data.channels.stable) {
          await page.goto(base+'ru/ios/?from=app&version=v999.0.0#update');
          assert.ok((await page.locator('#update').textContent()).includes('v999.0.0'));
          await page.locator('footer [data-language="bel"]').click();
          await page.waitForURL('**/bel/ios/?from=app&version=v999.0.0#update');
          await page.goto(base);
          await page.waitForURL('**/bel/');
        }
        await page.goto(base+'en/releases/');
        await page.locator('[data-filter]').fill('no-such-release');
        assert.ok(await page.locator('[data-empty]').isVisible());
        await page.goto(base+'en/gallery/');
        await page.locator('[data-filter]').fill('timetable');
        const firstImage = page.locator('[data-zoom]:visible').first();
        await firstImage.click();
        await page.locator('dialog[open]').waitFor();
        await page.keyboard.press('Escape');
        assert.ok(await firstImage.evaluate(e => document.activeElement === e));
        await page.goto(base+'bel/test-missing/');
        await page.locator('[data-locale="bel"]:visible').waitFor();
        await page.setViewportSize({width:844,height:390});
        await page.goto(base+'bel/ios/');
        await page.locator('html').evaluate(el => el.style.fontSize='200%');
        assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'landscape large text');
        await page.setViewportSize({width:320,height:740});
        for (const lang of ['ru','bel','en']) {
          for (const route of ['','ios/','android/','help/windows/','releases/','gallery/','feedback/']) {
            await page.goto(base+lang+'/'+route);
            const fits = await page.evaluate(()=>{
              document.documentElement.style.fontSize = '200%';
              return document.documentElement.scrollWidth <= innerWidth;
            });
            assert.ok(fits,'320px, 200% text: '+lang+'/'+route);
          }
        }
        await page.locator('select[data-mode]').selectOption('dark');
        assert.equal(await page.locator('html').getAttribute('data-mode'),'dark');
        await page.locator('select[data-mode]').selectOption('auto');
        for (const width of [320,360,390,430,768,1024,1440,1920]) {
          await page.setViewportSize({width,height:850});
          const lang = width === 360 ? 'en' : width === 768 ? 'bel' : 'ru';
          await page.goto(base + lang + '/');
          await page.evaluate(() => document.fonts.ready);
          assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), engine.name() + ' overflow at ' + width);
          if (engine === chromium) await page.screenshot({path:path.join(captures,'cover-'+width+'-'+lang+'.png')});
        }
        await page.locator('[data-palette]').last().click();
        assert.equal(await page.locator('[data-palette]').last().getAttribute('aria-pressed'),'true');
        await page.locator('[data-demo-dark]').check();
        assert.match(await page.locator('[data-preview]').getAttribute('src'),/dark/);
        for (const platform of ['ios','android']) {
          for (const [channel,release] of Object.entries(data.channels)) {
            const suffix = channel === 'beta' ? 'beta/' : '';
            await page.goto(base + 'ru/'+platform+'/'+suffix);
            const ext = platform === 'ios' ? '.ipa' : '.apk';
            if (!release.assets[platform]) {
              assert.equal(await page.locator('a[href$="'+ext+'"]').count(),0);
              continue;
            }
            const url = await page.locator('a[href$="'+ext+'"]').first().getAttribute('href');
            assert.equal(url.includes('-beta.'),Boolean(suffix));
            assert.equal(new URL(url).hostname,'github.com');
            assert.equal(await page.locator('.handoff img').count(),1);
          }
        }
        await page.goto(base+'en/feedback/');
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
        assert.match(await page.locator('[role=status]').innerText(),/Encryption failed/);
        const plain = await browser.newPage({javaScriptEnabled:false});
        await plain.goto(base+'bel/ios/');
        assert.equal(await plain.locator('a[href$=".ipa"]').count(),data.channels.stable?.assets.ios ? 1 : 0);
        assert.deepEqual(errors,[]);
        if (engine === chromium) await require('./performance.cjs').measure(browser,base,captures);
        console.log(engine.name()+': размеры, языки, темы, четыре установки, шифрование и HTML без JavaScript прошли');
      } finally { await browser.close(); }
    }
  } finally { server.close(); }
}
run().catch(err => { console.error(err); process.exitCode=1; });
