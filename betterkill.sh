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

BETTERKILL_VERSION="0.1.1"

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
    # shellcheck disable=SC2086  # word-splitting pids is the point
    command kill "-$_bk_sig" $_bk_pids 2>/dev/null
    command sleep 0.2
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

__betterkill_name() { # $1 = name pattern
    if ! command -v pgrep >/dev/null 2>&1; then
        printf 'betterkill: pgrep not found — cannot resolve names\n' >&2
        return 127
    fi
    # exact process name → name substring → (interactive only) full cmdline.
    # cmdline matching hits innocent bystanders whose argv merely CONTAINS the
    # string, so it always confirms and never runs in scripts.
    _bk_fuzzy=""
    _bk_pids="$(command pgrep -x -- "$1" 2>/dev/null | __betterkill_filter_safe)"
    [ -n "$_bk_pids" ] || _bk_pids="$(command pgrep -- "$1" 2>/dev/null | __betterkill_filter_safe)"
    if [ -z "$_bk_pids" ] && __betterkill_interactive; then
        _bk_pids="$(command pgrep -f -- "$1" 2>/dev/null | __betterkill_filter_safe)"
        [ -n "$_bk_pids" ] && _bk_fuzzy=1
    fi
    if [ -z "$_bk_pids" ]; then
        printf 'betterkill: no process matching %s\n' "$1" >&2
        return 1
    fi
    _bk_n=0
    for _bk_p in $_bk_pids; do _bk_n=$((_bk_n + 1)); done
    # show what's about to die
    command ps -o pid=,command= -p "$(printf '%s' "$_bk_pids" | tr ' ' ',')" 2>/dev/null \
        | cut -c1-100 | sed 's/^/  /' >&2
    if __betterkill_interactive && { [ "$_bk_n" -gt 1 ] || [ -n "$_bk_fuzzy" ]; }; then
        [ -n "$_bk_fuzzy" ] && printf "${_bk_D}betterkill: matched by full command line, not process name${_bk_R}\n" >&2
        printf "betterkill: send %s to ${_bk_Y}%s${_bk_R} process(es) matching ${_bk_C}%s${_bk_R}? [y/N] " \
            "$_bk_sig" "$_bk_n" "$1" >&2
        read -r _bk_ans
        case "$_bk_ans" in y|Y|yes|YES) ;; *) printf 'betterkill: aborted.\n' >&2; return 1 ;; esac
    fi
    # shellcheck disable=SC2086
    command kill "-$_bk_sig" $_bk_pids 2>/dev/null
    printf "${_bk_G}⚡${_bk_R} sent %s to %s process(es) matching ${_bk_C}%s${_bk_R}\n" \
        "$_bk_sig" "$_bk_n" "$1" >&2
    return 0
}

__betterkill_one() { # $1 = one target; $_bk_sig already set
    case "$1" in
        '')  return 64 ;;
        %*)  __betterkill_kill "-$_bk_sig" "$1" ;;         # job spec
        -*)  __betterkill_kill "-$_bk_sig" -- "$1" ;;      # process group
        :*)  __betterkill_port "${1#:}" ;;
        *[!0-9]*) __betterkill_name "$1" ;;
        *)
            # bare number: a real pid wins (normal kill first), else port
            if command ps -p "$1" >/dev/null 2>&1; then
                __betterkill_kill "-$_bk_sig" "$1" || return 1
                if command -v lsof >/dev/null 2>&1 \
                    && [ -n "$(command lsof -ti:"$1" 2>/dev/null)" ]; then
                    printf "${_bk_D}betterkill: that was pid %s; port %s also has listeners — use${_bk_R} kill :%s ${_bk_D}for those${_bk_R}\n" \
                        "$1" "$1" "$1" >&2
                fi
                return 0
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
        '') printf 'usage: kill [-SIG|-s SIG] pid|%%job|:port|port|name ...\n' >&2
            return 64 ;;
    esac
    _bk_sig="TERM"
    case "$1" in
        -s|-n)
            [ -n "${2-}" ] || { printf 'betterkill: %s needs a signal\n' "$1" >&2; return 64; }
            _bk_sig="$2"; shift 2 ;;
        --) shift ;;
        -[0-9]*|-[A-Za-z]*)
            _bk_sig="${1#-}"; _bk_sig="${_bk_sig#SIG}"; shift ;;
    esac
    [ "${1-}" = "--" ] && shift
    [ "$#" -gt 0 ] || { printf 'betterkill: no target given\n' >&2; return 64; }
    _bk_rc=0
    for _bk_t in "$@"; do
        __betterkill_one "$_bk_t" || _bk_rc=1
    done
    return $_bk_rc
}

# --- the betterkill command -----------------------------------------------------
betterkill() {
    case "${1-}" in
        status)    __betterkill_status; return $? ;;
        uninstall) __betterkill_uninstall; return $? ;;
        version|--version|-v) printf 'betterkill %s\n' "$BETTERKILL_VERSION"; return 0 ;;
        help|--help|-h|'')    __betterkill_help; return 0 ;;
        *) __betterkill_run "$@" ;;
    esac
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
    printf "    ${_bh_C}%-22s${_bh_R} ${_bh_D}%s${_bh_R}\n" \
        "kill <pid>"       "normal kill (TERM), silent on success — as always" \
        "kill %1 / -1234"  "job specs / process groups (shell builtin powers)" \
        "kill -9 <target>" "any -SIG / -s SIG works for every target kind" \
        "kill :3000"       "kill what's LISTENING on port 3000" \
        "kill 3000"        "pid 3000 if it exists, else port 3000" \
        "kill node"        "by name (lists matches; asks before multi-kill)" \
        "kill -l"          "list signals"
    printf "\n  ${_bh_S}COMMANDS${_bh_R}\n"
    printf "    ${_bh_C}%-22s${_bh_R} ${_bh_D}%s${_bh_R}\n" \
        "betterkill status"    "who owns kill, captured previous kill, deps" \
        "betterkill uninstall" "restore previous kill + remove rc block" \
        "betterkill version"   "print version"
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
