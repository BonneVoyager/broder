//! Bundled agent files, embedded so they load without the working directory.
//! `server` runs inside the agent realm; `ui` is the chat page served to tabs.
pub const File = struct { name: []const u8, body: []const u8 };
pub const server = [_]File{
    .{ .name = "index.html", .body = @embedFile("server/index.html") },
    .{ .name = "main.js", .body = @embedFile("server/main.js") },
    .{ .name = "server.js", .body = @embedFile("server/server.js") },
    .{ .name = "http.js", .body = @embedFile("server/http.js") },
    .{ .name = "router.js", .body = @embedFile("server/router.js") },
    .{ .name = "chats.js", .body = @embedFile("server/chats.js") },
    .{ .name = "processes.js", .body = @embedFile("server/processes.js") },
    .{ .name = "jsonrpc.js", .body = @embedFile("server/jsonrpc.js") },
    .{ .name = "harness/index.js", .body = @embedFile("server/harness/index.js") },
    .{ .name = "harness/codex.js", .body = @embedFile("server/harness/codex.js") },
};
pub const ui = [_]File{
    .{ .name = "index.html", .body = @embedFile("ui/index.html") },
    .{ .name = "chat.css", .body = @embedFile("ui/chat.css") },
    .{ .name = "chat.js", .body = @embedFile("ui/chat.js") },
    .{ .name = "api.js", .body = @embedFile("ui/api.js") },
    .{ .name = "markdown.js", .body = @embedFile("ui/markdown.js") },
    .{ .name = "icon.svg", .body = @embedFile("ui/icon.svg") },
};
