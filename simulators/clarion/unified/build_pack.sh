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
  swipl -g "attach_packs('$tmp'),pack_install('$PWD/$out',[interactive(false),package_directory('$tmp')]),halt" -t "halt(1)" >"$tmp.log" 2>&1 \
    || { cat "$tmp.log" >&2; rm -f "$tmp.log"; echo "install failed" >&2; exit 1; }
  rm -f "$tmp.log"
  # Load the installed copy and run a procedure with it. Loading alone proves nothing:
  # swipl reports load errors and carries on, with exit status 0.
  cat > "$tmp/check.pl" <<'EOF'
check(Tmp) :-
    attach_packs(Tmp, [search(first)]),
    use_module(library(clarion_sim)),
    clarion_sim:clarion_sim_source_dir(Dir),
    same_file_prefix(Tmp, Dir),
    clarion_sim:init_session("  MEMBER()\n  MAP\n    Twice(LONG N),LONG,C,EXPORT\n  END\nTwice PROCEDURE(LONG N)\n  CODE\n  RETURN N * 2\n", S),
    clarion_sim:call_procedure(S, 'Twice', [21], 42, _).
same_file_prefix(Tmp, Dir) :-
    absolute_file_name(Tmp, T, [file_type(directory)]), absolute_file_name(Dir, D, [file_type(directory)]),
    file_directory_name(D, Parent), same_file(T, Parent).
EOF
  swipl --on-error=status -g "check('$tmp'),halt" -t "halt(1)" "$tmp/check.pl" >"$tmp/check.log" 2>&1 \
    || { tail -30 "$tmp/check.log" >&2; echo "the installed pack does not work" >&2; exit 1; }
  echo verified
fi
