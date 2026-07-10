# INTEGRATION — for the main lane

This lane only **created** `completions/`. Main owns `install.sh`, the top-level
`README.md`, and (optionally) `betterkill.sh`. Below are the exact snippets I
propose; **main applies them — the completions lane does not touch those files.**

Files delivered (new, self-contained):

```
completions/betterkill.zsh    # #compdef kill betterkill  → compdef _betterkill_complete
completions/betterkill.bash   # complete -F _betterkill_complete kill betterkill
completions/README.md         # user-facing install + what-you-get
completions/INTEGRATION.md     # this file
```

---

## 1. `betterkill.sh` — optional auto-source (recommended)

Drop this near the **end** of `betterkill.sh` (after the takeover block). It
self-locates the `completions/` dir next to the sourced file and loads the
matching completion, eval-guarded and silent on any failure. Safe no-op when the
dir isn't shipped alongside (e.g. single-file installs).

```sh
# optional: load TAB completions if they shipped alongside this file (silent)
if [ -n "${ZSH_VERSION-}" ]; then
    _bk_d="${${(%):-%x}:A:h}"; [ -r "$_bk_d/completions/betterkill.zsh" ] && . "$_bk_d/completions/betterkill.zsh" 2>/dev/null
elif [ -n "${BASH_VERSION-}" ]; then
    _bk_d="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"; [ -r "$_bk_d/completions/betterkill.bash" ] && . "$_bk_d/completions/betterkill.bash" 2>/dev/null
fi
unset _bk_d 2>/dev/null
```

**zsh ordering caveat (important):** the zsh completion only *registers* if
`compinit` has already run when `betterkill.sh` is sourced (it's guarded by
`(( $+functions[compdef] ))`, so it's a harmless no-op otherwise). Most rc files
run `compinit` before the betterkill block, so this usually just works — but if a
user sources betterkill very early, zsh completion silently won't register and
they should use the manual/fpath route in `completions/README.md`. The **bash**
side has no such ordering constraint (`complete -F` takes effect immediately).

---

## 2. `install.sh` — ship the dir + wire it up

If `install.sh` copies betterkill into an install location, copy `completions/`
too, then let the auto-source in §1 handle loading (nothing else needed). If you
prefer install.sh to inject explicit source lines into the rc block instead of
relying on §1, add — **inside** the existing `# >>> betterkill >>>` marker block
so `betterkill uninstall` removes it cleanly:

```sh
# zsh rc block (after the line that sources betterkill.sh):
[ -n "${ZSH_VERSION-}" ] && [ -r "$BETTERKILL_DIR/completions/betterkill.zsh" ] && \
    source "$BETTERKILL_DIR/completions/betterkill.zsh"

# bash rc block:
[ -n "${BASH_VERSION-}" ] && [ -r "$BETTERKILL_DIR/completions/betterkill.bash" ] && \
    source "$BETTERKILL_DIR/completions/betterkill.bash"
```

(Substitute whatever variable install.sh already uses for the install path.)

---

## 3. Top-level `README.md` — a short section

```markdown
## Tab completion

Optional zsh/bash completions live in [`completions/`](completions/) — TAB after
`kill`/`betterkill` offers live `:ports` (with the listening process named),
process names, `%jobs`, and signal flags. betterkill works fine without them; see
[completions/README.md](completions/README.md) to enable.
```

---

## Verification already done (see the lane report)

- `zsh -n` / `bash -n` clean; sourced clean under `zsh -f` and `/bin/bash` **3.2.57**.
- Real TAB in a throwaway tmux: `kill :456`→`kill :45677`; `kill :`→port menu with
  each listener named; `kill Pyth`→`kill Python`.
- bash COMP harness on bash 3.2: `:PORT` and bare-port paths, names, signal flags,
  `-s` signal names, and `betterkill` subcommands all produce correct `COMPREPLY`.
- Tools-missing (`PATH=/nonexistent`): no errors, empty completions, rc 0.
