#!/usr/bin/env bash
# Usage: replay-case.sh <source-repo> <introducing-commit> <out-dir>
# Builds a blinded two-commit repo for one replay case:
#   commit 1 "base"   = the tree of <introducing-commit>^ (no earlier history)
#   commit 2 "change" = the diff of <introducing-commit> alone
# Later history, including the fix, is not copied, so a reviewer with shell
# access cannot find the fix with git log.
set -eu
[ $# -eq 3 ] || { echo "usage: $0 <source-repo> <introducing-commit> <out-dir>" >&2; exit 2; }
src=$1; c=$2; out=$3
git -C "$src" rev-parse --verify -q "$c^{commit}" >/dev/null || { echo "ERROR: not a commit: $c" >&2; exit 1; }
git -C "$src" rev-parse --verify -q "$c^" >/dev/null || { echo "ERROR: $c has no parent" >&2; exit 1; }
[ ! -e "$out" ] || { echo "ERROR: $out already exists" >&2; exit 1; }

mkdir -p "$out"
git -C "$src" archive "$c^" | tar -x -C "$out"
g() { git -C "$out" -c user.name=replay -c user.email=replay@localhost -c commit.gpgsign=false "$@"; }
g init -q
g add -A
g commit -q --allow-empty -m base
git -C "$src" diff --binary "$c^" "$c" | g apply --index
g commit -q --allow-empty -m change
echo "$out: base $(g rev-parse --short HEAD^), change $(g rev-parse --short HEAD)"
