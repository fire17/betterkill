#!/bin/sh
# shellcheck disable=SC3044,SC3054,SC2154,SC2059
#   SC3044/SC3054/SC2154: builtin/functions[]/declare are bash/zsh-only and
#   always guarded by $ZSH_VERSION/$BASH_VERSION checks. SC2059: color vars
#   in printf formats are ours, never user input.
# betterkill — a better kill: everything kill does (pids, %jobs, pgids,
# signals, -l), plus :ports and process names. Safe takeover, one-command
# uninstall. https://github.com/fire17/betterkill
#
# Source this file from your shell rc (or let install.sh add the block):
#   source /path/to/betterkill.sh
#
#   kill <pid>          exactly normal kill (TERM by default)
#   kill %1  /  -1234   job specs and process groups still work
#   kill -9 <target>    any signal, for every target kind below
#   kill :3000          kill whatever is LISTENING on port 3000
#   kill 3000           pid 3000 if it exists, else port 3000
#   kill node           kill by process name (lists matches, confirms if many)
#   kill -l             list signals (passthrough)
#
#   betterkill status     what owns kill, prev capture, deps
#   betterkill uninstall  restore your previous kill + remove the rc block
#   BETTERKILL_TAKEOVER=0 before sourcing: define betterkill only, leave kill alone

BETTERKILL_VERSION="0.2.0"

# --- previous-kill capture (runs once, at source time) ------------------------
__betterkill_detect() {
    _bk_body=""
    if [ -n "${ZSH_VERSION-}" ]; then
        _bk_body="${functions[kill]-}"
    elif [ -n "${BASH_VERSION-}" ]; then
        _bk_body="$(declare -f kill 2>/dev/null)"
    fi
    case "$_bk_body" in
        *betterkill*) return 0 ;;  # re-source: keep previous capture
        "") _BETTERKILL_PREV="" ;;
        *)
            # user had their own kill function: capture it for uninstall
            _BETTERKILL_PREV="function"
            if [ -n "${ZSH_VERSION-}" ]; then
                functions[__betterkill_prev_kill]="${functions[kill]}"
            elif [ -n "${BASH_VERSION-}" ]; then
                eval "__betterkill_prev_kill() $(declare -f kill | sed '1d')" 2>/dev/null
            fi
            ;;
    esac
    unset _bk_body
}

# The shell's own kill (has %job / pgid powers external /bin/kill lacks).
if [ -n "${ZSH_VERSION-}" ] || [ -n "${BASH_VERSION-}" ]; then
    __betterkill_kill() { builtin kill "$@"; }
else
    __betterkill_kill() { command kill "$@"; }
fi

__betterkill_colors() {
    if [ -t 2 ] && [ "${TERM-}" != dumb ]; then
        _bk_C='\033[1;36m' _bk_G='\033[1;32m' _bk_Y='\033[1;33m' _bk_D='\033[2m' _bk_R='\033[0m'
    else
        _bk_C='' _bk_G='' _bk_Y='' _bk_D='' _bk_R=''
    fi
}

# --- pid-list primitives (zsh-safe) --------------------------------------------
# zsh does NOT word-split unquoted parameter expansions, so `cmd $list` passes a
# space-separated pid list as ONE argument there — every multi-pid op is broken
# unless we split explicitly. These helpers split on newlines via a heredoc-fed
# `while read` (portable across sh/dash/zsh and, unlike a pipe, keeps rc + vars in
# the current shell). ALL pid-list iteration/kills route through them.

__betterkill_count() { # $1 = space-sep list -> stdout: element count
    _bk_ct=0
    while IFS= read -r _bk_cp; do
        [ -n "$_bk_cp" ] && _bk_ct=$((_bk_ct + 1))
    done <<__BK_EOF__
$(printf '%s\n' "$1" | tr ' ' '\n')
__BK_EOF__
    printf '%s' "$_bk_ct"
}

__betterkill_survivors() { # $1 = space-sep pids -> stdout: still-alive pids, trimmed
    _bk_sv=""
    while IFS= read -r _bk_sp; do
        [ -n "$_bk_sp" ] || continue
        command ps -p "$_bk_sp" >/dev/null 2>&1 && _bk_sv="$_bk_sv$_bk_sp "
    done <<__BK_EOF__
$(printf '%s\n' "$1" | tr ' ' '\n')
__BK_EOF__
    printf '%s' "${_bk_sv% }"
}

__betterkill_ksend() { # $1 = signal, $2 = space-sep pids -> kill each; rc0 if any hit
    _bk_ks=1
    while IFS= read -r _bk_kp; do
        [ -n "$_bk_kp" ] || continue
        command kill "-$1" "$_bk_kp" 2>/dev/null && _bk_ks=0
    done <<__BK_EOF__
$(printf '%s\n' "$2" | tr ' ' '\n')
__BK_EOF__
    return "$_bk_ks"
}

# --- helpers: dry-run rows, --sure escalation, hints ---------------------------

__betterkill_dryrows() { # $1 = space-sep pids, $2 = rule label; prints table rows
    while IFS= read -r _bk_p; do
        [ -n "$_bk_p" ] || continue
        _bk_cmd="$(command ps -o command= -p "$_bk_p" 2>/dev/null | cut -c1-58)"
        printf "  ${_bk_C}%-7s${_bk_R} %-58s ${_bk_D}%s${_bk_R}\n" "$_bk_p" "$_bk_cmd" "$2"
    done <<__BK_EOF__
$(printf '%s\n' "$1" | tr ' ' '\n')
__BK_EOF__
}

# --sure: after the initial signal, poll ≤2s for survivors then KILL them.
# No-op unless _bk_sure is set; no-op if the chosen signal is already lethal.
__betterkill_escalate() { # $1 = space-sep pids just signalled
    [ -n "${_bk_sure-}" ] || return 0
    case "$_bk_sig" in 9|KILL|SIGKILL) return 0 ;; esac
    _bk_i=0
    while [ "$_bk_i" -lt 10 ]; do
        _bk_alive="$(__betterkill_survivors "$1")"
        [ -z "$_bk_alive" ] && return 0
        command sleep 0.2
        _bk_i=$((_bk_i + 1))
    done
    _bk_alive="$(__betterkill_survivors "$1")"
    [ -n "$_bk_alive" ] || return 0
    _bk_ka="$(__betterkill_count "$_bk_alive")"
    __betterkill_ksend 9 "$_bk_alive"
    printf "${_bk_G}⚡${_bk_R} %s → ${_bk_Y}%s alive${_bk_R} → ${_bk_R}KILL → ${_bk_G}clean${_bk_R}\n" \
        "$_bk_sig" "$_bk_ka" >&2
    return 0
}

# EPERM hint: a failed pid kill whose target belongs to another user.
__betterkill_eperm_hint() { # $1 = pid, $2 = sig
    command ps -p "$1" >/dev/null 2>&1 || return 0
    _bk_owner="$(command ps -o user= -p "$1" 2>/dev/null | tr -d ' 	')"
    [ -n "$_bk_owner" ] || return 0
    [ "$_bk_owner" = "$(id -un 2>/dev/null)" ] && return 0
    printf 'betterkill: pid %s belongs to %s — try: sudo /bin/kill -%s %s\n' \
        "$1" "$_bk_owner" "$2" "$1" >&2
}

# Docker hint: a port kill landing on Docker's proxy — name the container too.
__betterkill_docker_hint() { # $1 = port, $2 = pids
    _bk_dh=""
    while IFS= read -r _bk_p; do
        [ -n "$_bk_p" ] || continue
        case "$(command ps -o command= -p "$_bk_p" 2>/dev/null)" in
            *docker-proxy*|*com.docker*) _bk_dh=1 ;;
        esac
    done <<__BK_EOF__
$(printf '%s\n' "$2" | tr ' ' '\n')
__BK_EOF__
    [ -n "$_bk_dh" ] || return 0
    command -v docker >/dev/null 2>&1 || return 0
    _bk_dc="$(command docker ps --filter "publish=$1" --format '{{.Names}} ({{.ID}})' 2>/dev/null | head -1)"
    [ -n "$_bk_dc" ] || return 0
    printf 'betterkill: port %s is published by container %s — docker stop %s\n' \
        "$1" "$_bk_dc" "${_bk_dc%% *}" >&2
}

# --- target kinds --------------------------------------------------------------

__betterkill_port() { # $1 = port, $2 = "quiet" to let the caller own the miss
    if ! command -v lsof >/dev/null 2>&1; then
        printf 'betterkill: lsof not found — cannot resolve ports\n' >&2
        return 127
    fi
    _bk_pids="$(command lsof -ti:"$1" 2>/dev/null | __betterkill_filter_safe)"
    if [ -z "$_bk_pids" ]; then
        [ "${2-}" = quiet ] && return 3
        printf 'betterkill: nothing listening on port %s\n' "$1" >&2
        return 1
    fi
    if [ -n "${_bk_dry-}" ]; then
        __betterkill_dryrows "$_bk_pids" ":$1"
        return 0
    fi
    __betterkill_docker_hint "$1" "$_bk_pids"
    __betterkill_ksend "$_bk_sig" "$_bk_pids"
    command sleep 0.2
    __betterkill_escalate "$_bk_pids"
    _bk_still="$(command lsof -ti:"$1" 2>/dev/null | grep -v "^$$\$")"
    if [ -z "$_bk_still" ]; then
        printf "${_bk_G}⚡${_bk_R} killed ${_bk_C}%s${_bk_R} on port ${_bk_C}%s${_bk_R} ${_bk_D}(%s)${_bk_R}\n" \
            "$_bk_pids" "$1" "$_bk_sig" >&2
        return 0
    fi
    printf "${_bk_Y}⚡${_bk_R} sent %s to pid(s) %s on port %s ${_bk_D}— still up; try${_bk_R} kill -9 :%s\n" \
        "$_bk_sig" "$_bk_pids" "$1" "$1" >&2
    return 1
}

# Port SET: comma-list + N-M ranges (cap span 1024). One miss msg for the whole
# set; matches on any single port make the set succeed.
__betterkill_portspec() { # $1 = spec after leading ':' (may hold commas/ranges)
    _bk_any=""; _bk_prc=0; _bk_spec="$1"
    while [ -n "$_bk_spec" ]; do
        case "$_bk_spec" in
            *,*) _bk_elem="${_bk_spec%%,*}"; _bk_spec="${_bk_spec#*,}" ;;
            *)   _bk_elem="$_bk_spec"; _bk_spec="" ;;
        esac
        _bk_elem="${_bk_elem#:}"
        [ -n "$_bk_elem" ] || continue
        case "$_bk_elem" in
            *-*)
                _bk_lo="${_bk_elem%%-*}"; _bk_hi="${_bk_elem##*-}"
                case "$_bk_lo" in ''|*[!0-9]*) _bk_lo="" ;; esac
                case "$_bk_hi" in ''|*[!0-9]*) _bk_hi="" ;; esac
                if [ -z "$_bk_lo" ] || [ -z "$_bk_hi" ] || [ "$_bk_hi" -lt "$_bk_lo" ]; then
                    printf 'betterkill: bad port range %s\n' "$_bk_elem" >&2; _bk_prc=1; continue
                fi
                if [ "$((_bk_hi - _bk_lo))" -gt 1024 ]; then
                    printf 'betterkill: port range %s too wide (max 1024 ports)\n' "$_bk_elem" >&2
                    _bk_prc=1; continue
                fi
                _bk_pn="$_bk_lo"
                while [ "$_bk_pn" -le "$_bk_hi" ]; do
                    __betterkill_port "$_bk_pn" quiet && _bk_any=1
                    _bk_pn=$((_bk_pn + 1))
                done
                ;;
            *[!0-9]*) printf 'betterkill: bad port %s\n' "$_bk_elem" >&2; _bk_prc=1 ;;
            *) __betterkill_port "$_bk_elem" quiet && _bk_any=1 ;;
        esac
    done
    if [ -z "$_bk_any" ]; then
        [ "$_bk_prc" -eq 0 ] && printf 'betterkill: nothing listening on port(s) %s\n' "$1" >&2
        return 1
    fi
    return 0
}

__betterkill_interactive() {
    [ -n "${_BETTERKILL_FORCE_INTERACTIVE-}" ] && return 0
    [ -t 0 ] && [ -t 2 ]
}

# pids of this shell and every ancestor — never legitimate kill targets here
__betterkill_ancestors() {
    _bk_anc="$$"
    _bk_cur="$$"
    while [ "$_bk_cur" -gt 1 ] 2>/dev/null; do
        _bk_cur="$(command ps -o ppid= -p "$_bk_cur" 2>/dev/null | tr -d ' 	')"
        case "$_bk_cur" in ''|*[!0-9]*) break ;; esac
        _bk_anc="$_bk_anc $_bk_cur"
        [ "$_bk_cur" -le 1 ] && break
    done
    printf '%s' "$_bk_anc"
}

__betterkill_filter_safe() { # stdin: pids one per line → stdout: safe pids, space-sep
    _bk_safe=""
    _bk_ancs=" $(__betterkill_ancestors) "
    while IFS= read -r _bk_p; do
        [ -n "$_bk_p" ] || continue
        case "$_bk_ancs" in *" $_bk_p "*) continue ;; esac
        _bk_safe="$_bk_safe$_bk_p "
    done
    printf '%s' "${_bk_safe% }"
}

__betterkill_name() { # $1 = name pattern (or -E regex when _bk_force_fuzzy set)
    if ! command -v pgrep >/dev/null 2>&1; then
        printf 'betterkill: pgrep not found — cannot resolve names\n' >&2
        return 127
    fi
    # exact process name → name substring → (interactive only) full cmdline.
    # cmdline matching hits innocent bystanders whose argv merely CONTAINS the
    # string, so it always confirms and never runs in scripts. -E (_bk_force_fuzzy)
    # routes straight to the cmdline tier under the very same gate.
    _bk_fuzzy=""
    if [ -n "${_bk_force_fuzzy-}" ]; then
        if [ -z "${_bk_dry-}" ] && ! __betterkill_interactive; then
            printf 'betterkill: -E cmdline match needs an interactive shell (bystander safety)\n' >&2
            return 1
        fi
        _bk_pids="$(command pgrep -f -- "$1" 2>/dev/null | __betterkill_filter_safe)"
        [ -n "$_bk_pids" ] && _bk_fuzzy=1
    else
        _bk_pids="$(command pgrep -x -- "$1" 2>/dev/null | __betterkill_filter_safe)"
        [ -n "$_bk_pids" ] || _bk_pids="$(command pgrep -- "$1" 2>/dev/null | __betterkill_filter_safe)"
        if [ -z "$_bk_pids" ] && { __betterkill_interactive || [ -n "${_bk_dry-}" ]; }; then
            _bk_pids="$(command pgrep -f -- "$1" 2>/dev/null | __betterkill_filter_safe)"
            [ -n "$_bk_pids" ] && _bk_fuzzy=1
        fi
    fi
    if [ -z "$_bk_pids" ]; then
        printf 'betterkill: no process matching %s\n' "$1" >&2
        return 1
    fi
    if [ -n "${_bk_dry-}" ]; then
        __betterkill_dryrows "$_bk_pids" "name${_bk_fuzzy:+ (cmdline)}"
        return 0
    fi
    _bk_n="$(__betterkill_count "$_bk_pids")"
    # show what's about to die
    command ps -o pid=,command= -p "$(printf '%s' "$_bk_pids" | tr ' ' ',')" 2>/dev/null \
        | cut -c1-100 | sed 's/^/  /' >&2
    if __betterkill_interactive && { [ "$_bk_n" -gt 1 ] || [ -n "$_bk_fuzzy" ]; }; then
        [ -n "$_bk_fuzzy" ] && printf "${_bk_D}betterkill: matched by full command line, not process name${_bk_R}\n" >&2
        if [ "$_bk_n" -gt 1 ] && command -v fzf >/dev/null 2>&1; then
            # >1 match + fzf: pick instead of all-or-nothing
            _bk_sel="$(command ps -o pid=,command= -p "$(printf '%s' "$_bk_pids" | tr ' ' ',')" 2>/dev/null \
                | command fzf --multi --height=~40% --prompt="kill ($_bk_sig) > " 2>/dev/null \
                | awk '{print $1}' | tr '\n' ' ')"
            if [ -z "$_bk_sel" ]; then
                printf 'betterkill: aborted.\n' >&2; return 1
            fi
            _bk_pids="$_bk_sel"; _bk_n="$(__betterkill_count "$_bk_pids")"
        else
            printf "betterkill: send %s to ${_bk_Y}%s${_bk_R} process(es) matching ${_bk_C}%s${_bk_R}? [y/N] " \
                "$_bk_sig" "$_bk_n" "$1" >&2
            read -r _bk_ans
            case "$_bk_ans" in y|Y|yes|YES) ;; *) printf 'betterkill: aborted.\n' >&2; return 1 ;; esac
        fi
    fi
    __betterkill_ksend "$_bk_sig" "$_bk_pids"
    __betterkill_escalate "$_bk_pids"
    printf "${_bk_G}⚡${_bk_R} sent %s to %s process(es) matching ${_bk_C}%s${_bk_R}\n" \
        "$_bk_sig" "$_bk_n" "$1" >&2
    return 0
}

__betterkill_one() { # $1 = one target; $_bk_sig already set
    case "$1" in
        '')  return 64 ;;
        %*)  # job spec — not resolvable to pids for a dry preview
             [ -n "${_bk_dry-}" ] && {
                 printf "  ${_bk_C}%-7s${_bk_R} %-58s ${_bk_D}%s${_bk_R}\n" "—" "$1" "job"; return 0; }
             __betterkill_kill "-$_bk_sig" "$1" ;;
        -*)  # process group
             [ -n "${_bk_dry-}" ] && {
                 printf "  ${_bk_C}%-7s${_bk_R} %-58s ${_bk_D}%s${_bk_R}\n" "—" "$1" "pgid"; return 0; }
             __betterkill_kill "-$_bk_sig" -- "$1" ;;
        :*)  __betterkill_portspec "${1#:}" ;;
        *[!0-9]*) __betterkill_name "$1" ;;
        *)
            # bare number: a real pid wins (normal kill first), else port
            if command ps -p "$1" >/dev/null 2>&1; then
                [ -n "${_bk_dry-}" ] && { __betterkill_dryrows "$1" "pid"; return 0; }
                if __betterkill_kill "-$_bk_sig" "$1"; then
                    __betterkill_escalate "$1"
                    if command -v lsof >/dev/null 2>&1 \
                        && [ -n "$(command lsof -ti:"$1" 2>/dev/null)" ]; then
                        printf "${_bk_D}betterkill: that was pid %s; port %s also has listeners — use${_bk_R} kill :%s ${_bk_D}for those${_bk_R}\n" \
                            "$1" "$1" "$1" >&2
                    fi
                    return 0
                fi
                __betterkill_eperm_hint "$1" "$_bk_sig"
                return 1
            fi
            __betterkill_port "$1" quiet
            case $? in
                0) return 0 ;;
                3) printf 'betterkill: no pid %s and nothing listening on port %s\n' "$1" "$1" >&2
                   return 1 ;;
                *) return 1 ;;
            esac
            ;;
    esac
}

# --- the killer core (what `kill` becomes) -------------------------------------
__betterkill_run() {
    __betterkill_colors
    case "${1-}" in
        -l|-l*|-L) __betterkill_kill "$@"; return $? ;;    # signal listing
        '') printf 'usage: kill [-SIG|-s SIG] [--sure] [-E pat] pid|%%job|:port|port|name ...\n' >&2
            return 64 ;;
    esac
    # order-insensitive leading flags: -s SIG / -SIG / --sure / -E pat / --
    # _bk_dry="" is critical: a `betterkill ls` interrupted mid-loop must never
    # leave a real kill silently in dry mode (reports success, kills nothing).
    _bk_sig="TERM"; _bk_sure=""; _bk_regex=""; _bk_force_fuzzy=""; _bk_dry=""
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -s|-n) [ -n "${2-}" ] || { printf 'betterkill: %s needs a signal\n' "$1" >&2; return 64; }
                   _bk_sig="$2"; shift 2 ;;
            --sure) _bk_sure=1; shift ;;
            -E) [ -n "${2-}" ] || { printf 'betterkill: -E needs a pattern\n' >&2; return 64; }
                _bk_regex="$2"; shift 2 ;;
            --) shift; break ;;
            --*) printf 'betterkill: unknown option %s\n' "$1" >&2; return 64 ;;
            -[0-9]*|-[A-Za-z]*) _bk_sig="${1#-}"; _bk_sig="${_bk_sig#SIG}"; shift ;;
            *) break ;;
        esac
    done
    # -E: full-cmdline regex, same interactive-only + confirm gate as fuzzy
    if [ -n "$_bk_regex" ]; then
        _bk_force_fuzzy=1
        __betterkill_name "$_bk_regex"; _bk_rrc=$?
        _bk_force_fuzzy=""
        [ "$_bk_rrc" -eq 0 ] && { _BETTERKILL_LAST_SIG="$_bk_sig"; _BETTERKILL_LAST_TARGET="$_bk_regex"; }
        return $_bk_rrc
    fi
    [ "$#" -gt 0 ] || { printf 'betterkill: no target given\n' >&2; return 64; }
    _bk_rc=0; _bk_matched=""
    for _bk_t in "$@"; do
        if __betterkill_one "$_bk_t"; then _bk_matched=1; else _bk_rc=1; fi
    done
    # remember the last successful action for `betterkill last`
    [ -n "$_bk_matched" ] && { _BETTERKILL_LAST_SIG="$_bk_sig"; _BETTERKILL_LAST_TARGET="$*"; }
    return $_bk_rc
}

# --- the betterkill command -----------------------------------------------------
betterkill() {
    case "${1-}" in
        status)    __betterkill_status; return $? ;;
        uninstall) __betterkill_uninstall; return $? ;;
        version|--version|-v) printf 'betterkill %s\n' "$BETTERKILL_VERSION"; return 0 ;;
        ls)        shift; __betterkill_ls "$@"; return $? ;;
        last)      __betterkill_last; return $? ;;
        help|--help|-h|'')    __betterkill_help; return 0 ;;
        *) __betterkill_run "$@" ;;
    esac
}

# betterkill ls TARGET... — dry run: resolve each target exactly like a kill
# would, print a would-kill table, kill NOTHING. rc 0 if anything matched.
# Only a `betterkill` subcommand — `kill ls` still name-kills a process "ls".
__betterkill_ls() {
    if [ "$#" -eq 0 ]; then
        printf 'usage: betterkill ls pid|%%job|:port|port|name ...\n' >&2
        return 64
    fi
    __betterkill_colors
    _bk_dry=1; _bk_sig="TERM"; _bk_lrc=1
    printf "  ${_bk_D}%-7s %-58s %s${_bk_R}\n" "PID" "COMMAND" "RULE"
    for _bk_t in "$@"; do
        __betterkill_one "$_bk_t" && _bk_lrc=0
    done
    _bk_dry=""
    return $_bk_lrc
}

# betterkill last — repeat the most recent kill action (target + signal).
__betterkill_last() {
    __betterkill_colors
    if [ -z "${_BETTERKILL_LAST_TARGET-}" ]; then
        printf 'betterkill: nothing to repeat yet\n' >&2
        return 1
    fi
    printf "betterkill: repeating ${_bk_C}kill -%s %s${_bk_R}\n" \
        "${_BETTERKILL_LAST_SIG:-TERM}" "$_BETTERKILL_LAST_TARGET" >&2
    # shellcheck disable=SC2086  # re-splitting the saved target list is intended
    __betterkill_run "-${_BETTERKILL_LAST_SIG:-TERM}" -- $_BETTERKILL_LAST_TARGET
}

__betterkill_help() {
    # colors only on a tty, honoring NO_COLOR; plain text everywhere else
    if [ -t 1 ] && [ -z "${NO_COLOR-}" ] && [ "${TERM-}" != dumb ]; then
        _bh_T='\033[1;33m' _bh_S='\033[1;34m' _bh_C='\033[1;36m' _bh_G='\033[32m' _bh_D='\033[2m' _bh_R='\033[0m'
    else
        _bh_T='' _bh_S='' _bh_C='' _bh_G='' _bh_D='' _bh_R=''
    fi
    printf "\n  ${_bh_T}⚡ betterkill ${BETTERKILL_VERSION}${_bh_R} ${_bh_D}— a better kill: pids, %%jobs, :ports, and names${_bh_R}\n\n"
    printf "  ${_bh_S}USAGE${_bh_R}\n"
    printf "    ${_bh_C}%-24s${_bh_R} ${_bh_D}%s${_bh_R}\n" \
        "kill <pid>"           "normal kill (TERM), silent on success — as always" \
        "kill %1 / -1234"      "job specs / process groups (shell builtin powers)" \
        "kill -9 <target>"     "any -SIG / -s SIG works for every target kind" \
        "kill :3000"           "kill what's LISTENING on port 3000" \
        "kill :3000-3010"      "port ranges and :a,:b,:c comma-lists" \
        "kill 3000"            "pid 3000 if it exists, else port 3000" \
        "kill node"            "by name (lists matches; asks before multi-kill)" \
        "kill --sure <target>" "TERM, then KILL whatever survives 2s" \
        "kill -E '<regex>'"    "match by full command line (interactive, confirmed)" \
        "kill -l"              "list signals"
    printf "\n  ${_bh_S}COMMANDS${_bh_R}\n"
    printf "    ${_bh_C}%-24s${_bh_R} ${_bh_D}%s${_bh_R}\n" \
        "betterkill ls <target>" "dry run — show what a kill would hit, kill nothing" \
        "betterkill last"        "repeat the most recent kill (target + signal)" \
        "betterkill status"      "who owns kill, captured previous kill, deps" \
        "betterkill uninstall"   "restore previous kill + remove rc block" \
        "betterkill version"     "print version"
    printf "\n  ${_bh_S}ENV${_bh_R}\n"
    printf "    ${_bh_C}%-25s${_bh_R} ${_bh_D}%s${_bh_R}\n" \
        "BETTERKILL_TAKEOVER=0" "source without wrapping kill"
    printf "\n  ${_bh_S}EXAMPLE${_bh_R}\n"
    printf "    ${_bh_G}\$ kill :3000${_bh_R}                   ${_bh_D}# dev server gone, no pid hunting${_bh_R}\n"
    printf "    ${_bh_G}\$ kill -9 :3000${_bh_R}                ${_bh_D}# it really meant it${_bh_R}\n"
    printf "\n  ${_bh_D}safety: TERM by default · fuzzy name-match asks first · your shell is never a target${_bh_R}\n"
    printf "  ${_bh_D}https://github.com/fire17/betterkill${_bh_R}\n\n"
}

__betterkill_status() {
    __betterkill_colors
    printf 'betterkill %s\n' "$BETTERKILL_VERSION"
    _bk_owns="no"
    if [ -n "${ZSH_VERSION-}" ]; then
        case "${functions[kill]-}" in *betterkill*) _bk_owns="yes" ;; esac
    elif [ -n "${BASH_VERSION-}" ]; then
        case "$(declare -f kill 2>/dev/null)" in *betterkill*) _bk_owns="yes" ;; esac
    fi
    printf '  kill is betterkill:  %s\n' "$_bk_owns"
    printf '  previous kill saved: %s\n' "${_BETTERKILL_PREV:-none (was the builtin)}"
    printf '  lsof (ports):        %s\n' "$(command -v lsof >/dev/null 2>&1 && echo ok || echo MISSING)"
    printf '  pgrep (names):       %s\n' "$(command -v pgrep >/dev/null 2>&1 && echo ok || echo MISSING)"
}

__betterkill_uninstall() {
    # 1. remove the marked block from rc files (backup first)
    for _bk_rc in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.bash_profile"; do
        [ -f "$_bk_rc" ] || continue
        grep -q '# >>> betterkill >>>' "$_bk_rc" 2>/dev/null || continue
        command cp -- "$_bk_rc" "$_bk_rc.bak-betterkill-uninstall" || return 1
        awk '/# >>> betterkill >>>/{skip=1} !skip{print} /# <<< betterkill <<</{skip=0}' \
            "$_bk_rc.bak-betterkill-uninstall" > "$_bk_rc" || return 1
        printf 'betterkill: removed rc block from %s (backup: %s.bak-betterkill-uninstall)\n' \
            "$_bk_rc" "$_bk_rc" >&2
    done
    # 2. restore kill in THIS shell
    if [ "$_BETTERKILL_PREV" = "function" ]; then
        if [ -n "${ZSH_VERSION-}" ]; then
            functions[kill]="${functions[__betterkill_prev_kill]}"
        elif [ -n "${BASH_VERSION-}" ]; then
            eval "kill() $(declare -f __betterkill_prev_kill | sed '1d')"
        fi
        printf 'betterkill: kill restored to your previous function.\n' >&2
    else
        unset -f kill 2>/dev/null
        printf 'betterkill: kill restored to the shell builtin.\n' >&2
    fi
    return 0
}

# --- takeover -------------------------------------------------------------------
__betterkill_detect
if [ -n "${ZSH_VERSION-}${BASH_VERSION-}" ] && [ "${BETTERKILL_TAKEOVER-1}" != 0 ]; then
    kill() { __betterkill_run "$@"; }
fi

# optional: load TAB completions if they shipped alongside this file (silent
# no-op when absent or when zsh's compinit hasn't run yet — see completions/)
# shellcheck disable=SC1091  # runtime-relative optional sources
if [ -n "${ZSH_VERSION-}" ]; then
    # eval: zsh-only nested expansion must not reach a POSIX parser
    eval '_bk_d="${${(%):-%x}:A:h}"' 2>/dev/null
    [ -n "${_bk_d-}" ] && [ -r "$_bk_d/completions/betterkill.zsh" ] && . "$_bk_d/completions/betterkill.zsh" 2>/dev/null
elif [ -n "${BASH_VERSION-}" ]; then
    # shellcheck disable=SC3028  # BASH_SOURCE: guarded bash-only branch
    _bk_d="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
    [ -n "${_bk_d-}" ] && [ -r "$_bk_d/completions/betterkill.bash" ] && . "$_bk_d/completions/betterkill.bash" 2>/dev/null
fi
unset _bk_d 2>/dev/null
