#!/bin/sh
set -eu

cd -- "$(dirname -- "$0")"
exec "${NVIM_BIN:-nvim}" -n --headless -u NONE -i NONE -l tests/run.lua
