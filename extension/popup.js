async function refresh() {
  const state = await chrome.runtime.sendMessage({ type: 'status' });
  document.querySelector('#status').textContent = state.connected ? 'Connected to the Mac app' : 'Companion app is not connected';
  document.querySelector('#show').disabled = !state.connected;
  document.querySelector('#setup').hidden = state.connected;
  document.querySelector('#status').title = state.error || '';
}
document.querySelector('#show').onclick = () => chrome.runtime.sendMessage({ type: 'show' });
document.querySelector('#retry').onclick = async () => {
  await chrome.runtime.sendMessage({ type: 'reconnect' });
  setTimeout(refresh, 600);
};
refresh();
// The worker may still be connecting when this popup wakes it.
setInterval(() => refresh().catch(() => {}), 1000);
