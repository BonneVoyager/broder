// Original fixture; no downloaded extension code or external requests.
const events = [];
for (const [name, event] of Object.entries({
  opened: browser.tabs.onCreated,
  closed: browser.tabs.onRemoved,
  activated: browser.tabs.onActivated,
  moved: browser.tabs.onMoved,
  updated: browser.tabs.onUpdated,
  windowOpened: browser.windows.onCreated,
  windowClosed: browser.windows.onRemoved
})) event.addListener(() => events.push(name));

browser.runtime.onMessage.addListener(async (message) => {
  if (message === "probe") {
    await browser.storage.local.set({fixture: "stored-by-worker"});
    const saved = await browser.storage.local.get("fixture");
    const tabs = await browser.tabs.query({});
    const windows = await browser.windows.getAll();
    let internalNavigationDenied = false;
    try { await browser.tabs.update(tabs[0].id, {url: "origami://settings/"}); }
    catch { internalNavigationDenied = true; }
    return {message: "worker-reply", storage: saved.fixture, tabs: tabs.map(t => ({id: t.id, url: t.url})), windows: windows.length, events: [...events], internalNavigationDenied};
  }
  if (message === "snapshot") return {events: [...events], stored: (await browser.storage.local.get("fixture")).fixture, tabs: (await browser.tabs.query({})).map(t => t.id)};
});
