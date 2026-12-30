import { request, subscribe } from '/shared/client.js';

const element = id => document.getElementById(id);
let generation = 0;
let controller;
let cursor = null;
let count = 0;
let query = '';
let timer;
let loading = false;
let deleting = false;
let anchor = null;
const selected = new Set();
const rows = new Map();
const formatter = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' });

function updateStatus() {
  element('status').textContent = count ? `${count} ${count === 1 ? 'visit' : 'visits'}${cursor ? ' shown' : ''}` : query ? 'No visits match your search.' : 'Your browsing history will appear here.';
}

function updateSelection() {
  for (const [id, root] of rows) {
    const checkbox = root.querySelector('input');
    checkbox.checked = selected.has(id);
    checkbox.disabled = deleting;
  }
  element('delete-selected').disabled = deleting || selected.size === 0;
  element('delete-selected').textContent = deleting ? 'Deleting…' : 'Delete';
  element('selection-status').textContent = selected.size ? `${selected.size} selected` : '';
}

function row(item) {
  const root = document.createElement('li');
  root.className = 'history-item';
  const checkbox = document.createElement('input');
  checkbox.type = 'checkbox';
  checkbox.setAttribute('aria-label', `Select ${item.title || item.url}`);
  checkbox.addEventListener('click', event => {
    const ids = [...rows.keys()];
    const start = event.shiftKey ? ids.indexOf(anchor) : -1;
    const end = ids.indexOf(item.id);
    const range = start < 0 ? [item.id] : ids.slice(Math.min(start, end), Math.max(start, end) + 1);
    for (const id of range) {
      if (checkbox.checked) selected.add(id);
      else selected.delete(id);
    }
    anchor = item.id;
    updateSelection();
  });
  const info = document.createElement('div');
  info.className = 'history-info';
  const open = document.createElement('button');
  open.type = 'button';
  open.textContent = item.title || item.url;
  open.title = item.title || item.url;
  open.addEventListener('click', async () => {
    open.disabled = true;
    element('error').textContent = '';
    try { await request('history.open', { id: item.id }); }
    catch (error) { if (error.code !== 'cancelled') element('error').textContent = error.message; }
    finally { open.disabled = false; }
  });
  const url = document.createElement('div');
  url.className = 'history-url';
  url.textContent = item.url;
  url.title = item.url;
  info.append(open, url);
  const time = document.createElement('time');
  const date = new Date(item.visitedAt * 1000);
  if (Number.isFinite(date.getTime())) {
    time.dateTime = date.toISOString();
    time.textContent = formatter.format(date);
  }
  root.append(checkbox, info, time);
  return root;
}

function updateRows(items, reset) {
  const wanted = new Set();
  for (const item of items) {
    wanted.add(item.id);
    const existing = rows.get(item.id);
    if (!existing) rows.set(item.id, row(item));
    else {
      existing.children[1].children[0].textContent = item.title || item.url;
      existing.children[1].children[0].title = item.title || item.url;
      existing.children[1].children[1].textContent = item.url;
      existing.children[1].children[1].title = item.url;
      existing.children[0].setAttribute('aria-label', `Select ${item.title || item.url}`);
    }
  }
  if (reset) for (const [id, root] of rows) if (!wanted.has(id)) {
    if (root.contains(document.activeElement)) element('search').focus({ preventScroll: true });
    root.remove();
    rows.delete(id);
    selected.delete(id);
    if (anchor === id) anchor = null;
  }
  if (reset) {
    // A new visit can precede retained rows. Keep the map in snapshot order so
    // the next appended page cannot restore the previous insertion order.
    const entries = [...wanted].map(id => [id, rows.get(id)]);
    rows.clear();
    for (const [id, root] of entries) rows.set(id, root);
  }
  const ordered = [...rows.values()];
  for (const [index, root] of ordered.entries()) {
    const current = element('history').children[index];
    if (current !== root) element('history').insertBefore(root, current || null);
  }
  count = rows.size;
  updateSelection();
}

async function load(reset) {
  if (deleting) return;
  if (!reset && (loading || !cursor)) return;
  const retainCount = reset && query === element('search').value ? count : 0;
  if (reset) {
    controller?.abort();
    generation++;
    query = element('search').value;
    cursor = null;
  }
  const current = generation;
  controller = new AbortController();
  const signal = controller.signal;
  loading = true;
  element('history').setAttribute('aria-busy', 'true');
  element('status').textContent = 'Loading history…';
  element('error').textContent = '';
  element('retry').hidden = true;
  element('load-more').disabled = true;
  try {
    let result = await request('history.query', { query, cursor }, { signal });
    const items = [...result.items];
    // Revalidate all visible pages after returning to the tab. Keeping keyed
    // rows mounted preserves focus and scroll even after Load More was used.
    const cursors = new Set();
    while (reset && result.cursor && items.length < retainCount) {
      if (current !== generation || signal.aborted) return;
      if (cursors.has(result.cursor)) throw new Error('Origami returned a repeated history cursor.');
      cursors.add(result.cursor);
      result = await request('history.query', { query, cursor: result.cursor }, { signal });
      items.push(...result.items);
    }
    if (current !== generation || signal.aborted) return;
    updateRows(items, reset);
    cursor = result.cursor;
    element('scope').textContent = result.private ? 'Private session · This history is temporary.' : 'Pages you have visited on this Mac.';
    updateStatus();
    element('load-more').hidden = !cursor;
  } catch (error) {
    if (current !== generation || signal.aborted || error.code === 'cancelled') return;
    element('error').textContent = error.message;
    element('status').textContent = '';
    element('retry').hidden = false;
  } finally {
    if (current === generation && !signal.aborted) {
      loading = false;
      element('history').removeAttribute('aria-busy');
      element('load-more').disabled = false;
    }
  }
}

element('search').addEventListener('input', () => {
  clearTimeout(timer);
  controller?.abort();
  generation++;
  loading = false;
  // Invalidate immediately, before the debounce, so older replies cannot win.
  cursor = null;
  element('history').replaceChildren();
  rows.clear(); count = 0;
  selected.clear(); anchor = null;
  updateSelection();
  element('load-more').hidden = true;
  element('status').textContent = 'Searching…';
  timer = setTimeout(() => load(true), 180);
});
element('delete-selected').addEventListener('click', async () => {
  if (deleting || !selected.size) return;
  const ids = [...selected];
  deleting = true;
  clearTimeout(timer);
  controller?.abort();
  generation++;
  loading = false;
  element('history').removeAttribute('aria-busy');
  element('search').disabled = true;
  element('load-more').disabled = true;
  element('retry').disabled = true;
  element('error').textContent = '';
  updateSelection();
  let deleted = false;
  try {
    await request('history.delete', { ids });
    selected.clear(); anchor = null;
    // Remove committed deletions even if refreshing the remaining visits fails.
    for (const id of ids) { rows.get(id)?.remove(); rows.delete(id); }
    count = rows.size;
    deleted = true;
  } catch (error) {
    if (error.code !== 'cancelled') element('error').textContent = error.message;
  } finally {
    deleting = false;
    element('search').disabled = false;
    element('load-more').disabled = false;
    element('retry').disabled = false;
    updateSelection();
    updateStatus();
  }
  if (deleted) {
    element('search').focus({ preventScroll: true });
    await load(true);
  }
});
element('load-more').addEventListener('click', () => load(false));
element('retry').addEventListener('click', () => load(!cursor));
subscribe('history', () => { clearTimeout(timer); load(true); });
load(true);
