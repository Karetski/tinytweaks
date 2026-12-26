#!/bin/sh
# Fast feedback on one edited file. Run it from an editor's or a coding agent's edit hook:
#
#   scripts/check-file.sh <path>
#
#   *.lua                                       syntax check, luacheck on the file (if installed), then the
#                                               fast test tiers (unit + integration + invariants)
#   *.toc, AGENTS.md, CLAUDE.md, .agents/*      tools/check.py
#
# Exits 0 silently when everything passes or the file isn't relevant, and 1 with a short summary on stderr
# when something fails. A shortcut only: `make check` is the gate, and nothing is checked here that it
# doesn't check too. POSIX sh; needs luajit or lua, and python3.

set -u

root=$(cd "$(dirname "$0")/.." && pwd)
file=${1:-}

[ -n "$file" ] || exit 0
case "$file" in
	/*) ;;
	*) file="$root/$file" ;;
esac
case "$file" in
	"$root"/*) ;;
	*) exit 0 ;;
esac

lua=$(command -v luajit || command -v lua || true)
cd "$root" || exit 0
failed=0
report=""

note() {
	report="$report$1
"
	failed=1
}

case "$file" in
	*.lua)
		if [ -n "$lua" ]; then
			out=$("$lua" tests/run.lua --syntax "$file" 2>&1) || note "syntax error: $out"
		fi
		if [ "$failed" -eq 0 ] && command -v luacheck >/dev/null 2>&1; then
			out=$(luacheck --no-color --formatter plain "$file" 2>&1) || note "luacheck:
$out"
		fi
		if [ "$failed" -eq 0 ] && [ -n "$lua" ]; then
			out=$("$lua" tests/run.lua -q unit integration invariants 2>&1) || note "tests failed:
$(printf '%s\n' "$out" | grep -v '^[[:space:]]*\[C\]' | grep -v 'tests/run.lua:' | head -40)"
		fi
		;;
	*.toc | "$root"/AGENTS.md | "$root"/CLAUDE.md | "$root"/.agents/*)
		out=$(python3 tools/check.py 2>&1) || note "tools/check.py:
$out"
		;;
	*)
		exit 0
		;;
esac

if [ "$failed" -ne 0 ]; then
	printf 'TinyTweaks checks failed after editing %s:\n%s' "${file#"$root"/}" "$report" >&2
	exit 1
fi
exit 0
