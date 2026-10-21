import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createContext, SourceTextModule } from 'node:vm';
import { Document } from './dom.mjs';
import { settingsFixture, historyItem } from './fixtures.mjs';

const root = new URL('../../../', import.meta.url);
const asset = file => readFile(new URL(`resources/internal/${file}`, root), 'utf8');
const tick = () => new Promise(resolve => setTimeout(resolve, 0));
async function environment(page, handler) {
  const document = new Document(page ? await asset(`${page}/index.html`) : '');
  const events = new EventTarget();
  const context = createContext({ document, Event, AbortController, TextEncoder, setTimeout, clearTimeout, console,
    addEventListener: events.addEventListener.bind(events), __broderDocument: 'fixture-document',
    scrollX: 0, scrollY: 0, scrollTo: (x, y) => { context.scrollX = x; context.scrollY = y; },
    webkit: handler ? { messageHandlers: { broder: { postMessage: handler } } } : undefined });
  const client = new SourceTextModule(await asset('shared/client.js'), { context });
  await client.link(() => {}); await client.evaluate();
  if (page) {
    const module = new SourceTextModule(await asset(`${page}/page.js`), { context });
    await module.link(() => client); await module.evaluate();
  }
  await tick();
  return { document, context, client: client.namespace, events, get: id => document.getElementById(id) };
}
function reply(message, result) { return Promise.resolve({ id: message.id, result }); }

test('bridge reports missing native host; never falls back to mock data', async () => {
  const env = await environment('settings');
  assert.match(env.get('error').textContent, /inside Broder/);
  assert.equal(env.get('settings').hidden, true);
  assert.equal(env.get('retry').hidden, false);
});
test('bridge sends version, document and IDs, unwraps results and errors', async () => {
  const messages = [];
  const env = await environment(null, message => { messages.push(message); return reply(message, { value: 42 }); });
  assert.equal((await env.client.request('settings.get')).value, 42);
  assert.equal(messages[0].version, 1);
  assert.equal(messages[0].document, 'fixture-document');
  assert.equal(typeof messages[0].id, 'string');
  env.context.webkit.messageHandlers.broder.postMessage = message => ({ id: message.id, error: { code: 'denied', message: 'Access denied.' } });
  await assert.rejects(env.client.request('history.query'), { code: 'denied', message: 'Access denied.' });
  env.context.webkit.messageHandlers.broder.postMessage = () => ({ id: 'wrong', result: {} });
  await assert.rejects(env.client.request('settings.get'), { code: 'invalid_reply' });
});
test('bridge bounds payload and outstanding work; timeout, abort and pagehide release slots', async () => {
  const env = await environment(null, () => new Promise(() => {}));
  await assert.rejects(env.client.request('history.query', { query: 'é'.repeat(40000) }), { code: 'too_large' });
  await assert.rejects(env.client.request('settings.get', {}, { timeout: 5 }), { code: 'timeout' });
  const controller = new AbortController();
  const cancelled = env.client.request('settings.get', {}, { signal: controller.signal });
  controller.abort();
  await assert.rejects(cancelled, { code: 'cancelled' });
  const pending = Array.from({ length: 32 }, () => env.client.request('settings.get').catch(error => error.code));
  await assert.rejects(env.client.request('settings.get'), { code: 'busy' });
  env.events.dispatchEvent(new Event('pagehide'));
  assert.deepEqual(await Promise.all(pending), Array(32).fill('cancelled'));
  env.context.webkit.messageHandlers.broder.postMessage = message => reply(message, true);
  assert.equal(await env.client.request('settings.get'), true);
});
test('settings patches existing focused controls and renders hostile origins as text', async () => {
  const data = settingsFixture();
  const hostileOrigin = '<script>window.hacked=true</script>';
  data.values['zoom.sites'] = { [hostileOrigin]: 1.25 };
  const messages = [];
  const env = await environment('settings', message => { messages.push(message); return reply(message, data); });
  const zoom = env.get('default-zoom');
  zoom.focus(); env.context.scrollTo(0, 300);
  data.values['zoom.default'] = 1.5; data.status.private = true;
  env.context.__broderChanged({ kind: 'settings' }); await tick();
  assert.equal(env.document.activeElement, zoom);
  assert.equal(env.get('default-zoom'), zoom);
  assert.equal(env.context.scrollY, 300);
  assert.equal(zoom.value, '1.5');
  assert.equal(env.get('profile-reveal').disabled, true);
  assert.match(env.get('scope').textContent, /Private session/);
  assert.equal(env.get('site-zoom').children[0].children[0].textContent, hostileOrigin);
  assert.equal(env.get('site-zoom').children[0].children[0].children.length, 0);
  zoom.value = '1.25'; zoom.dispatchEvent(new Event('change')); await tick();
  const mutation = messages.find(message => message.method === 'settings.patch');
  assert.deepEqual(JSON.parse(JSON.stringify(mutation.params)), { 'zoom.default': 1.25 });
});
test('settings settles picker cancellation and mutation failures without disabling controls', async () => {
  const env = await environment('settings', message => {
    if (message.method === 'settings.get') return reply(message, settingsFixture());
    if (message.method === 'commands.execute' && message.params.command === 'downloads.chooseDirectory') return reply(message, { cancelled: true });
    return { id: message.id, error: { code: 'failed', message: 'System action failed.' } };
  });
  env.get('download-choose').click(); await tick();
  assert.equal(env.get('download-choose').disabled, false);
  assert.equal(env.get('status').textContent, 'No changes made.');
  env.get('system-privacy').click(); await tick();
  assert.equal(env.get('system-privacy').disabled, false);
  assert.equal(env.get('error').textContent, 'System action failed.');
});
test('history pages beyond 100 visits, retains 64-bit visit IDs and treats titles as text', async () => {
  const messages = [];
  const env = await environment('history', message => {
    messages.push(message);
    if (message.method === 'history.open') return reply(message, {});
    const items = message.params.cursor ? [historyItem()] : Array.from({ length: 100 }, (_, index) => historyItem(String(index + 1)));
    return reply(message, { items, cursor: message.params.cursor ? null : 'opaque-cursor', private: true });
  });
  assert.equal(env.get('history').children.length, 100);
  env.get('load-more').click(); await tick();
  assert.equal(env.get('history').children.length, 101);
  assert.equal(env.get('load-more').hidden, true);
  const button = env.get('history').children[100].children[0].children[0];
  assert.equal(button.textContent, historyItem().title);
  assert.equal(button.children.length, 0);
  button.click(); await tick();
  assert.equal(messages.at(-1).method, 'history.open');
  assert.equal(messages.at(-1).params.id, '9223372036854775806');
  assert.match(env.get('scope').textContent, /Private session/);
});
test('history rejects older replies immediately while a Unicode query is debouncing', async () => {
  const calls = [];
  const env = await environment('history', message => new Promise(resolve => calls.push({ message, resolve })));
  env.get('search').value = '日本語 café';
  env.get('search').dispatchEvent(new Event('input'));
  calls[0].resolve({ id: calls[0].message.id, result: { items: [historyItem('1')], cursor: null, private: false } });
  await tick();
  assert.equal(env.get('history').children.length, 0);
  await new Promise(resolve => setTimeout(resolve, 200));
  assert.equal(calls[1].message.params.query, '日本語 café');
  assert.equal(calls[1].message.params.cursor, null);
  calls[1].resolve({ id: calls[1].message.id, result: { items: [historyItem('2')], cursor: null, private: false } });
  await tick();
  assert.equal(env.get('history').children.length, 1);
  assert.equal(env.get('status').textContent, '1 visit');
});

test('history refresh preserves expanded pages and focused visit controls', async () => {
  let queryCount = 0;
  const env = await environment('history', message => {
    queryCount++;
    const items = message.params.cursor ? [historyItem()] : Array.from({ length: 100 }, (_, index) => historyItem(String(index + 1)));
    return reply(message, { items, cursor: message.params.cursor ? null : 'page-two', private: false });
  });
  env.get('load-more').click(); await tick();
  const focused = env.get('history').children[100].children[0].children[0];
  focused.focus();
  env.context.__broderChanged({ kind: 'settings' }); await tick();
  assert.equal(queryCount, 2, 'unrelated settings changes do not reload history');
  env.context.__broderChanged({ kind: 'history' }); await tick();
  assert.equal(queryCount, 4, 'refresh revalidates both displayed pages');
  assert.equal(env.get('history').children.length, 101);
  assert.equal(env.get('history').children[100].children[0].children[0], focused);
  assert.equal(env.document.activeElement, focused);
});

test('history keeps newest-first order when Load More follows a new visit and refresh', async () => {
  const visit = id => ({ ...historyItem(String(id)), title: `Visit ${id}` });
  const visits = Array.from({ length: 100 }, (_, index) => visit(100 - index));
  const env = await environment('history', message => {
    const start = message.params.cursor ? visits.findIndex(item => item.id === message.params.cursor) : 0;
    return reply(message, { items: visits.slice(start, start + 100), cursor: visits[start + 100]?.id || null, private: false });
  });
  const focused = env.get('history').children[50].children[0].children[0];
  focused.focus();
  visits.unshift(visit(101));
  env.context.__broderChanged({ kind: 'history' }); await tick();
  assert.equal(env.get('history').children[0].children[0].children[0].textContent, 'Visit 101');
  env.get('load-more').click(); await tick();
  assert.deepEqual(env.get('history').children.map(root => root.children[0].children[0].textContent),
    visits.map(item => item.title));
  assert.equal(env.get('history').children[51].children[0].children[0], focused);
  assert.equal(env.document.activeElement, focused);
});

test('settings client forwards dotted-key patches and null resets without merging snapshots', async () => {
  const messages = [];
  const env = await environment(null, message => {
    messages.push(message);
    return reply(message, message.method === 'settings.get' ? settingsFixture() : {});
  });
  const current = await env.client.settings.get();
  assert.equal(current.values['zoom.default'], 1);
  const patch = {
    'zoom.default': null,
    'zoom.sites': { 'https://example.com': null, 'https://other.test': 1.5 },
    'permissions.camera': null,
    'permissions.sites': { 'https://example.com': { camera: null }, 'https://other.test': null },
    'adblock.enabled': false,
  };
  await env.client.settings.patch(patch);
  assert.equal(messages[0].method, 'settings.get');
  assert.equal(messages[1].method, 'settings.patch');
  assert.deepEqual(messages[1].params, patch);
  assert.equal(Object.hasOwn(messages[1].params, 'downloads.directory'), false);
  const controller = new AbortController();
  controller.abort();
  await assert.rejects(env.client.settings.patch({ 'zoom.default': 1.5 }, { signal: controller.signal }), { code: 'cancelled' });
  assert.equal(messages.length, 2);
});

test('settings controls send only changed dotted keys, scoped map entries and reset markers', async () => {
  const messages = [];
  const env = await environment('settings', message => {
    messages.push(message);
    return reply(message, message.method === 'settings.get' ? settingsFixture() : {});
  });
  const change = async (control, value) => { control.value = value; control.dispatchEvent(new Event('change')); await tick(); };
  await change(env.get('default-permissions').children[0].children[1], 'block');
  const site = env.get('site-permissions').children[0];
  assert.equal(site.children[1].children[1].value, 'ask', 'missing per-site value inherits the default');
  await change(site.children[3].children[1], 'block');
  site.children[0].children[1].click(); await tick();
  const zoom = env.get('site-zoom').children[0].children[1];
  await change(zoom.children[0], '1.5');
  zoom.children[1].click(); await tick();
  env.get('adblock-enabled').checked = false;
  env.get('adblock-enabled').dispatchEvent(new Event('change')); await tick();
  const patches = messages.filter(message => message.method === 'settings.patch').map(message => JSON.parse(JSON.stringify(message.params)));
  assert.deepEqual(patches, [
    { 'permissions.location': 'block' },
    { 'permissions.sites': { 'https://example.com': { camera: 'block' } } },
    { 'permissions.sites': { 'https://example.com': null } },
    { 'zoom.sites': { 'https://example.com': 1.5 } },
    { 'zoom.sites': { 'https://example.com': null } },
    { 'adblock.enabled': false },
  ]);
  assert.deepEqual([...new Set(messages.map(message => message.method))].sort(), ['settings.get', 'settings.patch']);
});

test('settings native actions use the command enum independently of writable settings', async () => {
  const messages = [];
  const env = await environment('settings', message => {
    messages.push(message);
    return reply(message, message.method === 'settings.get' ? settingsFixture() : {});
  });
  for (const id of ['default-browser', 'adblock-update', 'system-privacy', 'download-choose', 'profile-reveal']) {
    env.get(id).click(); await tick();
  }
  assert.deepEqual(messages.filter(message => message.method !== 'settings.get').map(message => ({ method: message.method, params: JSON.parse(JSON.stringify(message.params)) })), [
    { method: 'commands.execute', params: { command: 'browser.setDefault' } },
    { method: 'commands.execute', params: { command: 'adblock.update' } },
    { method: 'commands.execute', params: { command: 'system.openPrivacy' } },
    { method: 'commands.execute', params: { command: 'downloads.chooseDirectory' } },
    { method: 'commands.execute', params: { command: 'profile.reveal' } },
  ]);
});

test('settings origin keys remain own data properties, including hostile prototype names', async () => {
  const data = settingsFixture();
  data.values['zoom.sites'] = JSON.parse('{"__proto__":1.25}');
  const messages = [];
  const env = await environment('settings', message => {
    messages.push(message);
    return reply(message, message.method === 'settings.get' ? data : {});
  });
  const control = env.get('site-zoom').children[0].children[1].children[0];
  control.value = '1.5'; control.dispatchEvent(new Event('change')); await tick();
  const sites = messages.find(message => message.method === 'settings.patch').params['zoom.sites'];
  assert.equal(Object.hasOwn(sites, '__proto__'), true);
  assert.equal(sites.__proto__, 1.5);
  assert.equal(Object.getPrototypeOf(sites).polluted, undefined);
  assert.deepEqual(JSON.parse(JSON.stringify(sites)), JSON.parse('{"__proto__":1.5}'));
});

test('native patch validation errors restore the saved control value and keep the page usable', async () => {
  let failPatch;
  const env = await environment('settings', message => {
    if (message.method === 'settings.get') return reply(message, settingsFixture());
    return new Promise(resolve => { failPatch = () => resolve({ id: message.id, error: { code: 'invalid_settings', message: 'Zoom must be between 50% and 300%.' } }); });
  });
  const control = env.get('default-zoom');
  env.context.scrollTo(0, 300);
  control.value = '4'; control.dispatchEvent(new Event('change'));
  assert.equal(control.disabled, true);
  failPatch(); await tick();
  assert.equal(env.get('default-zoom'), control);
  assert.equal(control.disabled, false);
  assert.equal(control.value, '1');
  assert.equal(env.context.scrollY, 300);
  assert.equal(env.get('error').textContent, 'Zoom must be between 50% and 300%.');
});
