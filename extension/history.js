import { historyRecord, nativeHistory } from './model.js';

// URL-keyed visited pages reproduce the Safari app's Closed section: previously
// visited pages remain searchable after their host tab navigates or closes.
export class PageHistory {
  constructor() {
    this.database = new Promise((resolve, reject) => {
      const request = indexedDB.open('tab-finder-pages', 1);
      request.onupgradeneeded = () => request.result.createObjectStore('pages', { keyPath: 'url' });
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
  }

  async remember(tab) {
    const page = historyRecord(tab);
    if (!page) return;
    const db = await this.database;
    await new Promise((resolve, reject) => {
      const transaction = db.transaction('pages', 'readwrite');
      transaction.objectStore('pages').put(page);
      transaction.oncomplete = resolve;
      transaction.onerror = transaction.onabort = () => reject(transaction.error);
    });
  }

  async all() {
    const db = await this.database;
    const records = await new Promise((resolve, reject) => {
      const request = db.transaction('pages').objectStore('pages').getAll();
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    return nativeHistory(records);
  }
}
