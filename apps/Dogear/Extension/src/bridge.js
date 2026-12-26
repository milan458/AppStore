// Talks to the Savelark app on this Mac. Nothing here (or anywhere in the extension) uses the network.
export const api = globalThis.browser ?? globalThis.chrome;
export const HOST = 'com.inertiaprojects.dogear';
const VERSION = 1;
const PREFIX = 'waiting:';
const MAX_KEPT = 200;

export const isWebPage = (url) => /^https?:\/\/[^\s]+$/i.test(url || '');

/** Sends one message. Always resolves: {ok: true, …} or {ok: false, error, message}. */
export async function send(message) {
  try {
    const reply = await api.runtime.sendNativeMessage(HOST, { v: VERSION, ...message });
    if (reply && typeof reply.ok === 'boolean') return reply;
    return { ok: false, error: 'no-host', message: 'Savelark gave no answer.' };
  } catch (e) {
    // Not installed, not connected in Savelark's settings, or the helper stopped.
    return { ok: false, error: 'no-host', message: String(e?.message || e) };
  }
}

/**
 * Saves something. When Savelark can't be reached it is kept in this browser and sent later.
 * Result: {ok, kept?, queued?, bookmark?, isNew?} or {ok: false, …} when it was neither saved nor kept.
 */
export async function submit(message) {
  const reply = await send(message);
  if (reply.ok || reply.error === 'invalid') return reply;
  try {
    const kept = await keptKeys();
    if (kept.length >= MAX_KEPT) {
      return { ok: false, error: 'full', message: `${kept.length} saves are already waiting for Savelark. Connect Savelark first.` };
    }
    // One entry per save, so the popup and the background page can't overwrite each other.
    await api.storage.local.set({ [`${PREFIX}${Date.now()}:${crypto.randomUUID()}`]: message });
    return { ok: true, kept: true, reason: reply };
  } catch (e) {
    return { ok: false, error: 'storage', message: `Savelark can’t be reached and the browser couldn’t keep it: ${e?.message || e}` };
  }
}

async function keptKeys() {
  return Object.keys(await api.storage.local.get(null)).filter((k) => k.startsWith(PREFIX)).sort();
}

export async function keptCount() {
  return (await keptKeys()).length;
}

/** Sends what is waiting, oldest first. Stops at the first sign that Savelark can't be reached. Returns how many arrived. */
export async function sendKept() {
  let sent = 0;
  for (const key of await keptKeys()) {
    const message = (await api.storage.local.get(key))[key];
    if (!message) continue; // the other page was faster
    const reply = await send(message);
    if (!reply.ok && reply.error !== 'invalid') break;
    await api.storage.local.remove(key);
    if (reply.ok) sent += 1;
  }
  return sent;
}
