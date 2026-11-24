import { request, subscribe } from '/shared/client.js';

const element = id => document.getElementById(id);
let items = [];
let editing = false;
let stale = false;
let generation = 0;

const label = item => item.title || item.url;
const fold = text => String(text || '').toLocaleLowerCase();

function showError(error) {
  if (error.code !== 'cancelled') element('error').textContent = error.message;
}

async function mutate(method, params) {
  element('error').textContent = '';
  try {
    const result = await request(method, params);
    await load();
    return result;
  } catch (error) {
    showError(error);
    return null;
  }
}

function button(text, onClick, className) {
  const control = document.createElement('button');
  control.type = 'button';
  control.textContent = text;
  if (className) control.className = className;
  control.addEventListener('click', onClick);
  return control;
}

// Replaces the title with a text field; Return saves, Escape or leaving cancels.
function rename(target, item) {
  const input = document.createElement('input');
  input.type = 'text';
  input.className = 'rename';
  input.value = item.title;
  input.maxLength = 1024;
  input.setAttribute('aria-label', `Rename ${label(item)}`);
  let done = false;
  const finish = async save => {
    if (done) return;
    done = true;
    editing = false;
    if (save && input.value.trim() !== item.title) await mutate('bookmarks.update', { id: item.id, title: input.value });
    else if (stale) await load(); else render();
  };
  input.addEventListener('keydown', event => {
    if (event.key === 'Enter') { event.preventDefault(); finish(true); }
    if (event.key === 'Escape') { event.preventDefault(); finish(false); }
  });
  input.addEventListener('blur', () => finish(false));
  editing = true;
  target.replaceWith(input);
  input.focus();
  input.select();
}

function linkRow(item, groups) {
  const root = document.createElement('li');
  root.className = 'bookmark-item';
  const info = document.createElement('div');
  info.className = 'bookmark-info';
  const open = button(label(item), async () => {
    open.disabled = true;
    element('error').textContent = '';
    try { await request('bookmarks.open', { id: item.id }); }
    catch (error) { showError(error); }
    finally { open.disabled = false; }
  }, 'bookmark-open');
  open.title = label(item);
  const url = document.createElement('div');
  url.className = 'bookmark-url';
  url.textContent = url.title = item.url;
  url.hidden = !item.title;
  info.append(open, url);
  const actions = document.createElement('div');
  actions.className = 'actions';
  const group = document.createElement('select');
  group.setAttribute('aria-label', `Group for ${label(item)}`);
  for (const [value, text] of [['', 'No Group'], ...groups.map(g => [g.id, g.title])]) {
    const option = document.createElement('option');
    option.value = value;
    option.textContent = text;
    group.append(option);
  }
  group.value = item.parentId || '';
  group.addEventListener('change', () => mutate('bookmarks.update', { id: item.id, parentId: group.value || null }));
  actions.append(group,
    button('Rename', () => rename(open, item)),
    button('Delete', () => mutate('bookmarks.delete', { ids: [item.id] })));
  root.append(info, actions);
  return root;
}

function section(group, links, groups) {
  const root = document.createElement('section');
  root.className = 'section';
  const heading = document.createElement('div');
  heading.className = 'group-heading';
  const title = document.createElement('h2');
  title.textContent = group ? group.title : 'No Group';
  heading.append(title);
  if (group) {
    const actions = document.createElement('div');
    actions.className = 'actions';
    let confirming;
    const remove = button('Delete', () => {
      const count = items.filter(item => item.parentId === group.id).length;
      if (count && !confirming) {
        remove.textContent = `Delete ${count} ${count === 1 ? 'Bookmark' : 'Bookmarks'} Too`;
        confirming = setTimeout(() => { confirming = null; remove.textContent = 'Delete'; }, 4000);
        return;
      }
      clearTimeout(confirming);
      mutate('bookmarks.delete', { ids: [group.id] });
    });
    actions.append(button('Rename', () => rename(title, group)), remove);
    heading.append(actions);
  }
  root.append(heading);
  if (links.length) {
    const list = document.createElement('ul');
    list.className = 'bookmark-list';
    for (const link of links) list.append(linkRow(link, groups));
    root.append(list);
  } else {
    const empty = document.createElement('p');
    empty.className = 'hint';
    empty.textContent = group ? 'Move bookmarks here with their Group menu.' : '';
    root.append(empty);
  }
  return root;
}

function render() {
  const query = fold(element('search').value.trim());
  const groups = items.filter(item => item.type === 'group');
  const links = items.filter(item => item.type === 'link');
  const name = new Map(groups.map(group => [group.id, group.title]));
  const matches = item => !query || [item.title, item.url, name.get(item.parentId)].some(text => fold(text).includes(query));
  const sections = [];
  const ungrouped = links.filter(link => !link.parentId && matches(link));
  if (ungrouped.length) sections.push(section(null, ungrouped, groups));
  let shown = ungrouped.length;
  for (const group of groups) {
    const members = links.filter(link => link.parentId === group.id && matches(link));
    if (query && !members.length && !fold(group.title).includes(query)) continue;
    shown += members.length;
    sections.push(section(group, members, groups));
  }
  const focused = document.activeElement?.id;
  element('bookmarks').replaceChildren(...sections);
  if (focused) element(focused)?.focus({ preventScroll: true });
  element('status').textContent = links.length
    ? (query ? `${shown} of ${links.length} ${links.length === 1 ? 'bookmark' : 'bookmarks'}` : `${links.length} ${links.length === 1 ? 'bookmark' : 'bookmarks'}`)
    : 'No bookmarks yet.';
}

async function load() {
  // A refresh while renaming would discard the text field; catch up afterwards.
  if (editing) { stale = true; return; }
  stale = false;
  const current = ++generation;
  element('retry').hidden = true;
  try {
    const result = await request('bookmarks.get');
    if (current !== generation) return;
    items = result.items;
    element('scope').textContent = result.private
      ? 'Private session · Bookmarks made here are temporary.'
      : 'Press ⌘D on a page to bookmark it, or again to remove it.';
    if (!editing) render();
  } catch (error) {
    if (current !== generation || error.code === 'cancelled') return;
    showError(error);
    element('status').textContent = '';
    element('retry').hidden = false;
  }
}

async function addGroup() {
  const title = element('group-name').value.trim();
  if (!title) return;
  element('add-group').disabled = true;
  if (await mutate('bookmarks.createGroup', { title })) element('group-name').value = '';
  element('add-group').disabled = !element('group-name').value.trim();
}

element('search').addEventListener('input', render);
element('group-name').addEventListener('input', () => { element('add-group').disabled = !element('group-name').value.trim(); });
element('group-name').addEventListener('keydown', event => { if (event.key === 'Enter') { event.preventDefault(); addGroup(); } });
element('add-group').addEventListener('click', addGroup);
element('retry').addEventListener('click', load);
subscribe('bookmarks', load);
load();
