browser.runtime.sendMessage("snapshot").then(result => {
  document.documentElement.dataset.popupResult = JSON.stringify(result);
});
