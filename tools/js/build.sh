#!/bin/bash
# usage: tools/js/build.sh [app.nim] [outdir]   -> outdir/app.js (+ assets/), minified if esbuild is on PATH/node_modules
set -e
APP=${1:-tools/js_demo.nim}; OUT=${2:-web}
NAME=$(basename "$APP" .nim)
mkdir -p "$OUT"
nim js -d:release -d:nimStringHash2 ${JSCHECKS_OFF:+--boundChecks:off} --hints:off --warnings:off -o:"$OUT/$NAME.js" "$APP"
node "$(dirname "$0")/../explorer/patch_js_hash.js" "$OUT/$NAME.js"   # same hash patch as the explorer build
rm -rf "$OUT/assets"; cp -r src/assets "$OUT/assets"; find "$OUT/assets" -name '*.ttf' -delete   # the DOM backend uses browser fonts
if command -v esbuild >/dev/null; then esbuild "$OUT/$NAME.js" --minify --outfile="$OUT/$NAME.min.js"; fi
ls -la "$OUT/$NAME"*.js
