#!/bin/bash
# Compiles the code of the AI skill (native + js) and regenerates the reference docs; fails on a compile error.
set -e
cd "$(dirname "$0")/../.."
nim c --noNimblePath --hints:off --warnings:off --threads:on -o:/tmp/skill_snip tools/docs/skill_snippets.nim
nim js --noNimblePath --hints:off --warnings:off -d:release -d:nimStringHash2 -o:/tmp/skill_snip.js tools/docs/skill_snippets.nim
python3 tools/docs/gen_docs.py
echo "docs OK"
