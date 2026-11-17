// Chat sessions: one transcript per agent tab. The transcripts here are a
// cache; the harness saves each conversation as a thread of its own, and a
// chat this realm no longer has is read back from there by its thread id.
//
// A transcript is an ordered list of items:
//   { id, kind: 'user', text }
//   { id, kind: 'assistant', text, done }
//   { id, kind: 'activity', label, detail?, text?, done }     reasoning, searches, tools
//   { id, kind: 'error', text }
// and it changes through these events, which are also what subscribers receive:
//   { type: 'item', item }          insert, or merge into the item with that id
//   { type: 'delta', id, text }     append to an item's text
//   { type: 'state', active }       a turn started or ended
//   { type: 'thread', thread }      the id that reopens this conversation later

export const maxPromptLength = 32_000;
const maxChats = 64;
const identifier = /^[A-Za-z0-9-]{16,64}$/;

export class ChatError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'ChatError';
    this.code = code;
  }
}

/**
 * @param {string|null} saved the thread of a conversation to continue, for a chat read back from the harness
 * @param {(thread: string) => void} named called when a new chat learns its thread
 */
function createChat(id, harness, log, saved, named) {
  let items = [];
  const listeners = new Set();
  let active = false;
  let sequence = 0;
  let thread = saved;
  let session = null;

  function emit(event) {
    if (event.type === 'item') {
      const index = items.findIndex(item => item.id === event.item.id);
      if (index < 0) items.push({ text: '', ...event.item }); else items[index] = { ...items[index], ...event.item };
    } else if (event.type === 'delta') {
      const item = items.find(candidate => candidate.id === event.id);
      if (!item) return;
      item.text += event.text;
    } else if (event.type === 'state') {
      active = event.active;
    } else if (event.type === 'thread') {
      thread = event.thread;
      named(thread);
    }
    for (const listener of [...listeners]) {
      try { listener(event); } catch (error) { log('warn', `chat listener failed: ${error?.message || error}`); }
    }
  }
  const begin = () => session ??= harness.createSession({ thread, emit: event => { if (active || event.type === 'thread') emit(event); } });

  // A stopped or failed turn can leave items the harness never completed.
  function settle() {
    for (const item of items) if (item.done === false) emit({ type: 'item', item: { id: item.id, done: true } });
    emit({ type: 'state', active: false });
  }

  return {
    id,
    get active() { return active; },
    snapshot() {
      return { id, thread, harness: { id: harness.id, name: harness.name }, active, items: items.map(item => ({ ...item })) };
    },
    /** `listener` receives every later event; returns the unsubscribe function. */
    subscribe(listener) {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    /** Reads the saved conversation; false when the harness has none by that id. */
    async load() {
      const history = await begin().history();
      if (history) items = history.map(item => ({ text: '', ...item }));
      return Boolean(history);
    },
    send(text) {
      if (typeof text !== 'string' || !text.trim()) throw new ChatError('invalid', 'Type a message first.');
      if (text.length > maxPromptLength) throw new ChatError('too_long', 'That message is too long.');
      if (active) throw new ChatError('busy', 'Wait for the current answer to finish.');
      emit({ type: 'item', item: { id: `local-${++sequence}`, kind: 'user', text } });
      emit({ type: 'state', active: true });
      begin().send(text).catch(error => {
        emit({ type: 'item', item: { id: `local-${++sequence}`, kind: 'error', text: String(error?.message || error) } });
      }).then(settle);
    },
    interrupt() {
      if (!active || !session) return;
      session.interrupt().catch(error => log('warn', `interrupt failed: ${error?.message || error}`));
    },
    /** The models this chat's agent offers and the one its next turn uses. */
    options: () => harness.options?.() ?? Promise.resolve({ models: [], model: null, effort: null }),
    /** Picks the model and effort for the agent's later turns, in every chat; null if it has no such pair. */
    configure: choice => harness.configure?.(choice) ?? Promise.resolve(null),
    /** A tab shows this chat: the next message should not wait for the agent to start. */
    warm() {
      if (!active) begin().warm();
    },
    close() {
      session?.close();
      session = null;
      listeners.clear();
    },
  };
}

/** @param {{ harnesses: { get: (id: string) => object|null, all: () => object[] }, log?: Function }} options */
export function createChats({ harnesses, log = () => {} }) {
  const chats = new Map(); // by the id a chat was opened with, and by its thread once it has one
  const loading = new Map();

  const create = (id, harness, saved = null) => {
    const chat = createChat(id, harness, log, saved, thread => { if (chats.get(id) === chat && !chats.has(thread)) chats.set(thread, chat); });
    return chat;
  };
  function keep(id, chat) {
    // Oldest idle chats make room; their tabs read them back when next shown.
    const open = new Set(chats.values());
    for (const idle of open) {
      if (open.size < maxChats) break;
      if (idle.active) continue;
      idle.close();
      open.delete(idle);
      for (const [key, value] of chats) if (value === idle) chats.delete(key);
    }
    chats.set(id, chat);
    return chat;
  }

  async function load(id) {
    for (const harness of harnesses.all()) {
      const chat = create(id, harness, id);
      let found = false;
      try {
        found = await chat.load();
      } finally {
        if (!found) chat.close();
      }
      if (found) return keep(id, chat);
    }
    return null;
  }

  return {
    /** The chat by that id: one already open, or a saved conversation read back from its harness. */
    async find(id) {
      if (chats.has(id)) return chats.get(id);
      if (!identifier.test(id)) return null;
      if (!loading.has(id)) loading.set(id, load(id).finally(() => loading.delete(id)));
      return loading.get(id);
    },
    /** Creates the chat a new agent tab is about to load, optionally asking right away. */
    open({ id, harness: harnessId, prompt }) {
      if (typeof id !== 'string' || !identifier.test(id) || chats.has(id) || loading.has(id)) throw new ChatError('invalid', 'Invalid chat.');
      const harness = harnesses.get(harnessId);
      if (!harness) throw new ChatError('unavailable', 'This agent is not available.');
      const chat = keep(id, create(id, harness));
      if (prompt) chat.send(String(prompt).slice(0, maxPromptLength));
      return chat;
    },
  };
}
