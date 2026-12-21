# Package
version       = "0.1.0"
author        = "Ghazali"
description   = "A Nim port of HaxeUI: XML/CSS-driven GUI toolkit with SDL3 + Pixie (native) and DOM (browser) backends. Work in progress."
license       = "MIT"
srcDir        = "src"
# "." keeps Nimble's whitelist install mode from dropping src/; assets live at the repo root.
installDirs   = @[".", "assets"]

# Dependencies (strictly pinned to the tested Pixie stack)
requires "nim >= 2.2.0"
requires "pixie == 6.1.0"
requires "vmath == 3.0.0"
requires "chroma == 1.0.0"
requires "bumpy == 1.1.3"
requires "flatty == 0.4.0"
requires "zippy == 0.10.20"
requires "nimsimd == 1.3.2"
requires "crunchy == 0.1.11"

task test, "run the headless + live regression suite (needs SDL3 and Xvfb for the live tests)":
  exec "bash tools/runall.sh"

task explorer, "build the component explorer for the browser (needs node + esbuild)":
  exec "bash tools/explorer/build_web.sh"
