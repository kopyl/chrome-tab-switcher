import { orderTabs, executeCommand } from './model.js';
import { PageHistory } from './history.js';

const HOST = 'com.kopyl.tab_finder_chrome';
const history = new PageHistory();
let port;
let connected = false;
let recency = {};
let windowId = -1;
let focusedAt = 0;
let lastTick = 0;
let knownTabs = new Map();
let lastError = '';
let snapshotTimer;
let chain = Promise.resolve();
const tick = () => lastTick = Math.max(Date.now(), lastTick + 1);
const enqueue = action => {
  const work = chain.then(action);
  chain = work.catch(error => { lastError = error.message; console.error(error); });
  return work;
};

async function initialize() {
  const state = await chrome.storage.session.get(['recency', 'windowId', 'focusedAt']);
  recency = state.recency || {};
  windowId = state.windowId ?? -1;
  focusedAt = state.focusedAt || 0;
  lastTick = Math.max(0, ...Object.values(recency));
  const windows = await chrome.windows.getAll({ windowTypes: ['normal'] });
  const focused = windows.find(window => window.focused && !window.incognito);
  if (focused) { windowId = focused.id; focusedAt = tick(); }
  const tabs = (await chrome.tabs.query({})).filter(tab => !tab.incognito);
  knownTabs = new Map(tabs.map(tab => [tab.id, tab]));
  recency = Object.fromEntries(tabs.map(tab => [tab.id, recency[tab.id] ?? tab.lastAccessed ?? 0]));
  for (const tab of tabs.filter(tab => tab.active)) await history.remember(tab);
  const { transparentIcon } = await chrome.storage.local.get('transparentIcon');
  if (transparentIcon) await chrome.action.setIcon({ path: 'icons/transparent.png' });
  await chrome.alarms.create('reconnect', { periodInMinutes: 0.5 });
  connect();
}

function connect() {
  if (port) return;
  port = chrome.runtime.connectNative(HOST);
  const current = port;
  current.onMessage.addListener(message => {
    if (message.type === 'ready') {
      connected = true;
      lastError = '';
      chrome.action.setBadgeText({ text: '' });
      enqueue(snapshot);
    } else {
      enqueue(async () => {
        let error;
        try {
          await executeCommand(chrome, message);
          if (message.type === 'activate') {
            const tab = await chrome.tabs.get(message.tabId);
            recency[tab.id] = tick();
            windowId = tab.windowId;
            focusedAt = tick();
            await history.remember(tab);
          }
        }
        catch (cause) { error = cause.message; }
        try { await snapshot(); }
        catch (cause) { error ||= cause.message; }
        current.postMessage({ type: 'result', requestID: message.requestID, ...(error ? { error } : {}) });
      });
    }
  });
  current.onDisconnect.addListener(() => {
    lastError = chrome.runtime.lastError?.message || 'The companion app disconnected.';
    if (port === current) { port = undefined; connected = false; }
    chrome.action.setBadgeText({ text: '!' });
    chrome.action.setBadgeBackgroundColor({ color: '#b74735' });
  });
}

async function snapshot() {
  const tabs = (await chrome.tabs.query({})).filter(tab => !tab.incognito);
  knownTabs = new Map(tabs.map(tab => [tab.id, tab]));
  recency = Object.fromEntries(tabs.map(tab => [tab.id, recency[tab.id] ?? tab.lastAccessed ?? 0]));
  const windows = await chrome.windows.getAll({ windowTypes: ['normal'] });
  const regular = windows.filter(window => !window.incognito);
  if (!regular.some(window => window.id === windowId)) windowId = regular.find(window => window.focused)?.id ?? regular[0]?.id ?? -1;
  await chrome.storage.session.set({ recency, windowId, focusedAt });
  if (!connected || !port) return;
  port.postMessage({
    type: 'snapshot', windowId, focusedAt,
    tabs: orderTabs(tabs.filter(tab => tab.windowId === windowId), recency),
    history: await history.all(),
  });
}

function scheduleSnapshot() {
  clearTimeout(snapshotTimer);
  snapshotTimer = setTimeout(() => enqueue(snapshot), 60);
}

// Register listeners synchronously so MV3 can wake this worker for every event.
chrome.tabs.onActivated.addListener(info => enqueue(async () => {
  const tab = await chrome.tabs.get(info.tabId).catch(() => null);
  if (!tab || tab.incognito) return;
  recency[tab.id] = tick();
  await history.remember(tab);
  scheduleSnapshot();
}));
chrome.tabs.onUpdated.addListener((id, changes, tab) => enqueue(async () => {
  if (tab.incognito) return;
  if (tab.active && (changes.url || changes.title || changes.status === 'complete')) await history.remember(tab);
  knownTabs.set(id, tab);
  scheduleSnapshot();
}));
chrome.tabs.onCreated.addListener(tab => enqueue(async () => {
  if (tab.incognito) return;
  knownTabs.set(tab.id, tab);
  recency[tab.id] = tab.active ? tick() : 0;
  scheduleSnapshot();
}));
chrome.tabs.onRemoved.addListener(id => enqueue(async () => {
  const tab = knownTabs.get(id);
  if (tab) await history.remember(tab);
  knownTabs.delete(id);
  delete recency[id];
  scheduleSnapshot();
}));
for (const event of [chrome.tabs.onMoved, chrome.tabs.onAttached, chrome.tabs.onDetached]) {
  event.addListener(() => scheduleSnapshot());
}
chrome.tabs.onReplaced.addListener((added, removed) => enqueue(async () => {
  recency[added] = recency[removed] || tick();
  delete recency[removed];
  scheduleSnapshot();
}));
chrome.windows.onFocusChanged.addListener(id => enqueue(async () => {
  if (id === chrome.windows.WINDOW_ID_NONE) return;
  const window = await chrome.windows.get(id).catch(() => null);
  if (!window || window.incognito || window.type !== 'normal') return;
  windowId = id;
  focusedAt = tick();
  const [tab] = await chrome.tabs.query({ windowId: id, active: true });
  if (tab) { recency[tab.id] = tick(); await history.remember(tab); }
  scheduleSnapshot();
}));
chrome.windows.onRemoved.addListener(() => scheduleSnapshot());
chrome.commands.onCommand.addListener(async (command, tab) => {
  if (command !== 'duplicate-tab') return;
  const target = tab ?? (await chrome.tabs.query({ active: true, lastFocusedWindow: true }))[0];
  if (target && !target.incognito) await chrome.tabs.duplicate(target.id).catch(() => {});
});
chrome.alarms.onAlarm.addListener(alarm => { if (alarm.name === 'reconnect') connect(); });
chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (sender.id !== chrome.runtime.id || !sender.url?.startsWith(chrome.runtime.getURL(''))) return;
  if (message.type === 'status') reply({ connected, error: lastError });
  else if (message.type === 'reconnect') { connect(); reply({ connected }); }
  else if (message.type === 'show') { if (connected) port.postMessage({ type: 'show' }); reply({ connected }); }
});

enqueue(initialize);
