#!/usr/bin/env bash
# Run each ERT suite in its own Emacs, with the packages of an Elpaca profile.
#
#   test/run-ert.sh [suite-name-substring]
#
# Environment:
#   EMACS                Emacs to run (default: emacs)
#   HELHEIM_ELPACA_DIR   Elpaca directory (default: var/elpaca in this checkout)
#   HELHEIM_TREESIT_DIR  extra directory with tree-sitter grammars; the
#                        config's own var/tree-sitter is always searched
#   HELHEIM_ERT_STRICT   when set to 1, a suite whose tests were all skipped
#                        counts as a failure
#   HELHEIM_ERT_KEEP_LOGS  when set to 1, keep the logs of a passing run
#
# Exit status: 0 when every suite passed, 1 otherwise (or when no suite
# matched), 2 on a usage error.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
elpaca="${HELHEIM_ELPACA_DIR:-$root/var/elpaca}"
emacs="${EMACS:-emacs}"
filter="${1:-}"
if (( $# > 1 )); then
  echo "Usage: $0 [suite-name-substring]" >&2
  exit 2
fi
if [[ ! -d "$elpaca/builds" ]]; then
  echo "Missing $elpaca/builds. Start Emacs once to install the packages." >&2
  exit 1
fi
elpaca="$(cd "$elpaca" && pwd)"
command -v "$emacs" >/dev/null || { echo "Cannot find Emacs: $emacs" >&2; exit 1; }

loadpath=()
for dir in "$elpaca"/builds/*/; do
  [[ -d "$dir" ]] && loadpath+=(-L "$dir")
done
while IFS= read -r -d '' dir; do
  loadpath+=(-L "$dir")
done < <(find "$root/user-lisp" -type d -print0)

# `emacs -Q' looks for grammars in ~/.emacs.d/tree-sitter only.  The config
# installs them in var/tree-sitter; a directory that does not exist is
# harmless.  The paths reach Emacs as command-line arguments, not inside
# the Lisp form, so they need no quoting.
grammars=("$root/var/tree-sitter")
if [[ -n "${HELHEIM_TREESIT_DIR:-}" ]]; then
  grammars=("$HELHEIM_TREESIT_DIR" "${grammars[@]}")
fi
# `helheim-setup-demote-errors' nil: an error in a module's `setup' form
# fails the suite instead of becoming a warning in the log. (The option's
# `defcustom' keeps a value that is already set.)
setup='(progn
  (setq load-prefer-newer t)
  (setq helheim-setup-demote-errors nil)
  (while (equal (car command-line-args-left) "--grammars")
    (pop command-line-args-left)
    (push (pop command-line-args-left) treesit-extra-load-path))
  (setq treesit-extra-load-path (nreverse treesit-extra-load-path)))'
grammar_args=()
for dir in "${grammars[@]}"; do
  grammar_args+=(--grammars "$dir")
done

suites=()
while IFS= read -r -d '' suite; do
  suites+=("$suite")
done < <(find "$root/test" "$root/user-lisp" -type f \
             \( -name '*-test.el' -o -name '*-tests.el' \) -print0 | sort -z)
leader_suite="$elpaca/sources/hel-leader/test/hel-keymap-test.el"
if [[ -f "$leader_suite" ]]; then
  suites+=("$leader_suite")
fi

logs="$(mktemp -d "${TMPDIR:-/tmp}/helheim-ert.XXXXXXXX")"
ran=0
failed=0
all_skipped=0
tests=0
skipped=0
for suite in "${suites[@]}"; do
  name="${suite##*/}"
  [[ "$name" == *"$filter"* ]] || continue
  if [[ "$suite" == "$leader_suite" ]]; then
    label="hel-leader/test/$name"
  else
    label="${suite#"$root"/}"
  fi
  log="$logs/${label%.el}.log"
  mkdir -p "$(dirname "$log")"
  ran=$((ran + 1))
  status=0
  "$emacs" -Q --batch --chdir "$logs" "${loadpath[@]}" \
           --eval "$setup" "${grammar_args[@]}" \
           -l "$suite" -f ert-run-tests-batch-and-exit >"$log" 2>&1 || status=$?
  # ERT's last line: "Ran 21 tests, 7 results as expected, 0 unexpected, 14 skipped".
  summary="$(grep -E '^Ran [0-9]+ tests?' "$log" | tail -n 1 || true)"
  n=0
  s=0
  if [[ "$summary" =~ ^Ran\ ([0-9]+)\ tests? ]]; then n="${BASH_REMATCH[1]}"; fi
  if [[ "$summary" =~ ([0-9]+)\ skipped ]]; then s="${BASH_REMATCH[1]}"; fi
  noun=tests
  if (( n == 1 )); then noun=test; fi
  tests=$((tests + n))
  skipped=$((skipped + s))
  if (( status != 0 )); then
    failed=$((failed + 1))
    printf 'FAIL  %s\n' "$label"
    # The failed tests, or why the suite could not be loaded.
    grep -E '^[[:space:]]+(FAILED|ABORTED)|^Ran |Cannot open load file|^Symbol.s (function|value)|^Debugger entered' \
         "$log" | cut -c1-240 || tail -n 8 "$log" | cut -c1-240
    echo "      log: $log"
  elif (( n > 0 && s == n )); then
    all_skipped=$((all_skipped + 1))
    printf 'SKIP  %s: all %d %s SKIPPED\n' "$label" "$n" "$noun"
    if [[ "${HELHEIM_ERT_STRICT:-}" == 1 ]]; then
      failed=$((failed + 1))
    fi
  elif (( s > 0 )); then
    printf 'PASS  %s: %d %s, %d SKIPPED\n' "$label" "$n" "$noun" "$s"
  else
    printf 'PASS  %s: %d %s\n' "$label" "$n" "$noun"
  fi
done
if (( ran == 0 )); then
  rmdir "$logs" 2>/dev/null || true
  echo "No installed test suite matched '$filter'." >&2
  exit 1
fi
echo
echo "$ran suites, $failed failed, $all_skipped with every test skipped;" \
     "$tests tests, $skipped SKIPPED."
if (( skipped > 0 )); then
  echo "Skipped tests need a program, grammar or display this machine lacks:" \
       "see test/README.org."
fi
if (( failed == 0 )) && [[ "${HELHEIM_ERT_KEEP_LOGS:-}" != 1 ]]; then
  rm -rf "$logs"
else
  echo "Logs: $logs"
fi
(( failed == 0 ))
