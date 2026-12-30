// The agent server. It runs in its own JavaScript realm (a hidden, network-less
// WebKit page) and owns the agents, prompts and streaming. Its only contact
// with the outside is the native bridge:
//
//   realm → native   post({ op })       http.head / http.body / http.end,
//                                       process.spawn / process.write / process.kill, log
//   native → realm   dispatch({ type }) http.request / http.abort, process, chat.open, chat.close, warm
//
// The bridge exposes this server to agent tabs as HTTP on a loopback port.
import { createChats } from './chats.js';
import { createHarnesses } from './harness/index.js';
import { createHttp } from './http.js';
import { createProcesses } from './processes.js';
import { createRouter } from './router.js';

/**
 * @param {{
 *   post: (message: object) => void,
 *   config: { origin: string, workspace: string, version: string, idle?: number, grace?: number },
 *     `idle` is how long an unused harness process is kept, and `grace` how long a chat
 *     outlives its last tab, in milliseconds.
 * }} options
 */
export function createServer({ post, config }) {
  const log = (level, message) => post({ op: 'log', level, message: String(message) });
  const processes = createProcesses(post);
  const harnesses = createHarnesses({
    processes,
    workspace: config.workspace,
    client: { name: 'origami', title: 'Origami', version: config.version },
    idle: config.idle,
    log,
  });
  const chats = createChats({ harnesses, grace: config.grace, log });
  const fetch = createRouter({ chats });
  const http = createHttp({ post, fetch, origin: config.origin, log });

  return {
    fetch,
    dispatch(message) {
      try {
        switch (message?.type) {
          case 'http.request': http.request(message); break;
          case 'http.abort': http.abort(message.id); break;
          case 'process': processes.dispatch(message); break;
          case 'chat.open': chats.open(message); break;
          case 'chat.close': chats.release(message.id, message.next); break;
          case 'warm': harnesses.get(message.harness)?.warm(); break;
          default: log('warn', `unknown message: ${message?.type}`);
        }
      } catch (error) {
        log('error', `${message?.type}: ${error?.stack || error}`);
      }
    },
  };
}
