// The agent API, as one fetch-style function: Request → Response.
//
//   GET  /api/chats/:id/stream      text/event-stream: a snapshot, then events until the turn ends
//   POST /api/chats/:id/messages    { text } → the same stream, for the turn it starts
//   POST /api/chats/:id/interrupt   {} — asks the running turn to stop
//   GET  /api/chats/:id/model       { models: [{ id, name, efforts, defaultEffort }], model, effort }
//   POST /api/chats/:id/model       { model, effort } → the same, once picked for this chat's later turns and for new chats
//
// A chat id is an unguessable capability: the one the browser minted when it
// opened the agent tab, or the id of the saved conversation behind it. Nothing
// here can create a chat.
import { ChatError } from './chats.js';

const encoder = new TextEncoder();
const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8' } });
const failure = (status, code, message) => json(status, { error: { code, message } });
const frame = event => encoder.encode(`data: ${JSON.stringify(event)}\n\n`);

/** A snapshot followed by live events; the stream ends when the chat is idle. */
function stream(chat, signal) {
  let unsubscribe = null;
  const stop = () => { unsubscribe?.(); unsubscribe = null; };
  const body = new ReadableStream({
    start(controller) {
      controller.enqueue(frame({ type: 'snapshot', chat: chat.snapshot() }));
      if (!chat.active) { controller.close(); return; }
      unsubscribe = chat.subscribe(event => {
        controller.enqueue(frame(event));
        if (event.type === 'state' && !event.active) { stop(); controller.close(); }
      });
      signal?.addEventListener('abort', stop, { once: true });
    },
    cancel: stop,
  });
  return new Response(body, { headers: { 'content-type': 'text/event-stream; charset=utf-8', 'cache-control': 'no-store' } });
}

/** @param {{ chats: { find: (id: string) => Promise<object|null> } }} options */
export function createRouter({ chats }) {
  return async function fetch(request) {
    const { pathname } = new URL(request.url);
    const match = /^\/api\/chats\/([A-Za-z0-9-]{16,64})\/(stream|messages|interrupt|model)$/.exec(pathname);
    if (!match) return failure(404, 'not_found', 'Not found.');
    const [, id, action] = match;
    const method = action === 'model' ? request.method : action === 'stream' ? 'GET' : 'POST';
    if (request.method !== method || !['GET', 'POST'].includes(method)) return failure(405, 'method', 'Method not allowed.');
    let chat;
    try {
      chat = await chats.find(id);
    } catch (error) {
      return failure(503, 'unavailable', String(error?.message || error));
    }
    if (!chat) return failure(404, 'ended', 'This conversation has ended.');

    if (action === 'stream') {
      // A tab is showing the chat: its agent gets ready for the next message.
      chat.warm();
      return stream(chat, request.signal);
    }
    if (action === 'interrupt') { chat.interrupt(); return json(200, {}); }

    let body;
    if (request.method === 'POST') {
      try { body = await request.json(); } catch { return failure(400, 'invalid', 'Malformed request.'); }
    }
    if (action === 'model') {
      try {
        const options = request.method === 'GET' ? await chat.options() : await chat.configure({ model: body?.model, effort: body?.effort });
        return options ? json(200, options) : failure(400, 'invalid', 'That model is not available.');
      } catch (error) {
        return failure(503, 'unavailable', String(error?.message || error));
      }
    }
    try {
      chat.send(body?.text);
    } catch (error) {
      if (error instanceof ChatError) return failure(error.code === 'busy' ? 409 : 400, error.code, error.message);
      throw error;
    }
    return stream(chat, request.signal);
  };
}
