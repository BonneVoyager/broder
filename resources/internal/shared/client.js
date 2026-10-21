const pending = new Map();
const listeners = new Set();
let sequence = 0;

export class BridgeError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'BridgeError';
    this.code = code;
  }
}

export function request(method, params = {}, { signal, timeout = 15000 } = {}) {
  const bridge = globalThis.webkit?.messageHandlers?.broder;
  if (!bridge?.postMessage) return Promise.reject(new BridgeError('unavailable', 'This page must be opened inside Broder. The browser connection is unavailable.'));
  if (signal?.aborted) return Promise.reject(new BridgeError('cancelled', 'Request cancelled.'));
  if (pending.size >= 32) return Promise.reject(new BridgeError('busy', 'Too many requests. Please try again.'));
  const id = `${Date.now().toString(36)}-${++sequence}`;
  const message = { version: 1, document: globalThis.__broderDocument, id, method, params };
  try {
    if (new TextEncoder().encode(JSON.stringify(message)).length > 65536) {
      return Promise.reject(new BridgeError('too_large', 'This request is too large.'));
    }
  } catch {
    return Promise.reject(new BridgeError('invalid', 'This request could not be encoded.'));
  }
  return new Promise((resolve, reject) => {
    let settled = false;
    let timer;
    const finish = (error, value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      signal?.removeEventListener('abort', abort);
      pending.delete(id);
      if (error) reject(error); else resolve(value);
    };
    const abort = () => finish(new BridgeError('cancelled', 'Request cancelled.'));
    pending.set(id, abort);
    signal?.addEventListener('abort', abort, { once: true });
    timer = setTimeout(() => finish(new BridgeError('timeout', 'Broder did not respond. Please try again.')), timeout);
    try {
      Promise.resolve(bridge.postMessage(message)).then(reply => {
        if (!reply || reply.id !== id || (!Object.hasOwn(reply, 'result') && !reply.error)) {
          finish(new BridgeError('invalid_reply', 'Broder returned an invalid response.'));
        } else if (reply.error) {
          finish(new BridgeError(String(reply.error.code || 'failed'), String(reply.error.message || 'The request failed.')));
        } else finish(null, reply.result);
      }, error => finish(new BridgeError('failed', error?.message || 'The browser connection failed.')));
    } catch (error) {
      finish(new BridgeError('failed', error?.message || 'The browser connection failed.'));
    }
  });
}

// Writable settings are one dotted-key JSON object. Validation and merge/reset
// semantics belong to the native service; the client forwards only this patch.
export const settings = Object.freeze({
  get: options => request('settings.get', {}, options),
  patch: (values, options) => request('settings.patch', values, options),
});

export function subscribe(kind, listener) {
  const entry = { kind, listener };
  listeners.add(entry);
  return () => listeners.delete(entry);
}

globalThis.__broderChanged = event => {
  if (!event || (event.kind !== 'settings' && event.kind !== 'history' && event.kind !== 'extensions')) return;
  for (const entry of listeners) if (entry.kind === event.kind) entry.listener();
};

globalThis.addEventListener('pagehide', () => {
  for (const cancel of pending.values()) cancel();
});
globalThis.addEventListener('pageshow', () => {
  for (const entry of listeners) entry.listener();
});
globalThis.document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'visible') for (const entry of listeners) entry.listener();
});
