#!/bin/sh
set -eu

CACHE_DIR=".vodka-cache"
BIN="${CACHE_DIR}/vbuild"

mkdir -p "${CACHE_DIR}"

rebuild=0
if [ ! -x "${BIN}" ]; then
  rebuild=1
else
  for f in vodka/build/main.hln vodka/build/runner.hln vodka/build/specs.hln vodka/build/dll_manifest.hln; do
    if [ "${f}" -nt "${BIN}" ]; then
      rebuild=1
      break
    fi
  done
fi

if [ "${rebuild}" -eq 1 ]; then
  hlc -O2 -I vodka/build vodka/build/main.hln -o "${BIN}"
fi

exec "${BIN}" "$@"
