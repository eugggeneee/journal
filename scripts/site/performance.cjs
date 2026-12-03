// CDP собирает LCP и CLS до первого действия посетителя, с пустым кешем.
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');

async function measure(browser, base, directory) {
  const summary = {};
  for (const route of ['ru/','bel/help/windows/','en/gallery/']) {
    const runs = [];
    for (let i = 0; i < 3; i++) {
      const context = await browser.newContext({viewport:{width:390,height:844},isMobile:true});
      const page = await context.newPage();
      const session = await context.newCDPSession(page);
      await session.send('Network.enable');
      await session.send('Network.emulateNetworkConditions', {
        offline:false,latency:80,downloadThroughput:200000,uploadThroughput:90000,
      });
      await page.addInitScript(() => {
        window.journalVitals = {lcp:0,cls:0};
        new PerformanceObserver(list => {
          for (const entry of list.getEntries()) window.journalVitals.lcp = entry.startTime;
        }).observe({type:'largest-contentful-paint',buffered:true});
        new PerformanceObserver(list => {
          for (const entry of list.getEntries()) if (!entry.hadRecentInput) window.journalVitals.cls += entry.value;
        }).observe({type:'layout-shift',buffered:true});
      });
      await page.goto(base+route,{waitUntil:'networkidle'});
      runs.push(await page.evaluate(() => {
        const resources = performance.getEntriesByType('resource');
        const nav = performance.getEntriesByType('navigation')[0];
        return {...window.journalVitals,bytes:nav.transferSize+resources.reduce((n,r)=>n+r.transferSize,0),
          beforePaint:resources.filter(r=>r.startTime<=window.journalVitals.lcp).map(r=>new URL(r.name).pathname)};
      }));
      await context.close();
    }
    const median = key => runs.map(r=>r[key]).sort((a,b)=>a-b)[1];
    summary[route] = {lcp:median('lcp'),cls:median('cls'),bytes:median('bytes'),runs};
  }
  await fs.writeFile(directory+'/performance.json',JSON.stringify(summary,null,2));
  for (const [route,stats] of Object.entries(summary)) {
    console.log(route+' LCP '+Math.round(stats.lcp)+' ms, CLS '+stats.cls+', '+stats.bytes+' bytes');
    assert.ok(stats.lcp>0 && stats.lcp<=2500 && stats.cls<=0.1,'Performance budget: '+route);
  }
}

module.exports = {measure};
