// Loaded only by the production runtime regression harness. Written against
// `chrome`, as a Chrome Web Store extension is, to exercise extension_compat.js.
const compatRegression = {};
async function compatRegressionMessage(message) {
  if (message === 'regression-compat') {
    let foreignHost;
    try { await chrome.runtime.sendNativeMessage('com.example.host', {}); foreignHost = 'answered'; } catch (error) { foreignHost = String(error.message); }
    return {
      reasons: chrome.runtime.OnInstalledReason,
      updateEvent: typeof chrome.runtime.onUpdateAvailable.addListener,
      redirect: chrome.identity.getRedirectURL('oauth2'),
      idle: await chrome.idle.queryState(60),
      primaryDisplays: (await chrome.system.display.getInfo()).filter(display => display.isPrimary && display.bounds.width > 0).length,
      notification: await chrome.notifications.create('fixture-notice', {type: 'basic', title: 'Original title', message: 'Original message', iconUrl: 'icon.png'}),
      shown: Object.keys(await chrome.notifications.getAll()),
      cleared: await chrome.notifications.clear('fixture-notice'),
      foreignHost,
    };
  }
  if (message === 'regression-offscreen') {
    const report = {before: await chrome.offscreen.hasDocument()};
    try { await chrome.offscreen.createDocument({url: 'https://example.test/', reasons: ['DOM_PARSER'], justification: 'Original fixture'}); } catch (error) { report.foreign = String(error.message); }
    await chrome.offscreen.createDocument({url: 'popup.html', reasons: ['DOM_PARSER'], justification: 'Original fixture'});
    report.open = await chrome.offscreen.hasDocument();
    // The document's own script has run by the time createDocument resolves.
    report.contexts = await chrome.runtime.getContexts({contextTypes: ['OFFSCREEN_DOCUMENT'], documentUrls: ['/popup.html']});
    report.otherContexts = (await chrome.runtime.getContexts({contextTypes: ['POPUP']})).length;
    try { await chrome.offscreen.createDocument({url: 'popup.html', reasons: ['DOM_PARSER'], justification: 'Original fixture'}); } catch (error) { report.second = String(error.message); }
    await chrome.offscreen.closeDocument();
    report.closed = !(await chrome.offscreen.hasDocument());
    // Chrome's callback form reports failure through runtime.lastError.
    report.callbackError = await new Promise(resolve => chrome.offscreen.closeDocument(() => resolve(chrome.runtime.lastError?.message)));
    return report;
  }
  if (message.startsWith('regression-tabcapture')) {
    const outcome = promise => promise.then(value => ({value}), error => ({failure: String(error.message)}));
    const [tab] = await chrome.tabs.query({});
    if (message === 'regression-tabcapture-id') return outcome(chrome.tabCapture.getMediaStreamId({targetTabId: tab.id}));
    // What the worker sees while one of the extension's pages holds a captured tab.
    if (message === 'regression-tabcapture-live') return {
      tab: tab.id,
      captured: await chrome.tabCapture.getCapturedTabs(),
      again: await outcome(chrome.tabCapture.getMediaStreamId({targetTabId: tab.id})),
      capture: typeof chrome.tabCapture.capture,
    };
    return {
      shape: [typeof chrome.tabCapture.getMediaStreamId, typeof chrome.tabCapture.onStatusChanged.addListener, chrome.tabCapture.TabCaptureState.ACTIVE].join('/'),
      captured: await outcome(chrome.tabCapture.getCapturedTabs()),
      zoom: await chrome.tabs.getZoom(tab.id),
      targeted: await outcome(chrome.tabCapture.getMediaStreamId({targetTabId: tab.id})),
      active: await outcome(chrome.tabCapture.getMediaStreamId()),
      unknownTab: await outcome(chrome.tabCapture.getMediaStreamId({targetTabId: 987654})),
      missingConsumer: await outcome(chrome.tabCapture.getMediaStreamId({targetTabId: tab.id, consumerTabId: 987654})),
      websiteConsumer: await outcome(chrome.tabCapture.getMediaStreamId({targetTabId: tab.id, consumerTabId: tab.id})),
      // Chrome's callback form reports failure through runtime.lastError.
      callback: await new Promise(resolve => chrome.tabCapture.getMediaStreamId({targetTabId: 987654}, id => resolve(chrome.runtime.lastError?.message ?? id))),
      focused: await outcome(chrome.windows.update(tab.windowId, {focused: true}).then(() => true)),
    };
  }
  if (message === 'regression-auth-silent') {
    try { await chrome.identity.launchWebAuthFlow({url: 'https://auth.example.test/authorize', interactive: false}); return 'answered'; } catch (error) { return String(error.message); }
  }
  if (message === 'regression-auth-start') {
    compatRegression.auth = 'waiting';
    chrome.identity.launchWebAuthFlow({url: 'https://auth.example.test/authorize?state=fixture', interactive: true}, url => {
      compatRegression.auth = chrome.runtime.lastError ? {failure: chrome.runtime.lastError.message} : {url};
    });
    return true;
  }
  if (message === 'regression-auth-result') return compatRegression.auth;
  if (message === 'regression-unreviewed') {
    try { return await chrome.idle.queryState(60); } catch (error) { return String(error.message); }
  }
}
