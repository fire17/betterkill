<div align="center">
<img src="assets/banner.svg" width="100%" alt="betterkill — a better kill: pids, %jobs, :ports, and names">

[![ci](https://github.com/fire17/betterkill/actions/workflows/ci.yml/badge.svg)](https://github.com/fire17/betterkill/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/fire17/betterkill?color=e8b84a)](https://github.com/fire17/betterkill/releases)
[![tests](https://img.shields.io/badge/tests-26×2%20%2B%20smoke%20green-2ea44f)](tests/suite.sh)
[![default](https://img.shields.io/badge/default-TERM%2C%20never%20--9-5fb3e8)](#the-safety-design)
[![deps](https://img.shields.io/badge/deps-zero%20%28lsof%20·%20pgrep%29-9bd1f5)](#requirements)
[![license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![stars](https://img.shields.io/github/stars/fire17/betterkill?style=social)](https://github.com/fire17/betterkill/stargazers)

<i>Everything <code>kill</code> already does, untouched — plus the two things you actually reach for.</i>

**[⚡ Quickstart](#install)** · **[🎯 What it does](#what-it-does)** · **[🛟 Safety design](#the-safety-design)** · **[🔪 The bystander story](#the-bug-that-designed-this-tool)** · **[↩️ Uninstall](#uninstall)**

<img src="assets/demo-teaser.gif" width="720" alt="betterkill demo — kill :3000 kills whatever is listening on port 3000">

<sub>▶ <a href="assets/demo.mp4">watch the full 82-second demo</a></sub>
</div>

---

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
betterkill: send TERM to 2 process(es) matching node? [y/N]

$ betterkill ls :3000 node  # DRY RUN — what would die? kill nothing
  PID     COMMAND                       RULE
  71944   node server.js                :3000
  71954   node worker.js                name

$ kill --sure :3000         # TERM, then KILL only what's still alive after 2s
⚡ TERM → 1 alive → KILL → clean
```

## The bug that designed this tool

Every dotfiles repo has a kill-by-port function. During live testing, the naive version of this one — a plain `pgrep -f` name match — **TERM'd an innocent shell whose command line merely *contained* the search string.** Watched it happen, on this machine, to the test harness itself.

That one observed kill shaped every rule here:

- **Exact process name matches first** (`pgrep -x`), then name substring — full-command-line fuzzy matching is the *last* resort.
- **Fuzzy matching never runs in scripts** — interactive shells only, and it *always* shows the matches and asks `[y/N]`.
- **Your shell's ancestor chain is never a target** — the wrapper walks its own ppid chain and filters it out of every port and name match.
- **TERM by default, everywhere** — the original function `-9`'d everything it touched; nothing here gets `KILL` unless you type it.
- The original function is preserved **verbatim** in [`origins/kill-original.zsh`](origins/kill-original.zsh) — this repo is its post-mortem and its upgrade.

> [!IMPORTANT]
> `betterkill` never changes what `kill` means: a live pid always wins, silently, exactly like stock. The magic only fires where stock `kill` would have failed anyway.

## How a target resolves

```mermaid
flowchart LR
    A["kill -SIG target"] --> B{"what is it?"}
    B -->|"%job / -pgid"| C["shell builtin kill<br/><i>powers /bin/kill lacks</i>"]
    B -->|":3000"| D["lsof listeners<br/><i>TERM, verified, reported</i>"]
    B -->|"bare number"| E{"live pid?"}
    E -->|"yes"| F["normal kill — silent<br/><i>hint if port also listens</i>"]
    E -->|"no"| D
    B -->|"name"| G["pgrep -x → substring<br/>→ fuzzy (interactive + y/N)"]
    style A fill:#1a1030,stroke:#e8b84a,color:#f5d67b
    style D fill:#101a2e,stroke:#5fb3e8,color:#9bd1f5
    style F fill:#101a2e,stroke:#2ea44f,color:#7ee2a8
    style G fill:#1a1030,stroke:#e8b84a,color:#f5d67b
```

## What it does

- **Normal `kill` first.** Real pids, `%job` specs, `-1234` process groups, every `-SIG` / `-s SIG` form, `kill -l` — all delegate to your shell's builtin `kill` (which has job-control powers `/bin/kill` doesn't). Plain pid kills stay silent on success, exactly like stock.
- **`kill :3000` — kill by port.** Finds the listeners with `lsof`, signals them (TERM by default — `kill -9 :3000` to insist), verifies, and tells you what died.
- **`kill 3000` — bare numbers do the right thing.** A live pid wins (that's what `kill` has always meant); if no such pid exists, it's treated as a port. If a pid *and* listeners both exist, the pid is killed and you're told about `kill :3000`.
- **`kill node` — kill by name.** Exact-name match first, shows exactly what's about to die, and interactive shells confirm before a multi-kill. Your own shell is always excluded.
- **TERM by default, everywhere.** Unlike most port-killer snippets, nothing is `-9`'d unless you say so — processes get their chance to clean up. `--sure` escalates for you: TERM first, then `KILL` only the stragglers still alive after 2s.
- **Look before you leap.** `betterkill ls <target>...` resolves every target *exactly* like a real kill would — pids, ports, ranges, names, the whole 3-tier name match — and prints a would-kill table without touching a thing. `betterkill last` re-runs your previous kill.
- **Safe takeover, easy exit.** If you already had a custom `kill` function, it's captured at load; `betterkill uninstall` removes the rc block (with a backup) and restores your previous `kill` — in the current shell too. `BETTERKILL_TAKEOVER=0` sources the tool without touching `kill` at all (use the `betterkill` command instead).

## Install

**curl-less one-liner** (inspect [install.sh](install.sh) first if you like — it only appends a marked block to your shell rc, after backing it up)

```sh
git clone https://github.com/fire17/betterkill && sh betterkill/install.sh
```

**Homebrew**

```sh
brew install fire17/tap/betterkill
# then add to your rc:  source "$(brew --prefix betterkill)/share/betterkill/betterkill.sh"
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

| Command | What happens |
|---|---|
| `kill <pid>` / `%job` / `-pgid` | normal kill, unchanged (TERM default, silent) |
| `kill [-SIG\|-s SIG] <target>` | signals work for every target kind |
| `kill :3000` | kill listeners on port 3000 |
| `kill :3000-3010` / `:3000,:8080` | port ranges (span ≤ 1024) and comma-lists |
| `kill 3000` | pid 3000 if alive, else port 3000 |
| `kill node` | by name (list + confirm on multi-match) |
| `kill --sure <target>` | TERM, then KILL whatever is still alive after 2s |
| `kill -E '<regex>'` | match by full command line (interactive, confirmed) |
| `kill -l` | list signals |
| `betterkill ls <target>...` | dry run — show what a kill *would* hit, kill nothing |
| `betterkill last` | repeat the most recent kill (same target + signal) |
| `betterkill status` | who owns kill, captured previous kill, deps |
| `betterkill uninstall` | restore previous kill + remove rc block |
| `BETTERKILL_TAKEOVER=0` | source without wrapping `kill` |

Multi-match name kills use [`fzf`](https://github.com/junegunn/fzf) for pick-what-dies
selection when it's installed and you're interactive; otherwise the classic `[y/N]`
confirm. A port kill that lands on Docker's proxy also prints the `docker stop <name>`
you probably meant.

## The safety design

| Situation | Behavior |
|---|---|
| Bare number is a live pid | normal kill wins — `kill` never changes meaning under you |
| Bare number, no such pid | treated as a port (that's what you meant) |
| Pid alive *and* port listening | pid killed, hint printed for `kill :N` |
| Name matches several processes | listed + `[y/N]` confirm (interactive only) |
| Name only matches by full cmdline | interactive-only + always confirmed (the bystander rule) |
| `-E '<regex>'` cmdline match | same as above — interactive-only, always confirmed, refused in scripts |
| Name/port kill in a script | no prompts; exact matches only, honest exit codes |
| `betterkill ls <target>` | resolves like a kill but touches nothing (dry run) |
| `--sure` escalation | still TERM-first; `KILL` only reaches what ignored TERM for 2s |
| Your shell / its ancestors | always excluded from every port, range & name match |
| Signal defaults | TERM everywhere — `-9` only when you ask |
| Previous custom `kill` | captured at load, restored by `betterkill uninstall` |

## How it's verified

Every push runs the suite under **bash and zsh** (26 assertions each, observed green) plus dash and sh POSIX smoke tests, and shellcheck — on ubuntu and macos ([CI](https://github.com/fire17/betterkill/actions/workflows/ci.yml)). The release was gate-checked by installing from the published tap (`brew install fire17/tap/betterkill && brew test`) — not by trusting the working tree. The bystander-kill defect above was caught by exactly this kind of live verification, which is why the README brags about the process instead of hiding it.

## Tab completion

Optional zsh/bash completions live in [`completions/`](completions/) — TAB after
`kill`/`betterkill` offers live `:ports` (with the listening process named),
process names, `%jobs`, and signal flags. Auto-loaded when sourced from a clone
(zsh: after `compinit`); betterkill works fine without them; see
[completions/README.md](completions/README.md).

## Requirements

bash or zsh (the core loads under plain sh too, without the `kill` takeover). `lsof` for port kills, `pgrep` for name kills — both ship with macOS and every mainstream Linux.

## Siblings

- [**bettercd**](https://github.com/fire17/bettercd) — a better `cd`: zoxide-aware, auto-mkdir, with `undo-cd`. Same philosophy: compose, never clobber; undo everything; scripts never get surprises.

---

<div align="center">

**If a tool ever killed the wrong thing on you, you know why this one asks first.**
Star it so the next dotfiles-snippet copier finds the safe version. ⚡

[![Star History Chart](https://api.star-history.com/svg?repos=fire17/betterkill&type=Date)](https://star-history.com/#fire17/betterkill&Date)

[MIT](LICENSE) © [fire17](https://github.com/fire17)

<sub><i>born from one rc function and one innocent bystander — the original is in origins/, preserved verbatim</i></sub>
</div>
