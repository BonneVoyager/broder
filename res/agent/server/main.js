// Realm entry point: binds the server to the native bridge. The bridge calls
// `__agent.start(config)` once, then `__agent.dispatch(message)` per message.
import { createServer } from './server.js';

const native = globalThis.webkit.messageHandlers.agent;
const post = message => native.postMessage(message);
let server = null;

Object.defineProperty(globalThis, '__agent', {
  value: Object.freeze({
    start(config) { server ??= createServer({ post, config }); },
    dispatch(message) { server?.dispatch(message); },
  }),
});
post({ op: 'ready' });
