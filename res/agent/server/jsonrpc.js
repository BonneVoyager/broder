// Line-delimited JSON-RPC, as agent app servers speak it over stdio. The peer
// may omit the "jsonrpc" member; ids decide whether a message is a request,
// a response or a notification.

export class RpcError extends Error {
  constructor(error) {
    super(typeof error?.message === 'string' && error.message ? error.message : 'The agent request failed.');
    this.name = 'RpcError';
    this.code = error?.code;
    this.data = error?.data;
  }
}

/**
 * @param {{
 *   write: (line: string) => void,
 *   onNotification?: (method: string, params: any) => void,
 *   onRequest?: (method: string, params: any) => any,
 *   onInvalid?: (line: string) => void,
 * }} options `onRequest` returns the result, or throws to reply with an error.
 */
export function createRpc({ write, onNotification, onRequest, onInvalid }) {
  const pending = new Map();
  let sequence = 0;
  let buffer = '';
  let closed = null;

  const send = message => write(`${JSON.stringify(message)}\n`);

  async function answer(id, method, params) {
    try {
      if (!onRequest) throw new RpcError({ code: -32601, message: `Unsupported request: ${method}` });
      send({ id, result: (await onRequest(method, params)) ?? {} });
    } catch (error) {
      send({ id, error: { code: Number.isInteger(error?.code) ? error.code : -32603, message: String(error?.message || error) } });
    }
  }

  function handle(line) {
    let message;
    try { message = JSON.parse(line); } catch { onInvalid?.(line); return; }
    if (!message || typeof message !== 'object') { onInvalid?.(line); return; }
    const hasId = typeof message.id === 'string' || typeof message.id === 'number';
    if (typeof message.method === 'string') {
      if (hasId) answer(message.id, message.method, message.params);
      else onNotification?.(message.method, message.params);
    } else if (hasId && pending.has(message.id)) {
      const { resolve, reject } = pending.get(message.id);
      pending.delete(message.id);
      if (message.error) reject(new RpcError(message.error)); else resolve(message.result);
    }
  }

  return {
    request(method, params) {
      if (closed) return Promise.reject(closed);
      const id = ++sequence;
      return new Promise((resolve, reject) => {
        pending.set(id, { resolve, reject });
        try { send({ id, method, params }); } catch (error) { pending.delete(id); reject(error); }
      });
    },
    notify(method, params) {
      if (!closed) send(params === undefined ? { method } : { method, params });
    },
    /** Feed raw output; complete lines are handled, a trailing partial line waits. */
    receive(text) {
      buffer += text;
      let end;
      while ((end = buffer.indexOf('\n')) >= 0) {
        const line = buffer.slice(0, end).trim();
        buffer = buffer.slice(end + 1);
        if (line) handle(line);
      }
    },
    /** The transport ended: every outstanding and future request fails with `reason`. */
    close(reason) {
      if (closed) return;
      closed = reason instanceof Error ? reason : new Error(String(reason || 'The agent connection closed.'));
      for (const { reject } of pending.values()) reject(closed);
      pending.clear();
    },
  };
}
