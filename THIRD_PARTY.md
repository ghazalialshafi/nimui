# Third-party notices

nimui is a **port of [HaxeUI](https://github.com/haxeui)** to Nim. The toolkit logic, the component set, the
XML/CSS vocabulary and the default/dark theme (CSS + images in `src/assets/haxeui-core/`) come from HaxeUI and are
used under its MIT license. The reference sources (haxeui-core, haxeui-kha, haxeui-html5, component-explorer) are
**not** included in this repository.

## HaxeUI (haxeui-core) — MIT

```
Copyright (c) 2020 Ian Harrigan.

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

## Libraries (not vendored; pinned in `nimui.nimble`)

| Library | License | Used for |
|---|---|---|
| [Pixie](https://github.com/treeform/pixie) 6.1.0 and its stack (vmath 3.0.0, chroma 1.0.0, bumpy 1.1.3, flatty 0.4.0, zippy 0.10.20, crunchy 0.1.11, nimsimd 1.3.2) | MIT | CPU rasteriser of the native backend |
| [SDL3](https://libsdl.org) (loaded at runtime, not bundled) | zlib | window, input, presenting frames |

## Assets — please review before redistributing

- `src/assets/haxeui-core/…` — theme images from haxeui-core (MIT, above).
- `src/assets/styles/default/Roboto-Regular.ttf`, `Roboto-Bold.ttf` — Roboto, © The Roboto Project Authors, SIL Open Font License 1.1
  (`src/assets/styles/default/Roboto-OFL.txt`). Static instances of the Google Fonts variable Roboto, subset (hinting removed).
- `examples/explorer/assets/` — icons, images and fonts taken from HaxeUI's component-explorer sample (the upstream
  repository has no separate license file) (the explorer no longer ships its own Roboto copy). Used here only by the demo application.
