# Changelog

## v0.2.0 — 2026-07-10

- Tab completion (zsh + bash) in `completions/` — live `:ports` with the
  listener named, process names, signals, subcommands; auto-loaded when sourced
  from a clone (zsh: post-compinit); graceful when lsof/pgrep absent.

- `betterkill ls <target>...` — **dry run**: resolves each target exactly like a kill
  would (pid / `%job` / `:port` / port ranges + lists / bare-number / 3-tier name) and
  prints a would-kill table, killing nothing. rc 0 if anything matched. `kill ls` is
  untouched — still name-kills a process called `ls`.
- `--sure` — TERM, poll ≤2s for survivors, then `KILL` them (`⚡ TERM → N alive → KILL
  → clean`). No-op after an already-lethal signal.
- `kill :3000-3010` port **ranges** (span capped at 1024) and `:3000,:8080` / `:3000,8080`
  comma-**lists**; one miss message for the whole set.
- `betterkill last` — repeat the most recent kill (same target + signal).
- `-E '<regex>'` — route the name path straight to full-command-line matching; same gate
  as fuzzy (interactive-only, always confirmed, refused in scripts).
- EPERM hint — a failed pid kill on another user's process suggests `sudo /bin/kill …`
  (never auto-sudo).
- Docker hint — a port kill landing on `docker-proxy` also prints the `docker stop
  <name>` you likely meant.
- `fzf` picker — a multi-match name kill uses `fzf --multi` to pick what dies when fzf is
  present and interactive; classic `[y/N]` otherwise.
- Order-insensitive leading flags (`-s SIG` / `-SIG` / `--sure` / `-E` / `--`); unknown
  `--flag` → clear error, rc 64.
- **zsh multi-pid fix:** zsh does not word-split unquoted `$var`, so every
  space-separated pid-list expansion (`kill $pids`, survivor polls, match counts) was
  broken under zsh the moment a port/name resolved to ≥2 pids — killing nothing and
  mis-counting the confirm prompt as 1. All pid-list ops now route through newline-split
  `while read` helpers (`__betterkill_count` / `_survivors` / `_ksend`), correct under
  sh, dash, bash and zsh. (Pre-existing since v0.1.0; single-pid paths hid it.)
- Tests: 26 assertions × bash + zsh (up from 14), now including dash **and** sh POSIX
  smokes and two multi-pid regression tests (both fail pre-fix under zsh). Victims use
  perl-with-rewritten-`$0` (copied binaries are SIGKILLed by macOS codesigning, which
  made the old copy-based name test pass vacuously on macOS).

## v0.1.1 — 2026-07-10

- Beautiful `betterkill help`: colorized, sectioned (USAGE / COMMANDS / ENV /
  EXAMPLE + safety line), tty-only colors honoring NO_COLOR; plain in scripts.


## v0.1.0 — 2026-07-10

Initial release.

- `kill` takeover: normal kill semantics fully preserved (pids silent-TERM, `%jobs`,
  `-pgid` groups, `-SIG`/`-s SIG`, `-l`) via the shell builtin
- `kill :PORT` — kill listeners by port (lsof), TERM default, verified + reported
- `kill PORT` — bare number: live pid wins, else port fallback; collision hint
- `kill NAME` — pgrep -f match, shows targets, `[y/N]` confirm on interactive multi-kill
- Safe takeover: previous custom `kill` function captured at load;
  `betterkill uninstall` removes the marked rc block (with backup) and restores it live
- `betterkill status` / `version` / `help`; `BETTERKILL_TAKEOVER=0` opt-out
- Tests: 12 assertions × bash + zsh, dash smoke; shellcheck-clean
- Born from fire17's kill-by-port zsh function (preserved verbatim in `origins/`)
