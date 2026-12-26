// End-to-end test in a real Chromium: the unpacked extension, its keyboard shortcut and the real helper binary.
// Usage (Linux): xvfb-run -a node run.cjs <DogearBridge binary> [folder for screenshots]
const { chromium } = require('playwright');
const { execFileSync, spawn, spawnSync } = require('child_process');
const fs = require('fs'), http = require('http'), os = require('os'), path = require('path'), assert = require('assert');

const helper = path.resolve(process.argv[2]), shots = process.argv[3];
const EXT = path.resolve(__dirname, '../src');
const key = JSON.parse(fs.readFileSync(`${EXT}/manifest.json`)).key;
const ID = [...require('crypto').createHash('sha256').update(Buffer.from(key, 'base64')).digest('hex').slice(0, 32)].map((c) => String.fromCharCode(97 + parseInt(c, 16))).join('');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'dogear-ext-'));
const profile = `${tmp}/profile`, data = `${tmp}/data`, bridge = `${data}/Bridge`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const state = () => JSON.parse(fs.readFileSync(`${bridge}/state.json`));
const until = async (what, f, ms = 8000) => { const end = Date.now() + ms; for (;;) { try { const v = await f(); if (v) return v; } catch {} if (Date.now() > end) throw new Error(`timed out: ${what}`); await sleep(50); } };

/** Speaks the native messaging protocol to the helper directly. */
function call(origin, body, length) {
  const b = Buffer.from(typeof body === 'string' ? body : JSON.stringify(body)), n = Buffer.alloc(4);
  n.writeUInt32LE(length ?? b.length);
  const r = spawnSync(helper, [origin], { input: Buffer.concat([n, b]), env: { ...process.env, DOGEAR_DATA_DIR: data } });
  return { status: r.status, reply: r.stdout.length > 4 ? JSON.parse(r.stdout.subarray(4)) : null, framed: r.stdout.length > 4 && r.stdout.readUInt32LE(0) === r.stdout.length - 4 };
}

/** The popup, over the DevTools protocol: Playwright doesn't list extension popups. Offers the few calls used below. */
class Popup {
  static async open(url) {
    const p = new Popup(); p.id = 0; p.waiting = new Map();
    p.ws = new WebSocket(url);
    p.ws.onmessage = (m) => {
      const d = JSON.parse(m.data);
      if (d.method === 'Runtime.exceptionThrown') { console.log('POPUP ERROR', JSON.stringify(d.params.exceptionDetails).slice(0, 400)); process.exitCode = 1; }
      p.waiting.get(d.id)?.(d);
    };
    await new Promise((ok, no) => { p.ws.onopen = ok; p.ws.onerror = no; });
    await p.cdp('Runtime.enable');
    await until('popup loaded', () => p.run(() => document.readyState === 'complete' && !document.getElementById('save').matches(':disabled') || !document.getElementById('unsupported').hidden));
    return p;
  }
  cdp(method, params = {}) { const id = ++this.id; return new Promise((ok) => { this.waiting.set(id, ok); this.ws.send(JSON.stringify({ id, method, params })); }); }
  async run(f, arg) {
    const r = await this.cdp('Runtime.evaluate', { expression: `(${f})(${JSON.stringify(arg)})`, awaitPromise: true, returnByValue: true });
    if (r.result?.exceptionDetails) throw new Error(JSON.stringify(r.result.exceptionDetails.exception));
    return r.result?.result?.value;
  }
  text(sel, hasText, ms) { return until(`${sel}: ${hasText}`, () => this.run(([s, t]) => { const e = document.querySelector(s); return e.offsetParent !== null && e.textContent.includes(t); }, [sel, hasText]), ms); }
  fill(sel, v) { return this.run(([s, v]) => { const e = document.querySelector(s); e.focus(); e.value = v; e.dispatchEvent(new Event('input', { bubbles: true })); }, [sel, v]); }
  click(sel) { return this.run((s) => document.querySelector(s).click(), sel); }
  value(sel) { return this.run((s) => document.querySelector(s).value, sel); }
  visible(sel) { return this.run((s) => document.querySelector(s).offsetParent !== null, sel); }
  async shot(name) { if (shots) fs.writeFileSync(`${shots}/${name}.png`, Buffer.from((await this.cdp('Page.captureScreenshot')).result.data, 'base64')); }
  async close() { this.run(() => window.close()); await sleep(300); this.ws.close(); }
}

let app;
const startApp = () => { app = spawn('python3', [path.join(__dirname, 'fake_app.py'), bridge], { stdio: 'inherit' }); };
const step = async (name, f) => { await f(); console.log('ok -', name); };

(async () => {
  const server = http.createServer((q, r) => { r.setHeader('content-type', 'text/html'); r.end(`<title>Page ${q.url}</title><p>Before it the <b>quick</b> brown fox jumps after.</p><a href="/linked">a link</a>`); }).listen(0, '127.0.0.1');
  await sleep(100);
  const port = 20000 + Math.floor(Math.random() * 20000);
  const base = `http://127.0.0.1:${server.address().port}`;
  const ctx = await chromium.launchPersistentContext(profile, {
    headless: false, channel: undefined, env: { ...process.env, DOGEAR_DATA_DIR: data }, viewport: null,
    args: [`--disable-extensions-except=${EXT}`, `--load-extension=${EXT}`, '--no-sandbox', `--remote-debugging-port=${port}`],
  });
  const sw = ctx.serviceWorkers()[0] || await ctx.waitForEvent('serviceworker');
  const tab = ctx.pages()[0];
  /** Presses the extension's real shortcut, which also grants activeTab. */
  const popup = async (url) => {
    await tab.goto(url); await tab.bringToFront(); await sleep(300);
    const win = execFileSync('xdotool', ['search', '--onlyvisible', '--class', 'chrom']).toString().trim().split('\n').pop();
    execFileSync('xdotool', ['windowfocus', win]); await sleep(200);
    execFileSync('xdotool', ['key', '--clearmodifiers', 'alt+shift+d']);
    const t = await until('popup', async () => (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find((x) => x.url.endsWith('/popup.html')));
    return Popup.open(t.webSocketDebuggerUrl);
  };
  const menu = (info) => sw.evaluate(async ([i, b]) => { const [t] = await chrome.tabs.query({ active: true, currentWindow: true }); chrome.contextMenus.onClicked.dispatch({ frameId: 0, pageUrl: b, ...i }, { ...t, url: b }); }, [info, base + '/sel']);

  try {
    await step('the extension has the ID the helper accepts', async () => { assert(sw.url().startsWith(`chrome-extension://${ID}/`), sw.url()); });
    await step('it asks for no access to websites', async () => {
      const p = await sw.evaluate(() => chrome.permissions.getAll());
      assert.deepEqual(p.origins, []); assert.deepEqual(p.permissions.sort(), ['activeTab', 'contextMenus', 'nativeMessaging', 'scripting', 'storage']);
    });
    await step('without Savelark: explains, and keeps the save', async () => {
      const p = await popup(base + '/one');
      await p.text('#setup', ''); await p.shot('not-connected');
      await p.fill('#note', 'my note'); await p.fill('#tags', 'kept, #later'); execFileSync('xdotool', ['key', 'Return']);
      await p.text('#result', 'Kept in this browser'); await p.close();
    });

    // Connect, as Savelark's settings do.
    for (const d of [`${profile}/NativeMessagingHosts`, `${os.homedir()}/.config/chromium/NativeMessagingHosts`]) {
      fs.mkdirSync(d, { recursive: true });
      fs.writeFileSync(`${d}/com.inertiaprojects.dogear.json`, JSON.stringify({ name: 'com.inertiaprojects.dogear', description: 'Savelark', path: helper, type: 'stdio', allowed_origins: [`chrome-extension://${ID}/`] }));
    }
    fs.mkdirSync(bridge, { recursive: true }); startApp();

    await step('connected: sends what was kept', async () => {
      const p = await popup(base + '/two');
      await p.text('#waiting', 'received the link');
      const b = state().bookmarks[base + '/one'];
      assert.deepEqual([b.title, b.note, b.tags], ['Page /one', 'my note', ['kept', 'later']]);
      assert.equal(await p.visible('#setup'), false);
      await p.fill('#title', 'Two <b>x</b>'); await p.run(() => { document.querySelector('#collection').selectedIndex = 1; });
      await p.fill('#tags', 'des'); await p.click('#suggestions button'); await p.click('#later'); await p.fill('#note', 'n'); await p.shot('form');
      await p.click('#save'); await p.text('#result', 'Saved in “Code”'); await p.shot('saved'); await p.close();
      const s = state().bookmarks[base + '/two'];
      assert.deepEqual([s.title, s.tags, s.readLater, s.note, s.collection], ['Two <b>x</b>', ['design'], true, 'n', 'Code']);
    });
    await step('already saved: shows it, updates it, opens it in Savelark', async () => {
      const p = await popup(base + '/two');
      await p.text('#saved', 'Already saved in “Code”'); await p.shot('already-saved');
      assert.equal(await p.value('#title'), 'Two <b>x</b>'); assert.equal(await p.value('#note'), 'n');
      await p.fill('#note', 'changed'); await p.click('#save'); await p.text('#result', 'Updated in “Code”');
      assert.equal(state().bookmarks[base + '/two'].note, 'changed');
      await p.click('#result button'); await until('reveal', () => state().log.at(-1).action === 'reveal');
    });
    await step('without a licence: says so, keeps the save, delivers it later', async () => {
      fs.writeFileSync(`${bridge}/locked`, '');
      let p = await popup(base + '/locked');
      await p.text('#setup', 'needs a licence'); await p.shot('no-licence');
      await p.click('#save'); await p.text('#result', 'as soon as Savelark has a licence'); await p.close();
      assert.equal(state().bookmarks[base + '/locked'], undefined);
      fs.rmSync(`${bridge}/locked`);
      p = await popup(base + '/two'); await p.text('#waiting', 'received the link'); await p.close();
      assert(state().bookmarks[base + '/locked']);
    });
    await step('a page that can’t be saved', async () => {
      const p = await popup('chrome://version'); await p.text('#unsupported', '');
      assert.equal(await p.visible('#form'), false); await p.close();
    });
    await step('menu: save link', async () => {
      await menu({ menuItemId: 'save-link', linkUrl: base + '/linked' });
      await until('link', () => state().bookmarks[base + '/linked']);
      await menu({ menuItemId: 'save-link', linkUrl: 'javascript:alert(1)' });
      await until('refusal badge', async () => (await sw.evaluate(() => chrome.action.getBadgeText({}))) === '!');
    });
    await step('menu: selection becomes a highlight with its surroundings', async () => {
      const p = await popup(base + '/sel');
      await p.text('#failure', 'Only web links'); await p.close(); // the refusal above is explained here
      await tab.evaluate(() => { const r = document.createRange(), b = document.querySelector('b'); r.setStart(b.firstChild, 0); r.setEnd(b.nextSibling, 10); getSelection().removeAllRanges(); getSelection().addRange(r); });
      await menu({ menuItemId: 'save-selection', selectionText: 'quick brown fox' });
      const h = await until('highlight', () => state().highlights[0]);
      assert.deepEqual([h.text, h.prefix, h.suffix.trim(), h.url, h.title], ['quick brown fox', 'Before it the ', 'jumps after.a link', base + '/sel', 'Page /sel']);
    });

    const save = { v: 1, action: 'save', url: 'https://direct.example/' }, ok = `chrome-extension://${ID}/`;
    await step('the helper refuses other extensions, bad addresses, oversized and broken messages', async () => {
      const other = call('chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/', save);
      assert.equal(other.reply.error, 'forbidden'); assert.notEqual(other.status, 0);
      assert.equal(call('', save).reply.error, 'forbidden');
      for (const url of ['file:///etc/passwd', 'javascript:alert(1)', 'https://', 'https://u:p@a.com', 'https://a.com/' + 'x'.repeat(9000), 7]) assert.equal(call(ok, { ...save, url }).reply.error, 'invalid', String(url));
      assert.equal(call(ok, { ...save, v: 2 }).reply.error, 'invalid');
      assert.equal(call(ok, { ...save, action: 'delete' }).reply.error, 'invalid');
      assert.equal(call(ok, 'not json').reply.error, 'invalid');
      assert.equal(call(ok, '{}', 0x7fffffff).reply.error, 'invalid');
      const good = call(ok, save); assert(good.framed && good.reply.ok);
      assert.equal(state().log.filter((m) => !/^https?:/.test(m.url || 'http:')).length, 0);
    });
    await step('Savelark not running: the save waits in the mailbox and arrives later', async () => {
      app.kill(); await sleep(200);
      const p = await popup(base + '/three'); await p.click('#save');
      await p.text('#result', 'next time Savelark opens', 25000); await p.close();
      assert.equal(fs.readdirSync(`${bridge}/requests`).filter((n) => !n.startsWith('.')).length, 1);
      startApp(); await until('late save', () => state().bookmarks[base + '/three']);
    });
  } finally {
    app?.kill(); await ctx.close(); server.close(); fs.rmSync(tmp, { recursive: true, force: true });
    fs.rmSync(`${os.homedir()}/.config/chromium/NativeMessagingHosts/com.inertiaprojects.dogear.json`, { force: true });
  }
  console.log('all passed');
})().catch((e) => { console.error('FAILED', e); app?.kill(); process.exit(1); });
