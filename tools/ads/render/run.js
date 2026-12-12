// node run.js scenes.js outdir [name]
const http = require('http'), fs = require('fs'), path = require('path');
const { chromium } = require('playwright');
const scenes = require(path.resolve(process.argv[2]));
const out = process.argv[3]; const only = process.argv[4];
const root = __dirname;
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]);
  if (p === '/') p = '/index.html';
  const f = path.join(root, p);
  if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'Content-Type': f.endsWith('.js') ? 'text/javascript' : 'text/html' });
  fs.createReadStream(f).pipe(r);
}).listen(8765);
(async () => {
  const b = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  fs.mkdirSync(out, { recursive: true });
  for (const [name, sc] of Object.entries(scenes)) {
    if (only && !only.split(',').includes(name)) continue;
    if (process.env.SMALL) { sc.w = 960; sc.h = 540; }
    const pg = await b.newPage({ viewport: { width: sc.w || 1920, height: sc.h || 1080 } });
    pg.on('console', m => { if (m.type() === 'error') console.log(name, m.text()); });
    pg.on('pageerror', e => console.log(name, 'ERR', e.message));
    await pg.addInitScript(s => { window.SCENE = s; }, sc);
    await pg.goto('http://localhost:8765/');
    await pg.waitForFunction('window.DONE === true', null, { timeout: 180000 });
    await pg.locator('canvas').screenshot({ path: path.join(out, name + '.png') });
    console.log('ok', name);
    await pg.close();
  }
  await b.close(); srv.close();
})();
