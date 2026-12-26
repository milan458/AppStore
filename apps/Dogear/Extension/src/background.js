import { api, isWebPage, sendKept, submit } from './bridge.js';
import { readSelection } from './selection.js';

const LINK = 'save-link';
const SELECTION = 'save-selection';

api.runtime.onInstalled.addListener(async () => {
  await api.contextMenus.removeAll();
  api.contextMenus.create({ id: LINK, title: 'Save Link to Savelark', contexts: ['link'], targetUrlPatterns: ['http://*/*', 'https://*/*'] });
  api.contextMenus.create({ id: SELECTION, title: 'Save Selection as Savelark Highlight', contexts: ['selection'], documentUrlPatterns: ['http://*/*', 'https://*/*'] });
});

api.runtime.onStartup.addListener(() => { sendKept(); });

/** The badge is the only feedback a menu command has, so a failure stays until the popup is opened. */
async function show(result, tabId) {
  let text = '✓', title = 'Saved to Savelark', color = '#2e7d32';
  if (result.kept || result.queued) {
    [text, title, color] = ['…', 'Waiting for Savelark: click for details', '#b26a00'];
  } else if (!result.ok) {
    [text, title, color] = ['!', `Not saved: ${result.message}`, '#c62828'];
    await api.storage.local.set({ lastFailure: { message: result.message, date: Date.now() } }).catch(() => {});
  }
  const where = text === '✓' && tabId >= 0 ? { tabId } : {};
  await api.action.setBadgeBackgroundColor({ color, ...where });
  await api.action.setBadgeText({ text, ...where });
  await api.action.setTitle({ title, ...where });
  if (text === '✓') {
    setTimeout(() => {
      api.action.setBadgeText({ text: '', ...where }).catch(() => {});
      api.action.setTitle({ title: 'Save to Savelark', ...where }).catch(() => {});
    }, 2500);
  }
}

export async function onMenu(info, tab) {
  if (info.menuItemId === LINK) {
    if (!isWebPage(info.linkUrl)) return show({ ok: false, message: 'Only web links can be saved.' }, tab?.id ?? -1);
    return show(await submit({ action: 'save', url: info.linkUrl }), tab?.id ?? -1);
  }
  if (info.menuItemId === SELECTION) {
    const url = tab?.url || info.pageUrl;
    let found = null;
    try {
      const [r] = await api.scripting.executeScript({ target: { tabId: tab.id, frameIds: [info.frameId ?? 0] }, func: readSelection });
      found = r?.result ?? null;
    } catch { /* the menu's own text still works, only without its surroundings */ }
    const text = found?.text || (info.selectionText || '').trim();
    if (!isWebPage(url) || !text) return show({ ok: false, message: 'There is no text to highlight on this page.' }, tab?.id ?? -1);
    return show(await submit({ action: 'highlight', url, title: tab?.title || '', text, prefix: found?.prefix || '', suffix: found?.suffix || '' }), tab?.id ?? -1);
  }
}

api.contextMenus.onClicked.addListener(onMenu);
