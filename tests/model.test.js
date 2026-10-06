import test from 'node:test';
import assert from 'node:assert/strict';
import { orderTabs, nativeTab, historyRecord, nativeHistory, executeCommand } from '../extension/model.js';

const tab = (id, index, extra = {}) => ({ id, index, windowId: 1, title: `Tab ${id}`, url: `https://example.com/${id}`, ...extra });
const command = extra => ({ requestID: 'test', expiresAt: Date.now() + 5000, ...extra });

test('MRU ordering keeps identity independent from browser position', () => {
  const tabs = [tab(80, 0), tab(3, 1), tab(42, 2)];
  const ordered = orderTabs(tabs, { 80: 200, 3: 300, 42: 100 });
  assert.deepEqual(ordered.map(tab => tab.id), [42, 80, 3]);
  assert.deepEqual(ordered.toSorted((a, b) => a.index - b.index).map(tab => tab.id), [80, 3, 42]);
  assert.equal(tabs[0].id, 80);
});

test('browser lastAccessed seeds MRU after browser restart', () => {
  assert.deepEqual(orderTabs([tab(1, 0, { lastAccessed: 300 }), tab(2, 1, { lastAccessed: 100 })], {}).map(tab => tab.id), [2, 1]);
});

test('private tabs never enter the panel or page history', () => {
  const secret = tab(1, 0, { incognito: true });
  assert.deepEqual(orderTabs([secret], {}), []);
  assert.equal(historyRecord(secret), null);
});

test('empty/loading and internal pages remain switchable without being archived', () => {
  assert.equal(nativeTab(tab(1, 0, { title: '', url: undefined, pendingUrl: 'https://loading.example/' })).url, 'https://loading.example/');
  assert.equal(historyRecord(tab(2, 1, { url: 'chrome://settings/' })), null);
  assert.equal(orderTabs([tab(2, 1, { url: 'chrome://settings/' })], {})[0].id, 2);
});

test('history produces newest-first reopenable rows', () => {
  const rows = nativeHistory([historyRecord(tab(1, 0), 10), historyRecord(tab(2, 0), 20)]);
  assert.deepEqual(rows.map(row => row.url), ['https://example.com/2', 'https://example.com/1']);
  assert.ok(rows.every(row => row.id === -1));
});

test('switch resolves the current owner window after a tab is dragged', async () => {
  const calls = [];
  await executeCommand({
    tabs: { get: async () => tab(80, 3, { windowId: 9 }), update: async (...args) => calls.push(['activate', ...args]) },
    windows: { update: async (...args) => calls.push(['focus', ...args]) },
  }, command({ type: 'activate', tabId: 80, windowId: 1 }));
  assert.deepEqual(calls, [['activate', 80, { active: true }], ['focus', 9, { focused: true }]]);
});

test('close uses a stable ID, not an index', async () => {
  let closed;
  await executeCommand({ tabs: { get: async id => tab(id, 0), remove: async id => { closed = id; } } }, command({ type: 'close', tabId: 80 }));
  assert.equal(closed, 80);
});

test('reopen targets the selected regular window', async () => {
  let created;
  await executeCommand({
    tabs: { create: async value => { created = value; } },
    windows: { get: async id => ({ id, type: 'normal' }), update: async () => {} },
  }, command({ type: 'reopen', windowId: 9, url: 'https://example.com/' }));
  assert.deepEqual(created, { windowId: 9, url: 'https://example.com/', active: true });
});

test('expired commands, disappeared tabs, and unsafe addresses fail without a fallback action', async () => {
  await assert.rejects(executeCommand({}, command({ type: 'close', expiresAt: 0 })), /expired/);
  await assert.rejects(executeCommand({ tabs: { get: async () => { throw new Error('No tab'); } } }, command({ type: 'activate', tabId: 80 })), /No tab/);
  await assert.rejects(executeCommand({}, command({ type: 'reopen', url: 'javascript:alert(1)' })), /Cannot reopen/);
});

test('private tabs cannot be targeted by a stale command', async () => {
  await assert.rejects(executeCommand({ tabs: { get: async () => tab(1, 0, { incognito: true }) } }, command({ type: 'close', tabId: 1 })), /Private tabs/);
});
