// Manual check: runs the production agent server under Node against the real
// Codex CLI, with test/agent/bridge.mjs standing in for the native bridge.
//
//   node test/agent/live.mjs "why is the sky blue"
//   VERBOSE=1 node test/agent/live.mjs …        also prints the JSON-RPC traffic
//
// It asks the question the way the palette does, then restarts the server and
// reopens the conversation from Codex's own storage to ask a follow-up. It
// uses your own Codex login and quota and leaves one thread in your Codex
// history, so `zig build test` never runs it.
import { randomUUID } from 'node:crypto';
import { createBridge } from './bridge.mjs';

const prompt = process.argv.slice(2).join(' ') || 'Reply with the single word: pong';
const executables = { codex: [process.env.BRODER_CODEX_PATH || 'codex', 'app-server'] };
const verbose = process.env.VERBOSE === '1';
const seconds = since => `${((performance.now() - since) / 1000).toFixed(2)} s`;

/** Follows one response, printing the answer; returns the chat's thread id if it was announced. */
async function follow(response, asked) {
  let thread = null;
  let answered = false;
  for await (const event of response.events()) {
    if (event.type === 'snapshot') thread = event.chat.thread ?? thread;
    else if (event.type === 'thread') thread = event.thread;
    else if (event.type === 'delta') {
      if (!answered) console.error(`[first text after ${seconds(asked)}]`);
      answered = true;
      process.stdout.write(event.text);
    } else if (event.type === 'item' && event.item.kind === 'error') console.error(`\n[error] ${event.item.text}`);
    else if (event.type === 'item' && event.item.label) console.error(`\n[${event.item.label}] ${event.item.detail ?? ''}`);
    else if (event.type === 'item' && event.item.kind === 'assistant' && event.item.done) console.error(`\n[done after ${seconds(asked)}]`);
  }
  return thread;
}

const first = createBridge({ executables, verbose });
const id = randomUUID();
let asked = performance.now();
first.open(id, prompt);
const thread = await follow(first.request('GET', `/api/chats/${id}/stream`), asked);
first.stop();
if (!thread) process.exit(1);

console.error(`\n[restarting; reopening thread ${thread}]`);
const second = createBridge({ executables, verbose, workspace: first.workspace });
asked = performance.now();
const reopened = second.request('GET', `/api/chats/${thread}/stream`);
const { status } = await reopened.head;
const [snapshot] = status === 200 ? await Array.fromAsync(reopened.events()) : [];
console.error(`[status ${status}, ${snapshot?.chat.items.length ?? 0} items after ${seconds(asked)}]`);
for (const item of snapshot?.chat.items ?? []) console.error(`  ${item.kind}: ${(item.text || item.label || '').replace(/\s+/g, ' ').slice(0, 100)}`);
if (status === 200) {
  asked = performance.now();
  await follow(second.request('POST', `/api/chats/${thread}/messages`, { text: 'Repeat my previous message word for word.' }), asked);
}
second.stop();
