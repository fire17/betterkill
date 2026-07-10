# betterkill — bash completion for the `kill` wrapper and `betterkill`.
#
# Install:  source /path/to/completions/betterkill.bash   (from ~/.bashrc)
#
# bash 3.2 compatible (macOS default): no mapfile, no ${var,,}, no readarray.
# Offers live :ports (lsof listeners), process names (ps), signal flags, and
# betterkill subcommands. Degrades to silence when lsof / ps are missing.
# Runs the tools only on TAB — no startup cost, no caching daemon.

_betterkill_ports_bare() {   # bare port numbers, one line each
    command -v lsof >/dev/null 2>&1 || return 0
    lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null \
        | awk 'NR>1 { n=$(NF-1); sub(/.*:/,"",n); if (n ~ /^[0-9]+$/) print n }' \
        | sort -un | tr '\n' ' '
}

_betterkill_ports_colon() { # :PORT tokens
    local p out=""
    for p in $(_betterkill_ports_bare); do out="$out :$p"; done
    printf '%s' "$out"
}

_betterkill_names() {        # basename of each process' comm, deduped
    command -v ps >/dev/null 2>&1 || return 0
    ps -axo comm= 2>/dev/null | sed 's#.*/##' | sort -u | tr '\n' ' '
}

_betterkill_complete() {
    local cur prev
    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD-1]}"
    COMPREPLY=()

    # a signal NAME follows -s / -n
    if [ "$prev" = "-s" ] || [ "$prev" = "-n" ]; then
        COMPREPLY=( $(compgen -W "TERM KILL HUP INT QUIT STOP CONT USR1 USR2" -- "$cur") )
        return 0
    fi

    # flag / signal position
    case "$cur" in
        -*)
            COMPREPLY=( $(compgen -W "-1 -9 -15 -TERM -KILL -HUP -INT -USR1 -USR2 -s --sure -E -l" -- "$cur") )
            return 0
            ;;
    esac

    # port context. ':' is a COMP_WORDBREAKS char by default, so `:3000` arrives
    # as the two words ':' and '3000'. When the previous word is the bare ':'
    # we complete BARE numbers (the ':' stays in place); otherwise (colon not a
    # wordbreak, or the ':' is the current word) we complete whole :PORT tokens.
    if [ "$prev" = ":" ]; then
        COMPREPLY=( $(compgen -W "$(_betterkill_ports_bare)" -- "$cur") )
        return 0
    fi
    case "$cur" in
        :*)
            COMPREPLY=( $(compgen -W "$(_betterkill_ports_colon)" -- "$cur") )
            return 0
            ;;
    esac

    # general target position: betterkill subcommands (first word only) + ports + names
    local extra=""
    if [ "${COMP_WORDS[0]}" = "betterkill" ] && [ "$COMP_CWORD" -eq 1 ]; then
        extra="status uninstall version help ls last"
    fi
    COMPREPLY=( $(compgen -W "$extra $(_betterkill_ports_colon) $(_betterkill_names)" -- "$cur") )
    return 0
}

complete -F _betterkill_complete kill betterkill
