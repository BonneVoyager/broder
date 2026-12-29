# Internal-page UI tests

```sh
zig build test-ui
```

The test fixture opens `test/runner.html` in a hidden web view, which runs
`test.js` with `test/harness.js`. Each test loads a production page from
`resources/internal` in its own frame, with the native bridge replaced by
mocked replies. No npm install or browser framework is required. The tests
cover request limits and cancellation, errors, document nonce propagation,
settings focus, search and private scope, picker cancellation, literal hostile text,
exact 64-bit visit identities, cursor pagination, stale search replies and
refresh of expanded history.

They check state changes, not layout or native security. Scheme loading, CSP,
bridge authorization and page lifecycle are covered by the native internal-host
tests (`zig build test-internal`). Keyboard navigation, VoiceOver and native
dialogs still need a visible app. Production pages show a connection error when
the native bridge is unavailable.
