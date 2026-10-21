// Original cookies fixture. All values are synthetic and all hosts use .test.
const cookieRegressionEvents = [];
if (browser.cookies) browser.cookies.onChanged.addListener(change => {
  // System WebKit currently dispatches this event without changeInfo.
  // Keep the strict opt-in check observable without crashing the worker.
  if (!change?.cookie) cookieRegressionEvents.push({missingChangeInfo: true});
  else if (change.cookie.name === 'extension-cookie') cookieRegressionEvents.push({removed: change.removed});
});
async function cookieRegression() {
  if (!browser.cookies) return {available: false};
  const url = 'https://cookies.example.test/';
  const blockedURL = 'https://blocked.example.test/';
  const rejects = async operation => { try { await operation(); return false; } catch { return true; } };
  const native = await browser.cookies.get({url, name: 'native-cookie'});
  const callback = await new Promise((resolve, reject) => browser.cookies.get({url, name: 'native-cookie'}, cookie => {
    if (browser.runtime.lastError) reject(new Error(browser.runtime.lastError.message)); else resolve(cookie);
  }));
  const stores = await browser.cookies.getAllCookieStores();
  const before = await browser.cookies.getAll({});
  const privateOnly = await browser.cookies.get({url, name: 'private-only-cookie'});
  const written = await browser.cookies.set({url, name: 'extension-cookie', value: 'synthetic-write', secure: true, httpOnly: true, sameSite: 'lax'});
  const read = await browser.cookies.get({url, name: 'extension-cookie'});
  const listed = await browser.cookies.getAll({url, name: 'extension-cookie'});
  const removed = await browser.cookies.remove({url, name: 'extension-cookie'});
  const after = await browser.cookies.get({url, name: 'extension-cookie'});
  return {
    available: true,
    nativeRead: native?.value === 'regular-sentinel' && native.secure && native.httpOnly,
    callbackRead: callback?.value === 'regular-sentinel',
    crud: written?.value === 'synthetic-write' && read?.httpOnly && listed.length === 1 && removed?.name === 'extension-cookie' && after === null,
    blockedRead: await browser.cookies.get({url: blockedURL, name: 'blocked-cookie'}) === null,
    blockedWrite: await rejects(() => browser.cookies.set({url: blockedURL, name: 'blocked-cookie', value: 'forbidden'})),
    blockedRemove: await rejects(() => browser.cookies.remove({url: blockedURL, name: 'blocked-cookie'})),
    filtered: before.length === 1 && before[0].name === 'native-cookie' && before[0].value === 'regular-sentinel',
    privateHidden: privateOnly === null && stores.length === 1 && !stores[0].incognito && stores[0].id === native?.storeId,
    invalidStoreDenied: await rejects(() => browser.cookies.get({url, name: 'native-cookie', storeId: 'ephemeral-999999'})),
  };
}
