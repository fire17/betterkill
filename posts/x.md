# X thread draft — betterkill

**1/**
kill 3000 — pid or port?

Your rc's kill-by-port function answers "port, always" and silently breaks real kill.
betterkill answers properly: a live pid wins, otherwise it's the port.

⚡ https://github.com/fire17/betterkill

**2/**
One file of shell. Normal kill untouched: pids silent-TERM, %jobs, -pgid, -s SIG,
kill -l — all via the shell builtin.

Plus:
kill :3000   → what's listening on the port
kill node    → by name, shows matches, confirms

**3/**
Safety came from a live bug: the naive pgrep -f name-kill TERM'd an innocent shell
whose argv merely CONTAINED the pattern. Now: exact name first, cmdline-fuzzy only
interactive + always [y/N], your shell's ancestor chain never killable.

**4/**
TERM by default everywhere — nothing gets -9 unless you ask. Takeover reversible in one
command: betterkill uninstall restores your previous kill (even a custom function —
it's captured at load).

install: git clone https://github.com/fire17/betterkill && sh betterkill/install.sh

HN: (link after posting)

---
*Posting notes: thread after HN post is live; cross-link both. Do NOT post without
fire17's explicit go.*
