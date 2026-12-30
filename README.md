# Origami

Hi, I'm Origami, a browser that folds to you. I'm fully customizable, fast, and secure.  My only incentive is to be useful to you.

I  operate on macOS for now but my 2027 resolution is to work flawlessly on Linux & Android.

〜⁠(⁠꒪⁠꒳⁠꒪⁠)⁠〜 I'm lean and weight only 6 MB. I don't use any dependencies and only relay on your operating system so I'm free from supply chain attacks. I'm as secure as it gets!

I use less energy than Safari and Chrome and, in most cases, I'm as fast as anyone! You can even use Chrome extensions.



## Get started

- macOS 27 or newer
- Xcode with the macOS 27 SDK and Swift 6, and Zig 0.17.x.

```sh
zig build install
```

## Development

```sh
zig build check   # Check the browser and tests without building binaries
zig build test    # Run the browser suite
```

## Documentation

[Browser guide](doc/BrowserGuide.md) · [Building](doc/Building.md) · [Testing](doc/Testing.md) · [RUI](lib/rui/README.md)

[Extension compatibility](doc/ExtensionsCompatibility.md) · [Internal pages](doc/InternalPagesContract.md)
