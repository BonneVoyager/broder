// Strict engine conformance probe, invoked only by run-runtime.py --storage-quota.
// Uses a disposable extension/store. It never logs values from a user profile.
const area = browser.storage.local;
const results = [];
const encoder = new TextEncoder();
const bytes = value => encoder.encode(value).length;
const size = data => Object.entries(data).reduce((sum, [key, value]) => sum + bytes(key) + bytes(JSON.stringify(value)), 0);
async function check(name, run) {
  try { await run(); results.push({name, pass: true}); }
  catch (error) { results.push({name, pass: false, detail: String(error)}); }
}
function expect(value, message) { if (!value) throw new Error(message); }
const key = 'broderQuotaProbe';
const unicodeKey = 'broderQuotaKey-é-Ā-😀';
const preserved = await area.get('lifecycleSentinel');
await check('all-key and selected-key sizes both count UTF-8 bytes', async () => {
  const data = {[unicodeKey]: 'éĀ😀\u0000'};
  await area.set(data);
  const selected = await area.getBytesInUse(unicodeKey);
  const total = await area.getBytesInUse();
  const expected = size(await area.get());
  expect(selected === size(data), `selected ${selected}, expected ${size(data)}`);
  expect(total === expected, `total ${total}, expected ${expected}`);
});
await area.remove(unicodeKey);
for (const [name, before, after] of [
  ['BMP Unicode shrinks to ASCII without a false quota', 'Ā'.repeat(4096), 'x'],
  ['emoji shrinks to an empty string without a false quota', '😀'.repeat(2048), ''],
  ['nested Unicode JSON shrinks without a false quota', {a: ['Ā'.repeat(4096)]}, {a: []}],
]) {
  await check(name, async () => {
    await area.set({[key]: before});
    await area.set({[key]: after});
    expect(JSON.stringify((await area.get(key))[key]) === JSON.stringify(after), 'replacement was not saved');
  });
  await area.remove(key);
}
await check('an exact-limit ASCII value succeeds and one more byte is rejected atomically', async () => {
  const available = area.QUOTA_BYTES - size(await area.get()) - bytes(key) - 2;
  expect(available > 0, 'fixture baseline exceeds quota');
  await area.set({[key]: 'x'.repeat(available)});
  expect(await area.getBytesInUse() === area.QUOTA_BYTES, 'exact quota accounting differs');
  let rejected = false;
  try { await area.set({[key]: 'x'.repeat(available + 1)}); } catch (error) {
    rejected = /quota/i.test(String(error));
  }
  expect(rejected, 'one byte above quota was accepted');
  expect((await area.get(key))[key].length === available, 'rejected replacement changed storage');
});
await area.remove(key);
await check('an oversized multibyte value cannot bypass the byte quota', async () => {
  const available = area.QUOTA_BYTES - size(await area.get()) - bytes(key) - 2;
  // U+4E00 takes three UTF-8 bytes, versus two bytes in WebKit's string buffer.
  const value = '一'.repeat(Math.floor(available / 3) + 1);
  let rejected = false;
  try { await area.set({[key]: value}); } catch (error) {
    rejected = /quota/i.test(String(error));
  }
  expect(rejected, 'a UTF-8 value above quota was accepted');
  expect(!Object.hasOwn(await area.get(key), key), 'rejected insertion changed storage');
});
await area.remove(key);
await check('quota probes preserve unrelated persistent data', async () => {
  expect(JSON.stringify(await area.get('lifecycleSentinel')) === JSON.stringify(preserved), 'sentinel changed');
});
return results;
