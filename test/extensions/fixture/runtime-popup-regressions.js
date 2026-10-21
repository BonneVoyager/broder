// A real popup DOM handler; the native test drives it without showing desktop UI.
const incrementButton = document.createElement('button');
incrementButton.id = 'regression-increment';
incrementButton.textContent = 'Increment stored count';
incrementButton.addEventListener('click', async () => {
  const previous = await browser.storage.local.get('popupClickCount');
  const count = (previous.popupClickCount || 0) + 1;
  await browser.storage.local.set({popupClickCount: count});
  const observed = await browser.runtime.sendMessage('regression-click-count');
  document.documentElement.dataset.popupClickCount = String(observed);
});
document.body.append(incrementButton);
