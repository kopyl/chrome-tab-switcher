// Optional integration test: npm install --no-save puppeteer, then run this file.
// Uses an isolated browser profile and local test pages; no personal tabs/data.
import puppeteer from 'puppeteer';
import { mkdtemp, mkdir, readFile, writeFile, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createServer } from 'node:http';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const extensionID = (await readFile(path.join(root, 'Resources/ExtensionID.txt'), 'utf8')).trim();
const temp = await mkdtemp(path.join(tmpdir(), 'tab-finder-browser-'));
const bridge = path.join(temp, 'bridge');
const profile = path.join(temp, 'profile');
const hostFolder = path.join(profile, 'NativeMessagingHosts');
await mkdir(hostFolder, { recursive: true });
await writeFile(path.join(hostFolder, 'com.kopyl.tab_finder_chrome.json'), JSON.stringify({
  name: 'com.kopyl.tab_finder_chrome', description: 'Integration test', type: 'stdio',
  path: path.join(root, 'build/Tab Finder for Chrome.app/Contents/MacOS/TabFinderChromeHost'),
  allowed_origins: [`chrome-extension://${extensionID}/`],
}));

const server = createServer((request, response) => {
  response.setHeader('Content-Type', 'text/html');
  response.end(`<title>Tab Finder Test ${request.url}</title><h1>${request.url}</h1>`);
});
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
const origin = `http://127.0.0.1:${server.address().port}`;
let browser;
async function eventually(check, label = 'condition', timeout = 8000) {
  const end = Date.now() + timeout;
  while (Date.now() < end) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 80));
  }
  throw new Error(`Timed out: ${label}`);
}

try {
  browser = await puppeteer.launch({
    executablePath: process.env.CHROME_TEST_BINARY || puppeteer.executablePath(),
    headless: true, userDataDir: profile,
    args: [`--disable-extensions-except=${root}/extension`, `--load-extension=${root}/extension`, '--no-first-run'],
    env: { ...process.env, TAB_FINDER_BRIDGE_DIR: bridge },
    ignoreDefaultArgs: ['--disable-extensions'],
  });
  const target = await browser.waitForTarget(target => target.type() === 'service_worker' && target.url().includes(extensionID));
  let worker = await target.worker();
  console.log('Extension worker loaded.');
  const connection = await eventually(async () => {
    const folders = await readdir(bridge).catch(() => []);
    for (const folder of folders) {
      const location = path.join(bridge, folder);
      try { await readFile(path.join(location, 'snapshot.json')); return location; } catch {}
    }
  }, 'native host snapshot');
  console.log('Native messaging connected.');
  const snapshot = async () => JSON.parse(await readFile(path.join(connection, 'snapshot.json'), 'utf8'));
  const command = async action => {
    const requestID = randomUUID();
    await writeFile(path.join(connection, `commands/${requestID}.json`), JSON.stringify({ ...action, requestID, expiresAt: Date.now() + 5000 }));
    const result = await eventually(async () => {
      try { return JSON.parse(await readFile(path.join(connection, `results/${requestID}.json`), 'utf8')); } catch {}
    }, `command ${action.type}`);
    assert.equal(result.error, undefined, JSON.stringify(result));
  };
  const one = await worker.evaluate(url => chrome.tabs.create({ url }), `${origin}/one`);
  const two = await worker.evaluate(url => chrome.tabs.create({ url }), `${origin}/two`);
  await eventually(async () => (await snapshot()).tabs.some(tab => tab.id === two.id && tab.title.includes('/two')), 'loaded titles');
  await command({ type: 'activate', tabId: one.id });
  await eventually(async () => (await snapshot()).tabs.at(-1)?.id === one.id, 'MRU selection');
  await worker.evaluate(id => chrome.tabs.move(id, { index: 0 }), one.id);
  await eventually(async () => (await snapshot()).tabs.find(tab => tab.id === one.id)?.index === 0, 'reordered tab');
  await command({ type: 'close', tabId: two.id });
  await eventually(async () => !(await snapshot()).tabs.some(tab => tab.id === two.id), 'closed tab removed');
  await eventually(async () => (await snapshot()).history.some(tab => tab.url === `${origin}/two`), 'closed history persisted');
  await command({ type: 'reopen', windowId: one.windowId, url: `${origin}/two` });
  await eventually(async () => (await snapshot()).tabs.some(tab => tab.url === `${origin}/two` && tab.id !== two.id), 'reopened history');
  const settings = await worker.evaluate(() => chrome.tabs.create({ url: 'chrome://settings/' }));
  await eventually(async () => (await snapshot()).tabs.some(tab => tab.id === settings.id), 'internal Chrome page');
  await command({ type: 'activate', tabId: one.id });
  const otherWindow = await worker.evaluate(url => chrome.windows.create({ url, focused: true }), `${origin}/other-window`);
  await eventually(async () => (await snapshot()).windowId === otherWindow.id, 'window focus');
  await command({ type: 'activate', tabId: one.id });
  await eventually(async () => (await snapshot()).windowId === one.windowId, 'cross-window activation');
  console.log('Tab operations and window focus passed.');

  // Restart only the worker, leaving the browser session and IndexedDB intact.
  const popup = await browser.newPage();
  popup.on('pageerror', error => console.error('Popup:', error.message));
  popup.on('requestfailed', request => console.error('Request failed:', request.url(), request.failure()));
  await popup.goto(`chrome-extension://${extensionID}/popup.html`);
  await popup.waitForFunction(() => document.querySelector('#status').textContent.includes('Connected'), { timeout: 5000 });
  console.log('Popup connected before restart.');
  await worker.close();
  console.log('Worker closed.');
  await popup.reload();
  const restartedTarget = await browser.waitForTarget(item => item.type() === 'service_worker' && item.url().includes(extensionID), { timeout: 10000 });
  worker = await restartedTarget.worker();
  try {
    await popup.waitForFunction(() => document.querySelector('#status').textContent.includes('Connected'), { timeout: 10000 });
  } catch (error) {
    console.error(await popup.evaluate(() => document.body.innerText));
    throw error;
  }
  const stored = await popup.evaluate(async () => {
    const { PageHistory } = await import('./history.js');
    return { pages: await new PageHistory().all(), state: await chrome.storage.session.get('recency') };
  });
  assert.ok(stored.pages.some(tab => tab.url === `${origin}/two`));
  assert.ok(stored.state.recency[one.id]);
  console.log('Browser integration passed: real native messaging, MRU, reorder, close, reopen, internal pages, windows, worker restart, IndexedDB persistence.');
} finally {
  await browser?.close();
  await new Promise(resolve => server.close(resolve));
  await rm(temp, { recursive: true, force: true });
}
