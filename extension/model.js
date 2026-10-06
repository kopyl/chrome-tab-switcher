// Tab IDs identify tabs; index describes their current position in a window.
export function nativeTab(tab) {
  return {
    id: tab.id, windowId: tab.windowId, index: tab.index, renderIndex: 0,
    title: tab.title || 'No title', url: tab.url || tab.pendingUrl || null,
  };
}

export function orderTabs(tabs, recency) {
  return tabs.filter(tab => !tab.incognito).toSorted((a, b) =>
    (recency[a.id] ?? a.lastAccessed ?? 0) - (recency[b.id] ?? b.lastAccessed ?? 0) || a.index - b.index
  ).map(nativeTab);
}

export function historyRecord(tab, now = Date.now()) {
  const url = tab.url || tab.pendingUrl;
  if (tab.incognito || !url || !/^(https?|file|ftp):/i.test(url)) return null;
  return { url, title: tab.title || url, updatedAt: now };
}

export function nativeHistory(records) {
  return records.toSorted((a, b) => b.updatedAt - a.updatedAt).map(record => ({
    id: -1, windowId: -1, index: -1, renderIndex: 0, title: record.title, url: record.url,
  }));
}

export async function executeCommand(api, message) {
  if (typeof message.requestID !== 'string' || !Number.isFinite(message.expiresAt) || message.expiresAt < Date.now()) {
    throw new Error('This action expired. Open Tab Finder and try again.');
  }
  switch (message.type) {
    case 'activate':
    case 'close': {
      if (!Number.isInteger(message.tabId)) throw new Error('Invalid tab.');
      const tab = await api.tabs.get(message.tabId);
      if (tab.incognito) throw new Error('Private tabs are not available.');
      if (message.type === 'close') await api.tabs.remove(tab.id);
      else {
        await api.tabs.update(tab.id, { active: true });
        await api.windows.update(tab.windowId, { focused: true });
      }
      return;
    }
    case 'reopen': {
      if (typeof message.url !== 'string' || !/^(https?|file|ftp):/i.test(message.url)) throw new Error('Cannot reopen this address.');
      const window = await api.windows.get(message.windowId);
      if (window.incognito || window.type !== 'normal') throw new Error('Choose a regular Chrome window first.');
      await api.tabs.create({ windowId: window.id, url: message.url, active: true });
      await api.windows.update(window.id, { focused: true });
      return;
    }
    case 'toolbar': {
      const transparent = message.transparent === true;
      await api.storage.local.set({ transparentIcon: transparent });
      await api.action.setIcon({ path: transparent ? 'icons/transparent.png' : { 16: 'icons/16.png', 32: 'icons/32.png' } });
      return;
    }
    default: throw new Error('Unknown action.');
  }
}
