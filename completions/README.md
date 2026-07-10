# betterkill — shell completions

TAB completion for the `kill` wrapper **and** the `betterkill` command, in both
**zsh** and **bash**. Completely optional: betterkill works exactly the same
without them — these just make targets discoverable at the prompt.

## What you get

Press TAB after `kill` (or `betterkill`) and betterkill offers, live:

- **`:PORT`** — every port with a **listener**, each labelled by the process that
  owns it (from a single `lsof -iTCP -sTCP:LISTEN` call).
- **process names** and **pids** — from `ps`, basename'd and deduped.
- **`%job`** specs — your shell's current jobs (zsh).
- at the flag position: **signals** — `-1 -9 -15 -TERM -KILL -HUP -INT -USR1
  -USR2`, plus `-s`/`-n` (and a signal-name list after them), `--sure`, `-E`, `-l`.
- for **`betterkill <TAB>`** (first word): the subcommands
  `status uninstall version help ls last`.

### Example

```console
$ kill :          # TAB
:3000   node      :5173   node      :8080   Python    :45677  Python   …

$ kill :456       # TAB  →  completes to
$ kill :45677

$ kill Pyth       # TAB  →  completes to
$ kill Python
```

Fast by design: the `lsof`/`ps` calls run **only when you press TAB**, one call
each — no background daemon, no shell-startup cost. If `lsof`/`ps`/`pgrep`
aren't installed, the matching group is silently skipped (never an error).

## Install

### zsh

Source it after `compinit` (e.g. at the end of `~/.zshrc`):

```zsh
autoload -Uz compinit && compinit
source /path/to/betterkill/completions/betterkill.zsh
```

Or, the fpath route — copy the file as `_betterkill` into any directory on your
`$fpath` (its `#compdef kill betterkill` header wires it up automatically):

```zsh
cp completions/betterkill.zsh ~/.zsh/completions/_betterkill
# ensure that dir is on fpath *before* compinit:
fpath=(~/.zsh/completions $fpath)
autoload -Uz compinit && compinit
```

### bash

Source it from `~/.bashrc` (bash 3.2+, macOS default bash included):

```bash
source /path/to/betterkill/completions/betterkill.bash
```

(For system-wide install you can also drop it in
`/usr/local/etc/bash_completion.d/` or `/etc/bash_completion.d/`.)

## Note

betterkill needs none of this to work — completions are pure convenience. They
add nothing to your shell's startup time and touch `lsof`/`ps` only on TAB.
