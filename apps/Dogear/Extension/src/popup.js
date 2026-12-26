import { api, isWebPage, keptCount, send, sendKept, submit } from './bridge.js';

const $ = (id) => document.getElementById(id);
const show = (id, text) => { if (text !== undefined) $(id).textContent = text; $(id).hidden = false; };

let page = null;      // {url, title}
let existing = null;  // the bookmark, when the page is already saved
let allTags = [];
let settings = 'savelark://browser-settings';

const currentTags = () => $('tags').value.split(',').map((t) => t.trim().replace(/^#+/, '')).filter(Boolean);

async function start() {
  // The popup's own messages below explain what the badge was about.
  api.action.setBadgeText({ text: '' });
  api.action.setTitle({ title: 'Save to Savelark' });
  const { lastFailure } = await api.storage.local.get('lastFailure');
  if (lastFailure) {
    show('failure', `The last save from the menu didn’t work: ${lastFailure.message}`);
    await api.storage.local.remove('lastFailure');
  }

  const [tab] = await api.tabs.query({ active: true, currentWindow: true });
  if (!isWebPage(tab?.url)) {
    $('form').hidden = true;
    show('unsupported');
  } else {
    page = { url: tab.url, title: tab.title || '' };
    $('title').value = page.title;
    $('save').disabled = false; // saving works while Savelark is still starting
    $('tags').focus();
  }

  const status = await send(page ? { action: 'status', url: page.url } : { action: 'status' });
  if (status.ok) {
    fill(status);
    if (status.locked) showLocked(status.locked);
    const waiting = await keptCount();
    if (waiting) {
      const sent = await sendKept();
      const left = await keptCount();
      show('waiting', left ? waitingText(left) : `Savelark received ${sent === 1 ? 'the link' : `the ${sent} saves`} that waited here.`);
    }
  } else {
    show('setup-text', status.error === 'no-host'
      ? 'Open Savelark, go to Settings › Capture › Browser extension and connect this browser. You can still save: it is kept here until then.'
      : `${status.message} You can still save: it is kept until Savelark answers.`);
    $('setup').hidden = false;
    const waiting = await keptCount();
    if (waiting) show('waiting', waitingText(waiting));
  }
}

function showLocked(message) {
  show('setup-text', `${message} You can still save: it is kept here until Savelark has one.`);
  $('setup-title').textContent = 'Savelark needs a licence';
  $('open-app').textContent = 'Open Savelark’s licence settings';
  settings = 'savelark://licence';
  $('setup').hidden = false;
}

const waitingText = (n) => (n === 1 ? '1 save is waiting for Savelark.' : `${n} saves are waiting for Savelark.`);

function fill(status) {
  allTags = status.tags || [];
  const select = $('collection');
  const chosen = select.value;
  for (const c of status.collections || []) {
    const o = document.createElement('option');
    o.value = c.id;
    o.textContent = '\u2003'.repeat(c.depth) + c.name;
    select.append(o);
  }
  select.value = chosen;
  const b = status.bookmark;
  if (!b) {
    if (status.readLater) $('later').checked = true;
    return;
  }
  existing = b;
  // Don't overwrite what was typed while Savelark was answering.
  if (b.title && $('title').value === page.title) $('title').value = b.title;
  if (!$('tags').value) $('tags').value = (b.tags || []).join(', ');
  if (!$('note').value) $('note').value = b.note || '';
  if (!select.value) select.value = b.collectionID || '';
  if (b.readLater) $('later').checked = true;
  $('save').textContent = 'Update';
  show('saved-text', b.collection ? `Already saved in “${b.collection}”.` : 'Already saved.');
  $('saved').hidden = false;
}

function suggest() {
  const box = $('suggestions');
  box.replaceChildren();
  const parts = $('tags').value.split(',');
  const typed = parts.at(-1).trim().replace(/^#+/, '').toLowerCase();
  if (!typed) return;
  const used = new Set(currentTags().map((t) => t.toLowerCase()));
  for (const tag of allTags.filter((t) => t.toLowerCase().includes(typed) && !used.has(t.toLowerCase())).slice(0, 5)) {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = `#${tag}`;
    b.addEventListener('click', () => {
      parts[parts.length - 1] = ` ${tag}`;
      $('tags').value = `${parts.join(',').trim()}, `;
      box.replaceChildren();
      $('tags').focus();
    });
    box.append(b);
  }
}

async function reveal(id) {
  const r = await send({ action: 'reveal', id });
  if (r.ok) window.close(); else show('failure', r.message);
}

$('tags').addEventListener('input', suggest);
$('reveal').addEventListener('click', () => reveal(existing.id));
$('open-app').addEventListener('click', () => { api.tabs.create({ url: settings }); });
$('form').addEventListener('keydown', (e) => { if (e.key === 'Enter' && e.metaKey) $('form').requestSubmit(); });

$('form').addEventListener('submit', async (e) => {
  e.preventDefault();
  if (!page || $('save').disabled) return;
  $('save').disabled = true;
  $('failure').hidden = true;
  const r = await submit({
    action: 'save', url: page.url, title: $('title').value, note: $('note').value, tags: currentTags(),
    collectionID: $('collection').value || undefined, readLater: $('later').checked,
    // Without an answer about this page, an existing bookmark must not be overwritten with an empty form.
    update: existing !== null,
  });
  if (!r.ok) {
    show('failure', `Not saved. ${r.message}`);
    $('save').disabled = false;
    return;
  }
  for (const id of ['form', 'saved', 'setup', 'waiting']) $(id).hidden = true;
  if (r.kept) {
    show('result', r.reason?.error === 'locked'
      ? 'Kept in this browser. It goes to Savelark as soon as Savelark has a licence.'
      : 'Kept in this browser. It goes to Savelark as soon as Savelark is connected.');
  } else if (r.queued) {
    show('result', 'Handed to Savelark. It appears the next time Savelark opens.');
  } else {
    show('result', `${r.isNew ? 'Saved' : existing ? 'Updated' : 'Already saved'}${r.bookmark?.collection ? ` in “${r.bookmark.collection}”` : ''}.`);
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'link';
    b.textContent = 'Show in Savelark';
    b.addEventListener('click', () => reveal(r.bookmark.id));
    $('result').append(b);
    b.focus();
  }
});

start();
