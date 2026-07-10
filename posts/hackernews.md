# Show HN draft — betterkill

**Title:** Show HN: Betterkill – kill by pid, port, or name, without changing what kill means

**Body:**

Everyone has a kill-by-port function in their rc. Mine had a bug I didn't see for a
year: `kill <number>` ALWAYS meant a port — so plain `kill 3000` could never kill pid
3000, and `%job` specs quietly stopped working because everything routed through
/bin/kill.

betterkill is that function done properly, one file of POSIX-leaning shell:

- Normal kill first: pids (silent TERM, like stock), %jobs and -pgid groups (via the
  shell builtin, which /bin/kill can't do), every -SIG / -s SIG form, kill -l.
- `kill :3000` — kill what's LISTENING on port 3000 (lsof), TERM by default, verified.
- `kill 3000` — a live pid wins; no such pid → treated as the port.
- `kill node` — exact process name first; full-cmdline fuzzy matching only on
  interactive shells and always behind a listed-matches [y/N]. While testing this I
  watched the naive pgrep -f version TERM an innocent shell whose command line merely
  contained the search string — that's why fuzzy is gated.
- Your shell's ancestor chain is never a target. Takeover is reversible:
  `betterkill uninstall` restores whatever `kill` was before (including a previous
  custom function it captured at load).

Tests run under bash + zsh + dash smoke via plain sh, no framework. Would love critique
of the bare-number pid-vs-port resolution order — pid-first felt like the only
non-surprising answer, but I'm curious what others' muscle memory expects.

Repo: https://github.com/fire17/betterkill
X thread: (link after posting)

---
*Posting notes: post morning US time; first comment = the origins/ story (the original
rc function is preserved verbatim in the repo). Do NOT post without fire17's explicit go.*
