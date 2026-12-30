// Harness registry. A harness adapts one agent backend to the chat model in
// chats.js; adding Claude or Grok means one module here plus its launch spec
// in the native bridge (src/agent.zig), which alone decides what gets executed.
//
//   create(context) → {
//     id, name,
//     warm(): void                   a question is about to be asked: be ready to answer it
//     createSession({ emit, thread? }) → {
//       send(text): Promise<void>    resolves when the turn ends, rejects when it fails
//       interrupt(): Promise<void>   asks the running turn to stop; send() then settles
//       warm(): void                 a tab shows the chat: be ready for its next message
//       options?(): Promise<{ models: [{ id, name, efforts, defaultEffort }], model, effort }>   what the chat page can pick
//       configure?({ model, effort }): Promise<options|null>   picks them for this chat's later turns and for new chats; null if unknown
//       history(): Promise<item[]|null>   the saved conversation `thread` names, or null if there is none
//       close(): void                the chat is over here: let go of what it holds; the conversation stays saved
//     }
//   }
//
// A session reports progress through `emit`:
//   { type: 'item', item: { id, kind: 'assistant'|'activity', … } }   insert or update
//   { type: 'delta', id, text }                                       append to an item's text
//   { type: 'thread', thread }                                        the id that reopens this conversation later
import * as codex from './codex.js';

const factories = new Map([[codex.id, codex.createCodex]]);

/** @param {{ processes: { spawn: Function }, workspace: string, client: object, idle?: number, log?: Function }} context */
export function createHarnesses({ processes, workspace, client, idle, log }) {
  const created = new Map();
  const get = id => {
    if (!created.has(id) && factories.has(id)) {
      created.set(id, factories.get(id)({ spawn: handlers => processes.spawn(id, handlers), workspace, client, idle, log }));
    }
    return created.get(id) ?? null;
  };
  return { get, all: () => [...factories.keys()].map(get) };
}
