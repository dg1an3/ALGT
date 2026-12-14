#!/usr/bin/env bash
# Build a release archive of the clarion_sim pack: dist/clarion_sim-<version>.tgz
# Built from committed files (git archive), so it is reproducible and excludes
# untracked scratch such as .lgt_tmp/. Version comes from pack.pl.
set -euo pipefail
cd "$(dirname "$0")"

version=$(sed -n "s/^version('\(.*\)')\./\1/p" pack.pl)
[ -n "$version" ] || { echo "no version in pack.pl" >&2; exit 1; }

if [ -n "$(git status --porcelain -- .)" ]; then
  echo "warning: uncommitted changes here are NOT in the archive" >&2
fi

mkdir -p dist
out="dist/clarion_sim-${version}.tgz"
sub=$(git rev-parse --show-prefix); sub=${sub%/}
# run from the repo root: inside a subdirectory git archive filters by cwd and yields nothing
git -C "$(git rev-parse --show-toplevel)" archive --format=tgz --prefix="clarion_sim-${version}/" \
  -o "$PWD/$out" "HEAD:${sub}"
echo "built $out"

if [ "${1:-}" = "--verify" ]; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  swipl -g "attach_packs('$tmp'),pack_install('$PWD/$out',[interactive(false),package_directory('$tmp')]),halt" >/dev/null 2>&1
  swipl -g "attach_packs('$tmp'),use_module(library(clarion_sim)),writeln(verified),halt" 2>&1 | tail -1
fi
