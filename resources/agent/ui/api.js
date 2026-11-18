// HTTP client for one chat. The chat id in this page's address is the only
// credential: `/<agent>/threads/<id>` talks to `/api/chats/<id>/…` on the same origin.

export class ApiError extends Error {
  constructor(status, code, message) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
  }
}

/** Parses a `text/event-stream` body of `data: <json>` frames into events. */
export async function* events(body) {
  const reader = body.getReader();
  const decoder = new TextDecoder();
  let buffer = '';
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) return;
      buffer += decoder.decode(value, { stream: true });
      let end;
      while ((end = buffer.indexOf('\n\n')) >= 0) {
        const frame = buffer.slice(0, end);
        buffer = buffer.slice(end + 2);
        const data = frame.split('\n').filter(line => line.startsWith('data:')).map(line => line.slice(line[5] === ' ' ? 6 : 5)).join('\n');
        if (data) yield JSON.parse(data);
      }
    }
  } finally {
    reader.cancel().catch(() => {});
  }
}

/** @param {string} chat @param {typeof fetch} [fetcher] */
export function createApi(chat, fetcher = (...args) => fetch(...args)) {
  const base = `/api/chats/${encodeURIComponent(chat)}`;

  async function send(path, init) {
    const response = await fetcher(`${base}/${path}`, init);
    if (response.ok) return response;
    let error;
    try { error = (await response.json()).error; } catch { /* not JSON: use the status */ }
    throw new ApiError(response.status, error?.code ?? 'failed', error?.message ?? 'The agent server could not be reached.');
  }
  const post = (path, body) => send(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });

  return {
    /** The transcript so far, then live events until the running turn ends. */
    stream: async signal => events((await send('stream', { signal })).body),
    /** Starts a turn; yields the same events as `stream`. */
    message: async text => events((await post('messages', { text })).body),
    interrupt: () => post('interrupt', {}),
    /** The models the agent offers and the one this chat's next turn uses. */
    options: async () => (await send('model')).json(),
    /** Picks the model and reasoning effort for this chat's later turns, and for new chats. */
    configure: async choice => (await post('model', choice)).json(),
  };
}
