#!/bin/sh
# shellcheck disable=SC1090,SC2181,SC2217,SC2319
#   SC2217: `kill` here is betterkill's name-kill (stdin closed on purpose);
#   SC2319: $? after [ ] conditions is exactly what check() consumes.
# betterkill test suite — runs under bash and zsh.
# Usage: BETTERKILL_SH=/path/to/betterkill.sh <shell> tests/suite.sh

BETTERKILL_SH="${BETTERKILL_SH:-$(dirname "$0")/../betterkill.sh}"
case "$BETTERKILL_SH" in /*) ;; *) BETTERKILL_SH="$PWD/$BETTERKILL_SH" ;; esac

PASS=0; FAIL=0
check() { if [ "$2" -eq 0 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1" >&2; fi; }

# capture-and-restore: a pre-existing custom kill must survive uninstall
kill() { echo "custom-kill $*"; }

. "$BETTERKILL_SH"

# 1. version
betterkill version | grep -q "betterkill $BETTERKILL_VERSION"; check "version" $?

# 2. takeover happened
case "$(kill 2>&1)" in usage:*) :;; *) false;; esac; check "kill is betterkill (usage on no args)" $?

# 3. plain pid kill (TERM), silent success like normal kill
sleep 300 &
victim=$!
out="$(kill "$victim" 2>&1)"; rc=$?
sleep 0.3
! ps -p "$victim" >/dev/null 2>&1 && [ $rc -eq 0 ] && [ -z "$out" ]
check "pid kill: TERM, silent, dead" $?

# 4. signal flag: -9
sleep 300 &
victim=$!
kill -9 "$victim" 2>/dev/null
sleep 0.3
! ps -p "$victim" >/dev/null 2>&1; check "kill -9 <pid>" $?

# 5. kill -l passthrough lists signals
kill -l 2>/dev/null | grep -qi "term\|15"; check "kill -l passthrough" $?

# 6. name kill by exact process name (unique binary copy — never bystanders)
TMPBIN="$(mktemp -d)/bk-victim-$$"
cp "$(command -v sleep)" "$TMPBIN"
"$TMPBIN" 299 &
victim=$!
kill "${TMPBIN##*/}" </dev/null 2>/dev/null
sleep 0.3
! ps -p "$victim" >/dev/null 2>&1; check "name kill via exact pgrep" $?

# 6b. cmdline-fuzzy match is refused when non-interactive (bystander safety)
sleep 297 &
victim=$!
out="$(kill "sleep 297" </dev/null 2>&1)"; rc=$?
ps -p "$victim" >/dev/null 2>&1 && [ $rc -ne 0 ]
check "fuzzy cmdline match refused in scripts" $?

# 6c. cmdline-fuzzy works interactively with confirmation
_BETTERKILL_FORCE_INTERACTIVE=1
kill "sleep 297" 2>/dev/null <<'EOF'
y
EOF
unset _BETTERKILL_FORCE_INTERACTIVE
sleep 0.3
! ps -p "$victim" >/dev/null 2>&1; check "fuzzy cmdline kill after [y] confirm" $?

# 7. port kill (needs lsof + python3; skip quietly if absent)
if command -v lsof >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    port=41893
    python3 -m http.server "$port" >/dev/null 2>&1 &
    srv=$!
    sleep 1
    if [ -n "$(lsof -ti:"$port" 2>/dev/null)" ]; then
        kill ":$port" 2>/dev/null
        sleep 0.5
        [ -z "$(lsof -ti:"$port" 2>/dev/null)" ]; check "port kill :$port" $?

        # 8. bare number falls back to port when no such pid
        python3 -m http.server "$port" >/dev/null 2>&1 &
        srv=$!
        sleep 1
        if ps -p "$port" >/dev/null 2>&1; then
            kill ":$port" 2>/dev/null  # a real pid $port exists on this machine: cleanup only
            printf 'skip: pid %s exists, bare-number fallback not testable here\n' "$port"
        else
            kill "$port" 2>/dev/null
            sleep 0.5
            [ -z "$(lsof -ti:"$port" 2>/dev/null)" ]; check "bare number → port fallback" $?
        fi
    else
        command kill -9 "$srv" 2>/dev/null
        printf 'skip: could not bind test port %s\n' "$port"
    fi
else
    printf 'skip: lsof/python3 missing, port tests skipped\n'
fi

# 9. miss messages
out="$(kill :49999 2>&1)"; rc=$?
[ $rc -ne 0 ] && printf '%s' "$out" | grep -q "nothing listening"; check "port miss message + rc" $?
out="$(kill no-such-process-zzz 2>&1)"; rc=$?
[ $rc -ne 0 ] && printf '%s' "$out" | grep -q "no process matching"; check "name miss message + rc" $?

# 10. status runs
betterkill status >/dev/null 2>&1; check "betterkill status" $?

# 11. uninstall restores the pre-existing custom kill (session-level)
HOME_SAVE="$HOME"; HOME="$(mktemp -d)"  # no rc files: uninstall only touches session
betterkill uninstall >/dev/null 2>&1
HOME="$HOME_SAVE"
case "$(kill probe 2>/dev/null)" in "custom-kill probe") :;; *) false;; esac
check "uninstall restores previous custom kill" $?

printf '%s: %d passed, %d failed\n' "${BETTERKILL_TEST_LABEL:-suite}" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
