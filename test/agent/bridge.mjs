// Node stand-in for the native bridge (src/agent.zig): it starts harness
// processes, and it carries HTTP requests into the server and its responses
// back out through the same serialized messages the real bridge uses.
import { spawn } from 'node:child_process';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createServer } from '../../resources/agent/server/server.js';

/** One streamed response: an async queue of body text that ends with the response. */
function createResponse() {
  const chunks = [];
  let wake = null;
  let ended = false;
  let resolveHead;
  const head = new Promise(resolve => { resolveHead = resolve; });
  const notify = () => { wake?.(); wake = null; };
  async function* body() {
    for (;;) {
      while (chunks.length) yield chunks.shift();
      if (ended) return;
      await new Promise(resolve => { wake = resolve; });
    }
  }
  return {
    head,
    setHead: resolveHead,
    push(data) { chunks.push(data); notify(); },
    end() { ended = true; notify(); },
    body,
    async text() { let text = ''; for await (const chunk of body()) text += chunk; return text; },
    /** Parsed `data:` frames of an event stream, as they arrive. */
    async *events() {
      let buffer = '';
      for await (const chunk of body()) {
        buffer += chunk;
        let end;
        while ((end = buffer.indexOf('\n\n')) >= 0) {
          const frame = buffer.slice(0, end);
          buffer = buffer.slice(end + 2);
          if (frame.startsWith('data: ')) yield JSON.parse(frame.slice(6));
        }
      }
    },
  };
}

/**
 * @param {{ executables: Record<string, string[]>, verbose?: boolean, idle?: number, grace?: number, workspace?: string }} options
 *   `executables` maps a harness id to its command line, like the native launch table.
 *   `idle` shortens how long an unused harness process is kept, and `grace` how long a
 *   chat outlives its last tab; `workspace` reuses a
 *   directory, as a restarted browser does.
 */
export function createBridge({ executables, verbose = false, idle, grace, workspace = mkdtempSync(join(tmpdir(), 'broder-agent-')) }) {
  const children = new Map();
  const responses = new Map();
  const posted = [];
  const logs = [];
  let sequence = 0;
  let server;

  function post(message) {
    posted.push(message);
    switch (message.op) {
      case 'log':
        logs.push(message);
        if (verbose) console.error(`[${message.level}] ${message.message}`);
        break;
      case 'http.head': responses.get(message.id)?.setHead({ status: message.status, headers: message.headers }); break;
      case 'http.body': responses.get(message.id)?.push(message.data); break;
      case 'http.end': responses.get(message.id)?.end(); responses.delete(message.id); break;
      case 'process.spawn': {
        const event = (name, extra) => server.dispatch({ type: 'process', process: message.process, event: name, ...extra });
        const command = executables[message.harness];
        if (!command) { queueMicrotask(() => event('exit', { message: `${message.harness} is not installed.` })); break; }
        const child = spawn(command[0], command.slice(1), { stdio: ['pipe', 'pipe', 'pipe'], cwd: workspace });
        children.set(message.process, child);
        child.stdout.setEncoding('utf8').on('data', data => { if (verbose) process.stderr.write(`← ${data}`); event('stdout', { data }); });
        child.stderr.setEncoding('utf8').on('data', data => event('stderr', { data }));
        child.on('error', error => { children.delete(message.process); event('exit', { message: error.message }); });
        child.on('close', code => { if (children.delete(message.process)) event('exit', { code: code ?? undefined }); });
        break;
      }
      case 'process.write':
        if (verbose) process.stderr.write(`→ ${message.data}`);
        children.get(message.process)?.stdin.write(message.data);
        break;
      case 'process.kill': children.get(message.process)?.kill(); break;
    }
  }

  server = createServer({ post, config: { origin: 'http://127.0.0.1:1', workspace, version: '0.0.0-test', idle, grace } });

  return {
    server,
    workspace,
    posted,
    logs,
    /** What the browser does when the tab showing a chat closes, or goes elsewhere: to the chat `next`, if it is one. */
    close(id, next) { server.dispatch({ type: 'chat.close', id, next }); },
    /** What the palette does while a question is the first candidate. */
    warm(harness = 'codex') { server.dispatch({ type: 'warm', harness }); },
    /** The JSON-RPC requests written to harness processes so far, optionally of one method. */
    sent(method) {
      const all = posted.filter(message => message.op === 'process.write').map(message => JSON.parse(message.data));
      return method ? all.filter(message => message.method === method) : all;
    },
    /** What the palette does when an agent row is activated. */
    open(id, prompt, harness = 'codex') { server.dispatch({ type: 'chat.open', id, harness, prompt }); },
    /** One HTTP request, serialized as the native front door does it. */
    request(method, url, body) {
      const id = ++sequence;
      const response = createResponse();
      responses.set(id, response);
      server.dispatch({ type: 'http.request', id, method, url, headers: body === undefined ? {} : { 'content-type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) });
      return Object.assign(response, { id, abort: () => { server.dispatch({ type: 'http.abort', id }); response.end(); } });
    },
    stop() { for (const child of children.values()) child.kill(); },
  };
}
