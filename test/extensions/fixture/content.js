document.documentElement.dataset.extensionInjected = "yes";
browser.runtime.sendMessage("probe").then(result => {
  document.documentElement.dataset.extensionResult = JSON.stringify(result);
}, error => {
  document.documentElement.dataset.extensionError = String(error);
});
