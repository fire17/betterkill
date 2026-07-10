# betterkill

**A better `kill` — pids, `%jobs`, pgids and signals exactly as always, plus `:ports` and process names. One file of pure shell, zero dependencies, safe takeover, one-command uninstall.**

You know the pid? `kill` it. You only know the port or the name? Why should you have to go find the pid first.

```console
$ kill 8631                 # a real pid → normal kill, silent, TERM
$ kill -9 %1                # jobs, pgids, -SIG, -s SIG, -l: all intact

$ kill :3000                # whatever is LISTENING on port 3000
⚡ killed 71944 on port 3000 (TERM)

$ kill 3000                 # no pid 3000? falls back to port 3000
⚡ killed 71944 on port 3000 (TERM)

$ kill node                 # by name — shows matches, confirms multi-kills
  71801 node server.js
  71954 node worker.js
betterkill: send TERM to all 2 processes matching node? [y/N]
```

## What it does

- **Normal `kill` first.** Real pids, `%job` specs, `-1234` process groups, every `-SIG` / `-s SIG` form, `kill -l` — all delegate to your shell's builtin `kill` (which has job-control powers `/bin/kill` doesn't). Plain pid kills stay silent on success, exactly like stock.
- **`kill :3000` — kill by port.** Finds the listeners with `lsof`, signals them (TERM by default — `kill -9 :3000` to insist), verifies, and tells you what died.
- **`kill 3000` — bare numbers do the right thing.** A live pid wins (that's what `kill` has always meant); if no such pid exists, it's treated as a port. If a pid *and* listeners both exist, the pid is killed and you're told about `kill :3000`.
- **`kill node` — kill by name.** `pgrep -f` match, shows exactly what's about to die, and interactive shells confirm before a multi-kill. Your own shell is always excluded.
- **TERM by default, everywhere.** Unlike most port-killer snippets, nothing is `-9`'d unless you say so — processes get their chance to clean up.
- **Safe takeover, easy exit.** If you already had a custom `kill` function, it's captured at load; `betterkill uninstall` removes the rc block (with a backup) and restores your previous `kill` — in the current shell too. `BETTERKILL_TAKEOVER=0` sources the tool without touching `kill` at all (use the `betterkill` command instead).

## Install

**curl** (inspect [install.sh](install.sh) first if you like — it only appends a marked block to your shell rc, after backing it up)

```sh
git clone https://github.com/fire17/betterkill && sh betterkill/install.sh
```

**Manual** — add to your `~/.zshrc` / `~/.bashrc`:

```sh
source /path/to/betterkill.sh
```

Then open a new shell and run `betterkill status`.

## Uninstall

```sh
betterkill uninstall
```

Removes the marked rc block (backing the rc up first) and restores whatever `kill` was before — your previous custom function if you had one, otherwise the shell builtin. Effective immediately in the current shell, permanent for new ones.

## Commands & options

```
kill <pid> | %job | -pgid    normal kill, unchanged (TERM default, silent)
kill [-SIG|-s SIG] <target>  signals work for every target kind
kill :3000                   kill listeners on port 3000
kill 3000                    pid 3000 if alive, else port 3000
kill node                    by name (list + confirm on multi-match)
kill -l                      list signals

betterkill status            who owns kill, captured previous kill, deps
betterkill uninstall         restore previous kill + remove rc block
betterkill version           print version

BETTERKILL_TAKEOVER=0        source without wrapping `kill`
```

## The safety design

| Situation | Behavior |
|---|---|
| Bare number is a live pid | normal kill wins — `kill` never changes meaning under you |
| Bare number, no such pid | treated as a port (that's what you meant) |
| Pid alive *and* port listening | pid killed, hint printed for `kill :N` |
| Name matches several processes | listed + `[y/N]` confirm (interactive only) |
| Name/port kill in a script | no prompts; kills matches, honest exit codes |
| Your shell / parent | always excluded from port & name matches |
| Signal defaults | TERM everywhere — `-9` only when you ask |
| Previous custom `kill` | captured at load, restored by `betterkill uninstall` |

## Requirements

bash or zsh (the core loads under plain sh too, without the `kill` takeover). `lsof` for port kills, `pgrep` for name kills — both ship with macOS and every mainstream Linux.

## License

[MIT](LICENSE) © [fire17](https://github.com/fire17)
