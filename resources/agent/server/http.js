// Adapts the native HTTP front door to a fetch handler. Zig's std.http parses
// each request and passes it here as plain data; the Response travels back as
// a head, text chunks and an end marker.
//
// Bodies cross the WebKit message bridge as strings, so this server speaks
// text (JSON and event streams). Binary bodies would need an encoding here.

/**
 * @param {{
 *   post: (message: object) => void,
 *   fetch: (request: Request) => Response | Promise<Response>,
 *   origin: string,
 *   log?: (level: string, message: string) => void,
 * }} options
 */
export function createHttp({ post, fetch, origin, log = () => {} }) {
  const inflight = new Map();

  async function respond(message, controller) {
    const { id } = message;
    let response;
    try {
      const init = { method: message.method, headers: message.headers ?? {}, signal: controller.signal };
      if (message.body != null && message.method !== 'GET' && message.method !== 'HEAD') init.body = message.body;
      response = await fetch(new Request(new URL(message.url, origin), init));
    } catch (error) {
      log('error', `request failed: ${error?.stack || error}`);
      response = new Response('{"error":{"code":"internal","message":"The agent server failed."}}', { status: 500, headers: { 'content-type': 'application/json; charset=utf-8' } });
    }
    if (controller.signal.aborted) { response.body?.cancel().catch(() => {}); return; }
    post({ op: 'http.head', id, status: response.status, headers: Object.fromEntries(response.headers) });
    if (response.body) {
      const reader = response.body.getReader();
      const decoder = new TextDecoder();
      controller.signal.addEventListener('abort', () => reader.cancel().catch(() => {}), { once: true });
      try {
        for (;;) {
          const { value, done } = await reader.read();
          if (done || controller.signal.aborted) break;
          const data = decoder.decode(value, { stream: true });
          if (data) post({ op: 'http.body', id, data });
        }
      } catch (error) {
        log('error', `response stream failed: ${error?.message || error}`);
      }
    }
    if (!controller.signal.aborted) post({ op: 'http.end', id });
  }

  return {
    /** Native → realm: `{ id, method, url, headers, body }`. */
    request(message) {
      const controller = new AbortController();
      inflight.set(message.id, controller);
      respond(message, controller).finally(() => inflight.delete(message.id));
    },
    /** The client went away; the handler's `request.signal` aborts. */
    abort(id) {
      inflight.get(id)?.abort();
    },
  };
}
