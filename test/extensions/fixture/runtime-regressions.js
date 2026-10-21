// Loaded only by the production runtime regression harness.
const runtimeRegression = {menuClicks: [], actionClicks: []};
let openSidebarOnAction = false;
browser.runtime.onInstalled.addListener(async details => {
  const previous = await browser.storage.local.get(['installCount', 'installReasons']);
  await browser.storage.local.set({installCount: (previous.installCount || 0) + 1, installReasons: [...(previous.installReasons || []), details.reason]});
});
browser.contextMenus.onClicked.addListener((info, tab) => {
  runtimeRegression.menuClicks.push({id: info.menuItemId, tab: tab?.id, page: info.pageUrl});
});
browser.action.onClicked.addListener(async tab => {
  if (openSidebarOnAction) browser.sidePanel.open({tabId: tab.id}).catch(error => { runtimeRegression.sidebarError = String(error); });
  const activeTabs = await browser.tabs.query({active: true, lastFocusedWindow: true});
  runtimeRegression.actionClicks.push({id: tab.id, url: tab.url, activeTabs: activeTabs.map(active => ({id: active.id, url: active.url}))});
});
async function runtimeRegressionMessage(message) {
  if (message === 'regression-cookies') return cookieRegression();
  if (message === 'regression-cookie-events') return cookieRegressionEvents;
  if (message === 'regression-menu-create') {
    await browser.contextMenus.removeAll();
    await new Promise((resolve, reject) => browser.contextMenus.create({id: 'fixture-menu', title: 'Original context command', contexts: ['all']}, () => {
      if (browser.runtime.lastError) reject(new Error(browser.runtime.lastError.message)); else resolve();
    }));
    return true;
  }
  if (message === 'regression-menu-update') {
    await browser.contextMenus.update('fixture-menu', {title: 'Updated context command'});
    return true;
  }
  if (message === 'regression-menu-remove') {
    await browser.contextMenus.removeAll();
    return true;
  }
  if (message === 'regression-state') return runtimeRegression;
  if (message === 'regression-isolation') return (await browser.storage.local.get('isolation')).isolation;
  if (message === 'regression-click-count') return (await browser.storage.local.get('popupClickCount')).popupClickCount;
  if (message === 'regression-lifecycle') return await browser.storage.local.get(['installCount', 'installReasons', 'lifecycleSentinel']);
  if (message === 'regression-sidebar-arm') { openSidebarOnAction = true; return true; }
  if (message === 'regression-sidebar-disarm') { openSidebarOnAction = false; return true; }
}
