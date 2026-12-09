// The JavaScript suites' test runner. test/fixture.zig serves the repository
// and opens runner.html in a web view; tests run one at a time, and each
// result goes back to the fixture, which prints it and exits once all are done.

const tests = [];
const cleanups = [];
let unhandled = [];

/** Registers a test. `fn` gets `t`, whose `after(fn)` runs once the test ends. */
export function test(name, fn) {
  tests.push({ name, fn });
}

/** Runs after every test, passed or not. */
export function afterEach(fn) {
  cleanups.push(fn);
}

export class AssertionError extends Error {
  name = 'AssertionError';
}

const show = value => {
  if (typeof value === 'string') return JSON.stringify(value);
  if (typeof value === 'function') return `[function ${value.name}]`;
  try {
    return JSON.stringify(value, (_, v) => typeof v === 'bigint' ? `${v}n` : v) ?? String(value);
  } catch {
    return String(value);
  }
};
const fail = (message, fallback) => {
  throw new AssertionError(message ?? fallback());
};
const kind = value => Object.prototype.toString.call(value);

/** Deep equality on values, regardless of which window made them. */
function same(actual, expected) {
  if (Object.is(actual, expected)) return true;
  if (typeof actual !== 'object' || typeof expected !== 'object' || actual === null || expected === null) return false;
  if (kind(actual) !== kind(expected)) return false;
  if (actual instanceof Date || kind(actual) === '[object Date]') return actual.getTime() === expected.getTime();
  if (kind(actual) === '[object RegExp]') return String(actual) === String(expected);
  const keys = Object.keys(actual);
  if (keys.length !== Object.keys(expected).length) return false;
  return keys.every(key => Object.hasOwn(expected, key) && same(actual[key], expected[key]));
}

/** Whether `error` is what `expected` describes, as node:assert decides it. */
function matches(error, expected) {
  if (expected === undefined) return true;
  if (expected instanceof RegExp) return expected.test(String(error));
  if (typeof expected === 'function') return expected.prototype !== undefined && error instanceof expected || expected(error) === true;
  return Object.keys(expected).every(key => expected[key] instanceof RegExp && typeof error?.[key] === 'string'
    ? expected[key].test(error[key])
    : same(error?.[key], expected[key]));
}

/** The node:assert/strict calls the suites use. */
export const assert = {
  ok(value, message) {
    if (!value) fail(message, () => `expected a truthy value, got ${show(value)}`);
  },
  equal(actual, expected, message) {
    if (!Object.is(actual, expected)) fail(message, () => `expected ${show(expected)}, got ${show(actual)}`);
  },
  notEqual(actual, expected, message) {
    if (Object.is(actual, expected)) fail(message, () => `expected anything but ${show(expected)}`);
  },
  deepEqual(actual, expected, message) {
    if (!same(actual, expected)) fail(message, () => `expected ${show(expected)}\n       got ${show(actual)}`);
  },
  match(text, pattern, message) {
    if (typeof text !== 'string' || !pattern.test(text)) fail(message, () => `${show(text)} does not match ${pattern}`);
  },
  doesNotMatch(text, pattern, message) {
    if (typeof text !== 'string' || pattern.test(text)) fail(message, () => `${show(text)} matches ${pattern}`);
  },
  throws(fn, expected, message) {
    try {
      fn();
    } catch (error) {
      if (!matches(error, expected)) fail(message, () => `unexpected error: ${error?.stack ?? show(error)}`);
      return;
    }
    fail(message, () => 'expected an error');
  },
  async rejects(promise, expected, message) {
    try {
      await (typeof promise === 'function' ? promise() : promise);
    } catch (error) {
      if (!matches(error, expected)) fail(message, () => `rejected with ${show({ name: error?.name, message: error?.message, code: error?.code })}, expected ${show(expected)}`);
      return;
    }
    fail(message, () => 'expected a rejection');
  },
};

/** Reports errors no test caught, from this window and from `target`, a frame's window. */
export function watch(target) {
  target.addEventListener('error', event => unhandled.push(event.error ?? event.message));
  target.addEventListener('unhandledrejection', event => unhandled.push(event.reason));
}
watch(window);

// Reports go out one at a time, in order.
let reports = Promise.resolve();
function report(path, body) {
  reports = reports.then(() => fetch(path, { method: 'POST', body }).catch(() => {}));
  return reports;
}
const describe = error => error?.stack && error.name !== 'AssertionError'
  ? `${error.name}: ${error.message}\n${error.stack}`
  : error?.message ?? String(error);
for (const level of ['log', 'warn', 'error']) {
  const original = console[level];
  console[level] = (...values) => {
    original.apply(console, values);
    report('/harness/log', values.map(value => typeof value === 'string' ? value : show(value)).join(' '));
  };
}

const timeout = 30_000;

async function runOne({ name, fn }) {
  const after = [];
  const t = { name, after: hook => after.push(hook) };
  let error = null;
  let timer;
  try {
    await Promise.race([
      fn(t),
      new Promise((_, reject) => { timer = setTimeout(() => reject(new Error(`timed out after ${timeout / 1000} s`)), timeout); }),
    ]);
  } catch (caught) {
    error = caught;
  } finally {
    clearTimeout(timer);
  }
  for (const hook of [...after.reverse(), ...cleanups]) {
    try {
      await hook();
    } catch (caught) {
      error ??= caught;
    }
  }
  // Errors nobody caught show up a moment later.
  await new Promise(resolve => setTimeout(resolve, 0));
  if (!error && unhandled.length) error = new Error(`uncaught: ${unhandled.map(describe).join('\n')}`);
  unhandled = [];
  await report('/harness/report', JSON.stringify({ name, ok: !error, error: error ? describe(error) : '' }));
}

/** Imports each suite (a path under test/), then runs every test they registered. */
export async function run(suites) {
  try {
    for (const suite of suites) await import(`/test/${suite}`);
    if (tests.length === 0) throw new Error(`no tests in ${suites.join(', ')}`);
    for (const entry of tests) await runOne(entry);
    await report('/harness/done', '');
  } catch (error) {
    await report('/harness/done', describe(error));
  }
}
