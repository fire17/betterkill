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

# ---- new features (run BEFORE test 11, which uninstalls betterkill) ----------
# Victims are perl processes with a rewritten $0: a unique comm matchable by
# pgrep -x AND -f on macOS and Linux, that stays alive and can trap TERM.
# (Copied binaries are SIGKILLed instantly by macOS codesigning — hence perl.)
HAVE_PERL=""; command -v perl >/dev/null 2>&1 && HAVE_PERL=1
bk_spawn() { # $1 = unique name (<=15 chars), $2 = "trap" to ignore TERM
    if [ "${2-}" = trap ]; then
        perl -e '$SIG{TERM}="IGNORE"; $0=$ARGV[0]; sleep 30' "$1" &
    else
        perl -e '$0=$ARGV[0]; sleep 30' "$1" &
    fi
}

# B1. dry-run: `betterkill ls NAME` tables the target but kills NOTHING
if [ -n "$HAVE_PERL" ]; then
    bk_spawn "bkdry$$"; victim=$!; sleep 0.3
    out="$(betterkill ls "bkdry$$" </dev/null 2>/dev/null)"; rc=$?
    printf '%s' "$out" | grep -q "$victim" && [ "$rc" -eq 0 ] && ps -p "$victim" >/dev/null 2>&1
    check "B1 ls dry-run: shows victim, kills nothing" $?
    command kill "$victim" 2>/dev/null
else printf 'skip: perl missing, B1 dry-run skipped\n'; fi

# B2. --sure escalates: a TERM-ignoring victim gets KILLed
if [ -n "$HAVE_PERL" ]; then
    bk_spawn "bksure$$" trap; victim=$!; sleep 0.3
    kill --sure "bksure$$" </dev/null 2>/dev/null
    sleep 0.3
    ! ps -p "$victim" >/dev/null 2>&1; check "B2 --sure: TERM-trapping victim KILLed" $?
    command kill -9 "$victim" 2>/dev/null
else printf 'skip: perl missing, B2 --sure skipped\n'; fi

# B3. port ranges + comma-lists (needs lsof + python3; skip like test 7)
if command -v lsof >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    pA=41911; pB=41912
    python3 -m http.server "$pA" >/dev/null 2>&1 & sA=$!
    python3 -m http.server "$pB" >/dev/null 2>&1 & sB=$!
    sleep 1
    if [ -n "$(lsof -ti:"$pA" 2>/dev/null)" ] && [ -n "$(lsof -ti:"$pB" 2>/dev/null)" ]; then
        kill ":$pA,:$pB" 2>/dev/null
        sleep 0.5
        [ -z "$(lsof -ti:"$pA" 2>/dev/null)" ] && [ -z "$(lsof -ti:"$pB" 2>/dev/null)" ]
        check "B3 comma-list :$pA,:$pB" $?
        python3 -m http.server "$pA" >/dev/null 2>&1 & sA=$!
        sleep 1
        kill ":$((pA - 1))-$((pA + 1))" 2>/dev/null
        sleep 0.5
        [ -z "$(lsof -ti:"$pA" 2>/dev/null)" ]; check "B3 range :$((pA - 1))-$((pA + 1))" $?
    else
        command kill -9 "$sA" "$sB" 2>/dev/null
        printf 'skip: could not bind B3 test ports\n'
    fi
else
    printf 'skip: lsof/python3 missing, B3 range/list tests skipped\n'
fi

# B4. `betterkill last` repeats the most recent kill (target + signal)
if [ -n "$HAVE_PERL" ]; then
    bk_spawn "bklast$$"; v1=$!; sleep 0.3
    kill "bklast$$" </dev/null 2>/dev/null   # records last target + sig
    sleep 0.3
    bk_spawn "bklast$$"; v2=$!; sleep 0.3
    betterkill last </dev/null 2>/dev/null
    sleep 0.3
    ! ps -p "$v2" >/dev/null 2>&1; check "B4 last repeats most recent kill" $?
    command kill "$v1" "$v2" 2>/dev/null
else printf 'skip: perl missing, B4 last skipped\n'; fi

# B5. -E cmdline regex: refused in scripts, works forced-interactive with [y]
if [ -n "$HAVE_PERL" ]; then
    bk_spawn "bkre$$"; victim=$!; sleep 0.3
    out="$(kill -E "bkre$$" </dev/null 2>&1)"; rc=$?
    ps -p "$victim" >/dev/null 2>&1 && [ "$rc" -ne 0 ]
    check "B5 -E cmdline match refused in scripts" $?
    _BETTERKILL_FORCE_INTERACTIVE=1
    kill -E "bkre$$" 2>/dev/null <<'EOF'
y
EOF
    unset _BETTERKILL_FORCE_INTERACTIVE
    sleep 0.3
    ! ps -p "$victim" >/dev/null 2>&1; check "B5 -E kills after [y] when interactive" $?
else printf 'skip: perl missing, B5 -E skipped\n'; fi

# B6. EPERM hint: killing root-owned pid 1 hints sudo (never auto-sudo)
if [ "$(id -u)" -ne 0 ]; then
    out="$(kill 1 </dev/null 2>&1)"; rc=$?
    [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "sudo"
    check "B6 EPERM hint mentions sudo" $?
else
    printf 'skip: running as root, B6 EPERM hint not testable\n'
fi

# B8. fzf pick — skipped if fzf present (picker not scriptable); otherwise
# assert the [y/N] multi-kill fallback still works (two same-named victims)
if [ -n "$HAVE_PERL" ] && ! command -v fzf >/dev/null 2>&1; then
    bk_spawn "bkmulti$$"; m1=$!
    bk_spawn "bkmulti$$"; m2=$!
    sleep 0.3
    _BETTERKILL_FORCE_INTERACTIVE=1
    kill "bkmulti$$" 2>/dev/null <<'EOF'
y
EOF
    unset _BETTERKILL_FORCE_INTERACTIVE
    sleep 0.3
    ! ps -p "$m1" >/dev/null 2>&1 && ! ps -p "$m2" >/dev/null 2>&1
    check "B8 [y/N] multi-kill fallback (no fzf)" $?
    command kill "$m1" "$m2" 2>/dev/null
else
    printf 'skip: fzf present or perl missing — B8 picker not scriptable\n'
fi

# ---- MULTI-PID regression (zsh does NOT word-split unquoted $var — a 2+ pid
# list must still kill EVERY pid AND count correctly; these FAIL pre-fix on zsh
# and run regardless of a locally-installed fzf, unlike B8) --------------------

# RB1. multi-match [y/N] name kill: BOTH same-named victims die + prompt says "2".
# Subshell with a trimmed PATH hides any real fzf so the [y/N] path is exercised.
if [ -n "$HAVE_PERL" ]; then
    bk_spawn "bkyn$$"; y1=$!
    bk_spawn "bkyn$$"; y2=$!
    sleep 0.3
    _BETTERKILL_FORCE_INTERACTIVE=1
    _bk_ynlog="$(mktemp)"
    ( PATH=/usr/bin:/bin; kill "bkyn$$" ) 2>"$_bk_ynlog" <<'EOF'
y
EOF
    unset _BETTERKILL_FORCE_INTERACTIVE
    sleep 0.3
    { ! ps -p "$y1" >/dev/null 2>&1 && ! ps -p "$y2" >/dev/null 2>&1; }
    check "RB1 multi [y/N] name-kill: BOTH victims dead" $?
    grep -q "to 2 process" "$_bk_ynlog"; check "RB1 confirm prompt counts 2 (not 1)" $?
    rm -f "$_bk_ynlog"; command kill "$y1" "$y2" 2>/dev/null
else printf 'skip: perl missing, RB1 multi [y/N] skipped\n'; fi

# RB2. --sure over TWO TERM-trapping victims: both escalate to KILL + "2 alive".
if [ -n "$HAVE_PERL" ]; then
    bk_spawn "bksm$$" trap; s1=$!
    bk_spawn "bksm$$" trap; s2=$!
    sleep 0.3
    _bk_sureout="$(kill --sure "bksm$$" </dev/null 2>&1)"
    sleep 0.3
    { ! ps -p "$s1" >/dev/null 2>&1 && ! ps -p "$s2" >/dev/null 2>&1; }
    check "RB2 --sure multi: BOTH TERM-trapping victims KILLed" $?
    printf '%s' "$_bk_sureout" | grep -q "2 alive"; check "RB2 --sure escalate counts 2 alive" $?
    command kill -9 "$s1" "$s2" 2>/dev/null
else printf 'skip: perl missing, RB2 --sure multi skipped\n'; fi

# 11. uninstall restores the pre-existing custom kill (session-level)
HOME_SAVE="$HOME"; HOME="$(mktemp -d)"  # no rc files: uninstall only touches session
betterkill uninstall >/dev/null 2>&1
HOME="$HOME_SAVE"
case "$(kill probe 2>/dev/null)" in "custom-kill probe") :;; *) false;; esac
check "uninstall restores previous custom kill" $?

printf '%s: %d passed, %d failed\n' "${BETTERKILL_TEST_LABEL:-suite}" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
