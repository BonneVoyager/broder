#!/usr/bin/env python3
"""Stand-in for `codex app-server` in tests: the JSON-RPC subset Broder speaks.

Each turn searches for the prompt, then answers "**Echo:** <prompt>". A prompt
containing "slow" keeps streaming until interrupted, "picture" adds an image
that cannot load, "fail" fails the turn,
"crash" exits the process mid-turn and "showcase" answers with commentary, a
reasoning summary and rich Markdown for screenshots. Threads that are not
read-only with approvals off are refused, so the tests notice a harness that
drops them.

Like Codex, it saves a thread once it has a turn, here in `fake-codex-threads`
under its working directory, so a later process can read and resume it.
"""
import json
import os
import sys
import threading
import time
import uuid

SHOWCASE = """Read the whole file into memory with `readFileAlloc`, and give it a **size limit**:

```zig
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const text = try std.Io.Dir.cwd().readFileAlloc(init.io, "notes.txt", init.gpa, .limited(1 << 20));
    defer init.gpa.free(text);
    std.debug.print("{s}\\n", .{text});
}
```

## Choosing an approach

| Need | Use | Memory |
|:-----|:----|-------:|
| Whole file | `readFileAlloc` | file size |
| Line by line | `File.Reader` | constant |

1. Open the directory once and reuse the handle.
2. Always pass a limit, so a huge file cannot exhaust memory:
   - `.limited(n)` stops at *n* bytes
   - `.unlimited` reads everything
3. Free the buffer when you are done.

> Paths are relative to the directory you opened, not to the process.

Sources: [Zig standard library](https://ziglang.org/documentation/master/std/) and https://ziglang.org/learn/."""

def model(slug, name, efforts, default=False, hidden=False):
    return {"id": slug, "model": slug, "displayName": name, "description": name, "hidden": hidden, "isDefault": default,
            "supportedReasoningEfforts": [{"reasoningEffort": effort, "description": effort} for effort in efforts],
            "defaultReasoningEffort": efforts[1]}


# Like Codex's catalog: the workhorse is the default, and Instant (GPT-6 Sol) is further down.
MODELS = [
    model("gpt-6.1-sol", "GPT-6.1-Sol", ["low", "medium", "high", "xhigh", "max"], default=True),
    model("gpt-6-sol", "GPT-6-Sol", ["low", "medium", "high", "xhigh"]),
    model("gpt-6-luna", "GPT-6-Luna", ["minimal", "low", "medium"]),
    model("gpt-secret", "GPT-Secret", ["low", "medium"], hidden=True),
]

lock = threading.Lock()
interrupted = set()
loaded = {}
originator = ""
turns = 0
STORE = "fake-codex-threads"


def saved(thread):
    """The stored thread, or None. Ids come from clients, so only plain ones name a file."""
    if not isinstance(thread, str) or not thread.replace("-", "").isalnum():
        return None
    try:
        with open(os.path.join(STORE, thread + ".json"), encoding="utf-8") as file:
            return json.load(file)
    except OSError:
        return None


def record(thread, turn):
    with lock:
        entry = saved(thread) or {"id": thread, "originator": loaded.get(thread, originator), "turns": []}
        entry["turns"] = [old for old in entry["turns"] if old["id"] != turn["id"]] + [turn]
        os.makedirs(STORE, exist_ok=True)
        with open(os.path.join(STORE, thread + ".json"), "w", encoding="utf-8") as file:
            json.dump(entry, file)


def restricted(params):
    return params.get("sandbox") == "read-only" and params.get("approvalPolicy") == "never" and bool(params.get("cwd")) and "ephemeral" not in params


def send(message):
    with lock:
        sys.stdout.write(json.dumps(message) + "\n")
        sys.stdout.flush()


def notify(method, **params):
    send({"method": method, "params": params})


def run(thread, turn, prompt):
    notify("turn/started", threadId=thread, turn={"id": turn, "status": "inProgress", "items": []})
    items = [{"type": "userMessage", "id": f"{turn}-user", "content": [{"type": "text", "text": prompt, "text_elements": []}]}]
    notify("item/started", item=items[0], threadId=thread, turnId=turn)
    notify("item/completed", item=items[0], threadId=thread, turnId=turn)
    record(thread, {"id": turn, "status": "inProgress", "error": None, "items": items})
    search = {"type": "webSearch", "id": f"{turn}-search", "query": "", "action": None}
    notify("item/started", item=search, threadId=thread, turnId=turn)
    search = dict(search, query=prompt, action={"type": "search", "query": prompt})
    notify("item/completed", item=search, threadId=thread, turnId=turn)
    items.append(search)
    if "crash" in prompt:
        sys.stderr.write("fake codex crashed on purpose\n")
        sys.stderr.flush()
        os._exit(3)
    if "fail" in prompt:
        failure = {"message": "The fake agent failed."}
        record(thread, {"id": turn, "status": "failed", "error": failure, "items": items})
        notify("turn/completed", threadId=thread, turn={"id": turn, "status": "failed", "error": failure, "items": []})
        return
    showcase = "showcase" in prompt
    if showcase:
        note = {"type": "agentMessage", "id": f"{turn}-note", "text": "", "phase": "commentary"}
        notify("item/started", item=note, threadId=thread, turnId=turn)
        note = dict(note, text="I'll check the standard library documentation.")
        notify("item/completed", item=note, threadId=thread, turnId=turn)
        items.append(note)
        thought = {"type": "reasoning", "id": f"{turn}-thought", "summary": [], "content": []}
        notify("item/started", item=thought, threadId=thread, turnId=turn)
        summary = "**Comparing the options**\n\nReading everything at once is simplest; a reader keeps memory flat."
        notify("item/reasoning/summaryTextDelta", threadId=thread, turnId=turn, itemId=thought["id"], delta=summary, summaryIndex=0)
        thought = dict(thought, summary=[summary])
        notify("item/completed", item=thought, threadId=thread, turnId=turn)
        items.append(thought)
    message = {"type": "agentMessage", "id": f"{turn}-answer", "text": "", "phase": "final_answer"}
    notify("item/started", item=message, threadId=thread, turnId=turn)
    answer = ""
    pieces = [line + "\n" for line in SHOWCASE.split("\n")] if showcase else ["**Echo:** "] + [word + " " for word in prompt.split()]
    if "picture" in prompt:
        pieces.append("![Broken](https://127.0.0.1:9/missing.png)")
    if "slow" in prompt:
        deadline = time.time() + 20
        # At least one tick, however early the interrupt arrives.
        while not answer or (turn not in interrupted and time.time() < deadline):
            answer += "tick "
            notify("item/agentMessage/delta", threadId=thread, turnId=turn, itemId=message["id"], delta="tick ")
            time.sleep(0.05)
        status = "interrupted"
    else:
        for piece in pieces:
            answer += piece
            notify("item/agentMessage/delta", threadId=thread, turnId=turn, itemId=message["id"], delta=piece)
            time.sleep(0.01)
        status = "completed"
    message = dict(message, text=answer.rstrip())
    notify("item/completed", item=message, threadId=thread, turnId=turn)
    items.append(message)
    record(thread, {"id": turn, "status": status, "error": None, "items": items})
    notify("turn/completed", threadId=thread, turn={"id": turn, "status": status, "error": None, "items": []})


for line in sys.stdin:
    request = json.loads(line)
    method, params, identifier = request.get("method"), request.get("params") or {}, request.get("id")
    if method == "initialize":
        originator = params.get("clientInfo", {}).get("name", "")
        send({"id": identifier, "result": {"userAgent": "fake-codex/0", "codexHome": "/tmp", "platformFamily": "unix", "platformOs": "macos"}})
    elif method == "config/read":
        send({"id": identifier, "result": {"config": {"mcp_servers": {"fake-tools": {"command": "true"}}}}})
    elif method == "model/list":
        # One model a page, so that a reader which stops at the first page is noticed.
        start = int(params.get("cursor") or 0)
        shown = [entry for entry in MODELS if params.get("includeHidden") or not entry["hidden"]]
        more = start + 1 < len(shown)
        send({"id": identifier, "result": {"data": shown[start:start + 1], "nextCursor": str(start + 1) if more else None}})
    elif method == "thread/start":
        if not restricted(params) or params.get("config", {}).get("mcp_servers.fake-tools.enabled") is not False:
            send({"id": identifier, "error": {"code": -32600, "message": "thread/start must be read-only with approvals off and no MCP servers"}})
            continue
        thread = str(uuid.uuid4())
        loaded[thread] = originator
        send({"id": identifier, "result": {"thread": {"id": thread}}})
    elif method == "thread/read":
        thread = params.get("threadId")
        entry = saved(thread) or ({"id": thread, "originator": loaded[thread]} if thread in loaded else None)
        if entry is None:
            send({"id": identifier, "error": {"code": -32600, "message": f"thread not loaded: {thread}"}})
        else:
            send({"id": identifier, "result": {"thread": {"id": entry["id"], "originator": entry["originator"]}}})
    elif method == "thread/turns/list":
        entry = saved(params.get("threadId")) or {"turns": []}
        # Two turns a page, so that a reader which stops at the first page is noticed.
        start = int(params.get("cursor") or 0)
        more = start + 2 < len(entry["turns"])
        send({"id": identifier, "result": {"data": entry["turns"][start:start + 2], "nextCursor": str(start + 2) if more else None}})
    elif method == "thread/resume":
        entry = saved(params.get("threadId"))
        if entry is None or not restricted(params):
            send({"id": identifier, "error": {"code": -32600, "message": "thread/resume needs a saved thread, read-only with approvals off"}})
            continue
        loaded[entry["id"]] = entry["originator"]
        send({"id": identifier, "result": {"thread": {"id": entry["id"]}}})
    elif method == "thread/unsubscribe":
        # Codex keeps taking turns for a thread it no longer reports on; refusing them here
        # shows up a client that forgets to resume.
        known = loaded.pop(params.get("threadId"), None) is not None
        send({"id": identifier, "result": {"status": "unsubscribed" if known else "notSubscribed"}})
    elif method == "turn/start":
        if params["threadId"] not in loaded:
            send({"id": identifier, "error": {"code": -32600, "message": f"thread not loaded: {params['threadId']}"}})
            continue
        chosen = next((entry for entry in MODELS if entry["model"] == params.get("model")), None)
        if params.get("model") is not None and (chosen is None or params.get("effort") not in [option["reasoningEffort"] for option in chosen["supportedReasoningEfforts"]]):
            send({"id": identifier, "error": {"code": -32600, "message": f"unknown model or effort: {params.get('model')} {params.get('effort')}"}})
            continue
        turns += 1
        turn = f"turn-{uuid.uuid4()}"
        send({"id": identifier, "result": {"turn": {"id": turn, "status": "inProgress", "items": []}}})
        threading.Thread(target=run, args=(params["threadId"], turn, params["input"][0]["text"]), daemon=True).start()
    elif method == "turn/interrupt":
        interrupted.add(params["turnId"])
        send({"id": identifier, "result": {}})
    elif identifier is not None and method:
        send({"id": identifier, "error": {"code": -32601, "message": f"unsupported: {method}"}})
