# Origami:

> a browser that folds to you.

Origami is a macOS browser built with Zig and WebKit. In the vertical sidebar,
new tabs nest under the tab that opened them. Fold a group to put it aside
without closing any pages.

## Get started

You need macOS 27 or newer, Xcode with the macOS 27 SDK and Swift 6, and Zig 0.17.x.

```sh
zig build run
```

This installs `~/Applications/Origami.app` and opens it. Press **⌘K** and
choose **Switch to Vertical Tabs**, or press **⌘L** to search or open a URL.

## Development

```sh
zig build check      # Check the browser and tests without building binaries
zig build test       # Run the browser suite
zig build test-rui   # Run the UI library suite
```

## Documentation

[Browser guide](doc/BrowserGuide.md) · [Building](doc/Building.md) · [Testing](doc/Testing.md) · [RUI](lib/rui/README.md)

[Extension compatibility](doc/ExtensionsCompatibility.md) · [Internal pages](doc/InternalPagesContract.md)
