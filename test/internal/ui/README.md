# Internal-page UI tests

Run with the existing Node installation (Node 22 or newer):

```sh
node --experimental-vm-modules --test test/internal/ui/test.mjs
```

No npm install or browser framework is required. The tests execute the production
modules against a small DOM fixture and mocked native replies. They cover request
limits/cancellation, errors, document nonce propagation, settings focus and private
scope, picker cancellation, literal hostile text, exact 64-bit visit identities,
cursor pagination, stale search replies and refresh of expanded history.

The DOM fixture verifies state transitions rather than layout or native security.
Actual scheme loading, CSP, bridge authorization and lifecycle must also pass the
WKWebView integration tests. Keyboard navigation, VoiceOver and native dialogs
still require a visible app smoke test. Fixtures are test-only; production pages
show a connection error when the native bridge is unavailable.
