#compdef kill betterkill
# betterkill — zsh completion for the `kill` wrapper and `betterkill`.
#
# Install (pick one):
#   • source it after compinit:   source /path/to/completions/betterkill.zsh
#   • or drop this file into a dir on your $fpath as `_betterkill` and compinit
#     will autoload it (the `#compdef` line above wires it to kill+betterkill).
#
# It offers, at the TARGET position: live :ports (lsof listeners), process
# names + pids (ps), and %job specs. At the FLAG position: signals and flags.
# For `betterkill`'s first word it also offers the subcommands.
#
# FAST by design: lsof/ps run only when you actually press TAB (inherent to
# compsys), one call each, no caching daemon, no startup cost. Degrades to
# silence when lsof/pgrep/ps are missing.

# --- target helpers -----------------------------------------------------------

_betterkill_ports() {
    (( $+commands[lsof] )) || return 1
    local -a lines
    lines=( "${(@f)$(command lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null)}" )
    (( ${#lines} )) || return 1
    local -A pmap                       # port -> listener command (first wins)
    local ln cmd name port
    for ln in $lines; do
        cmd=${ln%% *}
        [[ -z $cmd || $cmd == COMMAND ]] && continue
        name=${ln% (*)}                 # strip trailing " (LISTEN)" state
        name=${name##* }                # last field, e.g. *:3000 / [::1]:8080
        port=${name##*:}
        [[ $port == <-> ]] || continue  # digits only
        [[ -n ${pmap[$port]} ]] || pmap[$port]=$cmd
    done
    (( ${#pmap} )) || return 1
    local -a vals disp
    local p
    for p in ${(kon)pmap}; do           # keys, numeric-sorted
        vals+=( ":$p" )
        disp+=( "${(r:8:):-:$p}  ${pmap[$p]}" )
    done
    compadd -Q -d disp -a vals
}

_betterkill_names() {
    (( $+commands[ps] )) || return 1
    local -a names
    names=( "${(@f)$(command ps -axo comm= 2>/dev/null)}" )
    names=( ${names##*/} )              # basename each
    names=( ${(u)names} )               # dedupe
    names=( ${names:#} )                # drop empties
    (( ${#names} )) || return 1
    compadd -a names
}

_betterkill_pids() {
    (( $+commands[ps] )) || return 1
    local -a lines
    lines=( "${(@f)$(command ps -axo pid=,comm= 2>/dev/null)}" )
    (( ${#lines} )) || return 1
    local -a pids disp
    local ln pid comm
    for ln in $lines; do
        ln=${ln##[[:space:]]#}
        pid=${ln%% *}
        [[ $pid == <-> ]] || continue
        comm=${ln#* }
        pids+=( $pid )
        disp+=( "${(r:7:):-$pid}  ${comm##*/}" )
    done
    (( ${#pids} )) || return 1
    compadd -d disp -a pids
}

_betterkill_jobs() {
    local -a jobs
    local j
    for j in ${(k)jobstates}; do jobs+=( "%$j" ); done
    (( ${#jobs} )) || return 1
    compadd -a jobs
}

# --- the completer ------------------------------------------------------------

_betterkill_complete() {
    local cur prev
    cur=${words[CURRENT]}
    prev=${words[CURRENT-1]}

    # a signal NAME follows -s / -n
    if [[ $prev == (-s|-n) ]]; then
        local -a signames
        signames=( TERM KILL HUP INT QUIT STOP CONT USR1 USR2 )
        compadd -a signames
        return
    fi

    # flag / signal position
    if [[ $cur == -* ]]; then
        local -a sigs sigd
        sigs=( -1 -9 -15 -TERM -KILL -HUP -INT -USR1 -USR2 -s --sure -E -l )
        sigd=(
            '-1  HUP' '-9  KILL' '-15  TERM'
            '-TERM  terminate' '-KILL  force kill' '-HUP  hangup'
            '-INT  interrupt' '-USR1  user signal 1' '-USR2  user signal 2'
            '-s  signal by name (name follows)' '--sure  skip the confirm prompt'
            '-E  regex name-kill (ERE, confirmed)' '-l  list signals'
        )
        compadd -d sigd -a sigs
        return
    fi

    # `betterkill <TAB>` first word: subcommands, then fall through to targets
    if [[ $service == betterkill && $CURRENT -eq 2 ]]; then
        local -a subs
        subs=( status uninstall version help ls last )
        compadd -a subs
    fi

    _betterkill_ports
    _betterkill_names
    _betterkill_jobs
    _betterkill_pids
    return 0
}

# Register only when compinit has run (guarded so a plain `source` of this file
# in a shell without compsys does nothing harmful).
if (( $+functions[compdef] )); then
    compdef _betterkill_complete kill betterkill
fi
