import { request, settings, subscribe } from '/shared/client.js';

const element = id => document.getElementById(id);
const busy = new Set();
const zoomRows = new Map();
const permissionRows = new Map();
const appLinkRows = new Map();
const permissionNames = { location: 'Location', microphone: 'Microphone', camera: 'Camera' };
let snapshot;
let refreshController;
let controlID = 0;

function node(tag, text, className) {
  const result = document.createElement(tag);
  if (text !== undefined) result.textContent = text;
  if (className) result.className = className;
  return result;
}
function disabled(control, value = false) { control.disabled = value || busy.has(control); }
function value(control, next) { if (!busy.has(control)) control.value = String(next); }
function zoomOptions(select, level) {
  if (!select.options.length) {
    for (const percent of [50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200, 250, 300]) {
      const option = node('option', `${percent}%`);
      option.value = String(percent / 100);
      select.append(option);
    }
  }
  if (![...select.options].some(option => Number(option.value) === level)) {
    const option = node('option', `${Math.round(level * 100)}%`);
    option.value = String(level);
    select.append(option);
  }
  value(select, level);
  disabled(select);
}

async function perform(control, operation) {
  if (busy.has(control)) return;
  busy.add(control);
  control.disabled = true;
  control.setAttribute('aria-busy', 'true');
  element('error').textContent = '';
  element('status').textContent = 'Saving…';
  try {
    const result = await operation();
    element('status').textContent = result?.cancelled ? 'No changes made.' : 'Saved.';
  } catch (error) {
    if (error.code !== 'cancelled') element('error').textContent = error.message;
    element('status').textContent = '';
  } finally {
    busy.delete(control);
    control.removeAttribute('aria-busy');
    if (snapshot) render(snapshot);
    await refresh();
  }
}

function patch(control, values) {
  return perform(control, () => settings.patch(values));
}

function reconcile(container, entries, rows, create, update) {
  const seen = new Set();
  for (const entry of entries) {
    const key = entry.key ?? entry.origin;
    seen.add(key);
    let row = rows.get(key);
    if (!row) {
      row = create(entry.origin, entry);
      rows.set(key, row);
      container.append(row.root);
    }
    update(row, entry);
  }
  for (const [origin, row] of rows) if (!seen.has(origin)) {
    // Keep an active control mounted until its operation has settled.
    if (row.controls.some(control => busy.has(control))) continue;
    if (row.root.contains(document.activeElement)) {
      const heading = container.closest('section')?.querySelector('h2');
      heading?.setAttribute('tabindex', '-1');
      heading?.focus({ preventScroll: true });
    }
    row.root.remove();
    rows.delete(origin);
  }
}

function createZoomRow(origin) {
  const root = node('div', undefined, 'row site');
  const label = node('label', origin, 'origin');
  const select = node('select');
  select.id = `zoom-${++controlID}`;
  label.htmlFor = select.id;
  select.addEventListener('change', () => patch(select, { 'zoom.sites': { [origin]: Number(select.value) } }));
  const reset = node('button', 'Reset');
  reset.type = 'button';
  reset.setAttribute('aria-label', `Reset zoom for ${origin}`);
  reset.addEventListener('click', () => patch(reset, { 'zoom.sites': { [origin]: null } }));
  const actions = node('div', undefined, 'actions');
  actions.append(select, reset);
  root.append(label, actions);
  return { root, select, reset, controls: [select, reset] };
}

function permissionControl(container, origin, kind) {
  const row = node('div', undefined, 'row');
  const label = node('label', permissionNames[kind]);
  const select = node('select');
  select.id = `permission-${++controlID}`;
  label.htmlFor = select.id;
  if (origin) select.setAttribute('aria-label', `${permissionNames[kind]} for ${origin}`);
  for (const decision of ['ask', 'allow', 'block']) {
    const option = node('option', decision[0].toUpperCase() + decision.slice(1));
    option.value = decision;
    select.append(option);
  }
  select.addEventListener('change', () => patch(select, origin === null
    ? { [`permissions.${kind}`]: select.value }
    : { 'permissions.sites': { [origin]: { [kind]: select.value } } }));
  row.append(label, select);
  container.append(row);
  return select;
}

const defaults = Object.fromEntries(Object.keys(permissionNames).map(kind => [kind, permissionControl(element('default-permissions'), null, kind)]));
function createPermissionRow(origin) {
  const root = node('div', undefined, 'site');
  const heading = node('div', undefined, 'row');
  const reset = node('button', 'Reset');
  reset.type = 'button';
  reset.setAttribute('aria-label', `Reset permissions for ${origin}`);
  reset.addEventListener('click', () => patch(reset, { 'permissions.sites': { [origin]: null } }));
  heading.append(node('h3', origin), reset);
  root.append(heading);
  const selects = Object.fromEntries(Object.keys(permissionNames).map(kind => [kind, permissionControl(root, origin, kind)]));
  return { root, reset, selects, controls: [reset, ...Object.values(selects)] };
}

function createAppLinkRow(origin, { scheme }) {
  const root = node('div', undefined, 'row site');
  const label = node('p');
  const remove = node('button', 'Remove');
  remove.type = 'button';
  remove.setAttribute('aria-label', `Stop allowing ${origin} to open ${scheme}: links without asking`);
  remove.addEventListener('click', () => patch(remove, { 'links.sites': { [origin]: { [scheme]: null } } }));
  root.append(label, remove);
  return { root, label, remove, controls: [remove] };
}

function render(data) {
  // Snapshot patches can change section heights. Keep the viewport where the
  // user left it rather than letting browser scroll anchoring follow a row.
  const scrollX = globalThis.scrollX;
  const scrollY = globalThis.scrollY;
  snapshot = data;
  const { values, status } = data;
  element('settings').hidden = false;
  element('scope').textContent = status.private ? 'Private session · Preferences are temporary unless marked as applying across all windows.' : 'Preferences for your browsing on this Mac.';
  const browser = status.defaultBrowser;
  element('default-browser-status').textContent = browser.error || (browser.pending ? 'Waiting for macOS to confirm…' : browser.isDefault ? 'Broder opens web links by default.' : 'Make Broder the app that opens web links.');
  element('default-browser-status').className = browser.error ? 'error' : 'secondary';
  element('default-browser').textContent = browser.isDefault ? 'Default Browser' : 'Set as Default Browser';
  disabled(element('default-browser'), browser.isDefault || browser.pending);
  element('passkeys-status').textContent = status.passkeysAvailable ? 'Use phone passkeys by scanning a QR code when a website asks you to sign in.' : 'Phone passkeys are unavailable on this Mac.';
  zoomOptions(element('default-zoom'), values['zoom.default']);
  reconcile(element('site-zoom'), Object.entries(values['zoom.sites']).map(([origin, level]) => ({ origin, level })), zoomRows, createZoomRow, (row, entry) => {
    zoomOptions(row.select, entry.level);
    disabled(row.reset);
  });
  if (!busy.has(element('high-refresh-rate'))) element('high-refresh-rate').checked = values['display.highRefreshRate'];
  disabled(element('high-refresh-rate'));
  const adblock = status.adblock;
  if (!busy.has(element('adblock-enabled'))) element('adblock-enabled').checked = values['adblock.enabled'];
  disabled(element('adblock-enabled'), !adblock.installed);
  element('adblock-update').textContent = adblock.updating ? 'Updating…' : adblock.installed ? 'Update EasyList' : 'Install EasyList';
  disabled(element('adblock-update'), adblock.updating);
  element('adblock-status').textContent = adblock.status;
  element('adblock-status').className = adblock.status && !adblock.updating ? 'error' : 'secondary';
  element('adblock-summary').textContent = adblock.summary;
  for (const kind of Object.keys(permissionNames)) { value(defaults[kind], values[`permissions.${kind}`]); disabled(defaults[kind]); }
  reconcile(element('site-permissions'), Object.entries(values['permissions.sites']).map(([origin, decisions]) => ({ origin, decisions })), permissionRows, createPermissionRow, (row, entry) => {
    for (const kind of Object.keys(permissionNames)) { value(row.selects[kind], Object.hasOwn(entry.decisions, kind) ? entry.decisions[kind] : values[`permissions.${kind}`]); disabled(row.selects[kind]); }
    disabled(row.reset);
  });
  const appLinks = Object.entries(values['links.sites']).flatMap(([origin, schemes]) =>
    Object.entries(schemes).map(([scheme, link]) => ({ key: `${origin} ${scheme}`, origin, scheme, link })));
  element('app-links-empty').hidden = appLinks.length > 0;
  reconcile(element('app-links'), appLinks, appLinkRows, createAppLinkRow, (row, entry) => {
    const app = entry.link.app || 'an app that is no longer installed';
    row.label.textContent = `${entry.origin} opens ${entry.scheme}: links in ${app}${entry.link.default && entry.link.app ? ' (default app)' : ''}`;
    disabled(row.remove);
  });
  element('download-directory').textContent = values['downloads.directory'];
  element('data-status').textContent = status.private ? 'History, permissions, and download records in this private session are temporary. Downloaded files remain on disk.' : 'History, permissions, and download records are saved on this Mac.';
  disabled(element('profile-reveal'), status.private);
  disabled(element('download-choose'));
  disabled(element('system-privacy'));
  globalThis.scrollTo(scrollX, scrollY);
}

async function refresh() {
  refreshController?.abort();
  const controller = new AbortController();
  refreshController = controller;
  try {
    const data = await settings.get({ signal: controller.signal });
    if (controller.signal.aborted) return;
    render(data);
    element('retry').hidden = true;
    if (element('status').textContent === 'Loading settings…') element('status').textContent = '';
  } catch (error) {
    if (error.code === 'cancelled' || controller.signal.aborted) return;
    element('error').textContent = error.message;
    element('retry').hidden = false;
    element('status').textContent = '';
  }
}

const actions = {
  'default-browser': ['browser.setDefault', 180000],
  'adblock-update': ['adblock.update', 15000],
  'system-privacy': ['system.openPrivacy', 15000],
  'download-choose': ['downloads.chooseDirectory', 300000],
  'profile-reveal': ['profile.reveal', 15000],
};
for (const [id, [command, timeout]] of Object.entries(actions)) {
  element(id).addEventListener('click', () => perform(element(id), () => request('commands.execute', { command }, { timeout })));
}
element('default-zoom').addEventListener('change', event => patch(event.target, { 'zoom.default': Number(event.target.value) }));
element('high-refresh-rate').addEventListener('change', event => patch(event.target, { 'display.highRefreshRate': event.target.checked }));
element('adblock-enabled').addEventListener('change', event => patch(event.target, { 'adblock.enabled': event.target.checked }));
element('retry').addEventListener('click', () => { element('error').textContent = ''; refresh(); });
subscribe('settings', refresh);
refresh();
