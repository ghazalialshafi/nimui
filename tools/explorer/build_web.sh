#!/bin/bash
# Builds the component explorer for the browser (DOM backend).  usage: tools/explorer/build_web.sh [outdir]
# -> outdir/index.html, explorer.min.js, assets/ ; serve it with any static web server (python3 -m http.server)
set -e
cd "$(dirname "$0")/../.."
OUT=${1:-/tmp/explorer_web}
rm -rf "$OUT"; mkdir -p "$OUT"
nim js -d:release -d:nimStringHash2 ${CHECKS:+}$([ -z "$CHECKS" ] && echo "--boundChecks:off") --hints:off --warnings:off -o:"$OUT/explorer.js" examples/explorer/explorer.nim
[ -z "$NOHASHPATCH" ] && node tools/explorer/patch_js_hash.js "$OUT/explorer.js"
cp -r src/assets "$OUT/assets"                              # toolkit theme assets
cp -r examples/explorer/assets/. "$OUT/assets/"         # explorer images/icons (+ text resources, harmless)
# --bundle --format=iife makes the (very long) top level Nim names local so they get mangled, and drops unused top level code: -33% size
if command -v esbuild >/dev/null; then esbuild "$OUT/explorer.js" --bundle --format=iife --minify ${KEEPNAMES:+--keep-names --minify-whitespace=false --minify-identifiers=false} --outfile="$OUT/explorer.min.js" --log-level=error && rm "$OUT/explorer.js"; else mv "$OUT/explorer.js" "$OUT/explorer.min.js"; fi
cat > "$OUT/index.html" <<'H'
<!doctype html><html><head><meta charset="utf-8"><title>HaxeUI Component Explorer (nimui)</title>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
html,body{margin:0;height:100%;overflow:hidden;background:#fff}
#nimui-loading{position:fixed;inset:0;z-index:99999;display:flex;flex-direction:column;align-items:center;justify-content:center;background:#fff;font:14px/1.4 Roboto,Arial,sans-serif;color:#777}
#nimui-loading .spin{width:44px;height:44px;border:4px solid #dfe6f0;border-top-color:#4a86c8;border-radius:50%;animation:nimui-spin .9s linear infinite}
#nimui-loading .txt{margin-top:14px}
@keyframes nimui-spin{to{transform:rotate(360deg)}}
@media (prefers-color-scheme:dark){html,body,#nimui-loading{background:#1e2124;color:#aab}#nimui-loading .spin{border-color:#3a3f45;border-top-color:#6aa3e0}}
</style></head>
<body><div id="nimui-loading"><div class="spin"></div><div class="txt">Loading&hellip;</div></div>
<script src="explorer.min.js"></script></body></html>
H
ls -la "$OUT" | cut -c1-90
