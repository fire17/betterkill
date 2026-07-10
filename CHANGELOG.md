# Changelog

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
