## Compile-time embedding of the theme CSS / images / fonts under <project>/assets.
## Resource ids are the paths relative to assets/ (e.g. "haxeui-core/styles/default/main.css",
## "styles/default/arial.ttf"). Use -d:noEmbedAssets to read from disk (assets dir next to the exe).

import ./backend_select
import std/[macros, os, tables, strutils]

proc hostFileExists(path: string): bool {.compileTime.} =
  when defined(js) or rendererDom:     # the os helpers are not available to the VM when targeting js
    staticExec("test -f \"" & path & "\" && echo y").strip() == "y"
  else:
    fileExists(path)

proc findAssetsRoot(): string {.compileTime.} =
  ## the toolkit's assets dir: <repo>/src/assets when compiling from a checkout (src/nimui/backend/..), or
  ## <package>/assets in an installed nimble package (nimble flattens src/* to the package root)
  var d = currentSourcePath().parentDir()
  for i in 0 .. 5:
    if hostFileExists(d / "assets" / "haxeui-core" / "module.xml"): return d / "assets"
    d = d.parentDir()
  raiseAssert "nimui: cannot find the assets directory above " & currentSourcePath()

const assetsRoot = findAssetsRoot()

macro embedDir(root: static string): untyped =
  var items = newNimNode(nnkBracket)
  when defined(js) or rendererDom:
    # the os walk helpers are not available to the VM when targeting js: list files through the host
    let listing = staticExec("find \"" & root & "\" -type f | sort")
    for path in listing.splitLines():
      if path.len == 0: continue
      let rel = path[root.len + 1 .. ^1]
      if rel.endsWith(".ttf"): continue            # the DOM backend uses browser fonts
      when not defined(nimuiEmbedImages):
        if rel.endsWith(".png"): continue          # images are served as files; only their size is embedded (below)
      let content = newCall(bindSym"staticRead", newLit(path))
      when not defined(nimuiEmbedImages):
        # remaining resources are text: emit native JS string literals (a Nim string literal becomes a
        # numeric array on the js target, ~4 bytes per character) and convert on first use
        items.add(newTree(nnkTupleConstr, newLit(rel), newCall(ident"cstring", content)))
      else:
        items.add(newTree(nnkTupleConstr, newLit(rel), content))
  else:
    for path in walkDirRec(root):
      let rel = path.relativePath(root).replace("\\", "/")
      items.add(newTree(nnkTupleConstr, newLit(rel), newCall(bindSym"staticRead", newLit(path))))
  result = newTree(nnkPrefix, ident"@", items)

macro imageSizeTable(root: static string): untyped =
  ## (id, width, height) for every png under `root`, read from the file headers at compile time
  var items = newNimNode(nnkBracket)
  when (defined(js) or rendererDom) and not defined(nimuiEmbedImages):
    let listing = staticExec("find \"" & root & "\" -type f -name '*.png' | sort")
    for path in listing.splitLines():
      if path.len == 0: continue
      let rel = path[root.len + 1 .. ^1]
      let nums = staticExec("head -c 24 \"" & path & "\" | od -An -tu1 -v").splitWhitespace()
      if nums.len >= 24:
        let w = parseInt(nums[16]) * 16777216 + parseInt(nums[17]) * 65536 + parseInt(nums[18]) * 256 + parseInt(nums[19])
        let h = parseInt(nums[20]) * 16777216 + parseInt(nums[21]) * 65536 + parseInt(nums[22]) * 256 + parseInt(nums[23])
        items.add(newTree(nnkTupleConstr, newLit(rel), newLit(w), newLit(h)))
  result = newTree(nnkPrefix, ident"@", items)

when defined(noEmbedAssets):
  const embeddedList: seq[(string, string)] = @[]
else:
  when (defined(js) or rendererDom) and not defined(nimuiEmbedImages):
    const embeddedList: seq[(string, cstring)] = embedDir(assetsRoot)
  else:
    const embeddedList: seq[(string, string)] = embedDir(assetsRoot)

var gTable: Table[string, string]
var gInit = false

proc embeddedAssets*(): var Table[string, string] =
  if not gInit:
    gInit = true
    gTable = initTable[string, string]()
    for (k, v) in embeddedList: gTable[k] = $v        # `$` is a no-op for strings and decodes cstring literals
  gTable

proc hasEmbedded*(id: string): bool = embeddedAssets().hasKey(id)
proc getEmbedded*(id: string): string = embeddedAssets().getOrDefault(id)
proc embeddedIds*(): seq[string] =
  for k in embeddedAssets().keys: result.add k
proc assetsDirOnDisk*(): string = assetsRoot

when (defined(js) or rendererDom) and not defined(nimuiEmbedImages):
  const embeddedImageSizeList: seq[(string, int, int)] = imageSizeTable(assetsRoot)
  var gImageSizes: Table[string, (int, int)]
  var gImageSizesInit = false
  proc embeddedImageSize*(id: string, w, h: var int): bool =
    ## size of a theme image that is served as a file instead of being embedded
    if not gImageSizesInit:
      gImageSizesInit = true
      for (k, a, b) in embeddedImageSizeList: gImageSizes[k] = (a, b)
    if gImageSizes.hasKey(id):
      (w, h) = gImageSizes[id]
      return true
else:
  proc embeddedImageSize*(id: string, w, h: var int): bool = false


# ---------------------------------------------------------------------------------------------
# Application asset roots (apps with their own resources, e.g. the component explorer).
var gAssetRoots: seq[string]
proc addAssetRoot*(dir: string) =
  ## native backends also look for resources in `dir` (the DOM backend serves them from the page's asset base)
  if dir notin gAssetRoots: gAssetRoots.add dir
proc assetRoots*(): seq[string] = gAssetRoots

when (defined(js) or rendererDom):
  var gInlineImages: Table[string, string]
  proc registerInlineImages*(items: openArray[(string, string)]) =
    ## resource id -> data URI. Such images are shown from the page itself instead of being fetched one request each
    for (k, uri) in items: gInlineImages[k] = uri
  proc inlineImageUrl*(id: string): string =
    gInlineImages.getOrDefault(id, "")

  var gExtraImageSizes: Table[string, (int, int)]
  proc registerImageSizes*(sizes: openArray[(string, int, int)]) =
    for (k, w, h) in sizes: gExtraImageSizes[k] = (w, h)
  proc extraImageSize*(id: string, w, h: var int): bool =
    if gExtraImageSizes.hasKey(id):
      (w, h) = gExtraImageSizes[id]
      return true
else:
  proc registerInlineImages*(items: openArray[(string, string)]) = discard
  proc inlineImageUrl*(id: string): string = ""
  proc registerImageSizes*(sizes: openArray[(string, int, int)]) = discard
  proc extraImageSize*(id: string, w, h: var int): bool = false

proc readImageSizeCompileTime*(data: string): (int, int) {.compileTime.} =
  ## intrinsic size of a png / gif / jpeg / svg from its bytes (compile time; (0,0) when unknown)
  proc be16(o: int): int = (int(data[o]) shl 8) or int(data[o + 1])
  proc be32(o: int): int = (be16(o) shl 16) or be16(o + 2)
  proc le16(o: int): int = int(data[o]) or (int(data[o + 1]) shl 8)
  if data.len > 24 and data[0] == '\x89' and data[1] == 'P': return (be32(16), be32(20))
  if data.len > 10 and data[0 .. 2] == "GIF": return (le16(6), le16(8))
  if data.len > 4 and data[0] == '\xFF' and data[1] == '\xD8':
    var i = 2
    while i + 9 < data.len:
      if data[i] != '\xFF': inc i; continue
      let m = int(data[i + 1])
      if m in 0xC0 .. 0xCF and m notin [0xC4, 0xC8, 0xCC]: return (be16(i + 7), be16(i + 5))
      i += 2 + be16(i + 2)
    return (0, 0)
  let head = data[0 ..< min(data.len, 2048)]
  if "<svg" in head:
    proc attr(name: string): float =
      let k = head.find(" " & name & "=\"")
      if k < 0: return 0.0
      let st = k + name.len + 3
      let en = head.find('"', st)
      var num = ""
      for ch in head[st ..< en]:
        if ch in {'0' .. '9', '.'}: num.add ch else: break
      return (if num.len > 0: parseFloat(num) else: 0.0)
    var w = attr("width")
    var h = attr("height")
    if w <= 0 or h <= 0:
      let k = head.find("viewBox=\"")
      if k >= 0:
        let parts = head[k + 9 ..< head.find('"', k + 9)].splitWhitespace()
        if parts.len == 4: (w, h) = (parseFloat(parts[2]), parseFloat(parts[3]))
    return (int(w + 0.5), int(h + 0.5))
  (0, 0)

macro imageSizesIn*(root: static string): untyped =
  ## (id, width, height) for every png/jpg/gif/svg below `root` (an absolute directory: pass
  ## `currentSourcePath().parentDir / "assets"` from the calling module)
  var items = newNimNode(nnkBracket)
  let base = root
  let listing = staticExec("find \"" & base & "\" -type f \\( -name '*.png' -o -name '*.jpg' -o -name '*.jpeg' -o -name '*.gif' -o -name '*.svg' \\) | sort")
  for path in listing.splitLines():
    if path.len == 0: continue
    let (w, h) = readImageSizeCompileTime(staticRead(path))
    if w > 0 and h > 0:
      items.add(newTree(nnkTupleConstr, newLit(path[base.len + 1 .. ^1]), newLit(w), newLit(h)))
  result = newTree(nnkPrefix, ident"@", items)
