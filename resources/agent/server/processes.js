// Child processes owned by the native bridge. This realm can only name a
// harness; the bridge decides which executable that is and what it runs with.

/** @param {(message: object) => void} post */
export function createProcesses(post) {
  const live = new Map();
  let sequence = 0;

  return {
    /**
     * @param {string} harness
     * @param {{ stdout?: (text: string) => void, stderr?: (text: string) => void, exit: (info: { code: number|null, message: string }) => void }} handlers
     */
    spawn(harness, handlers) {
      const process = ++sequence;
      live.set(process, handlers);
      post({ op: 'process.spawn', process, harness });
      return {
        write(data) { if (live.has(process)) post({ op: 'process.write', process, data }); },
        kill() { if (live.has(process)) post({ op: 'process.kill', process }); },
      };
    },
    /** Native → realm: `{ process, event: 'stdout'|'stderr'|'exit', data?, code?, message? }`. */
    dispatch(message) {
      const handlers = live.get(message.process);
      if (!handlers) return;
      if (message.event === 'stdout') handlers.stdout?.(String(message.data ?? ''));
      else if (message.event === 'stderr') handlers.stderr?.(String(message.data ?? ''));
      else if (message.event === 'exit') {
        live.delete(message.process);
        handlers.exit({ code: Number.isInteger(message.code) ? message.code : null, message: String(message.message ?? '') });
      }
    },
  };
}
