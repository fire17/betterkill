#!/bin/sh
# betterkill test runner — runs the suite under every available shell.
here="$(cd "$(dirname "$0")" && pwd)"
BETTERKILL_SH="$here/../betterkill.sh"
export BETTERKILL_SH

failed=0; ran=0
for shell in bash zsh; do
    command -v "$shell" >/dev/null 2>&1 || { printf 'skip: %s not installed\n' "$shell"; continue; }
    ran=$((ran + 1))
    if BETTERKILL_TEST_LABEL="$shell/suite" "$shell" "$here/suite.sh"; then :; else
        failed=$((failed + 1)); printf '>>> %s/suite FAILED\n' "$shell" >&2
    fi
done

# POSIX smoke: must source + print version under BOTH dash and sh — on macOS
# sh is bash in posix mode, a different animal than dash (bettercd v0.2.0 sourced
# fine under dash but broke under sh; test both, no break)
for shell in dash sh; do
    if command -v "$shell" >/dev/null 2>&1; then
        ran=$((ran + 1))
        if "$shell" -c ". '$BETTERKILL_SH' && betterkill version >/dev/null"; then
            printf '%s/smoke: 1 passed, 0 failed\n' "$shell"
        else
            failed=$((failed + 1)); printf '>>> %s/smoke FAILED\n' "$shell" >&2
        fi
    fi
done

if [ "$failed" -eq 0 ]; then printf 'ALL GREEN (%d test files)\n' "$ran"
else printf '%d/%d test file(s) failed\n' "$failed" "$ran" >&2; exit 1; fi
