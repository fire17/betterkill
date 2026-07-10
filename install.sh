#!/bin/sh
# shellcheck disable=SC2016  # literal backtick hint in the rc comment
# betterkill installer — appends ONE marked block to your shell rc (backing the
# rc up first). Uninstall any time with `betterkill uninstall`.
# Usage:  sh install.sh   (from a clone)
set -e

here="$(cd "$(dirname "$0")" && pwd)"
sh_file="$here/betterkill.sh"
[ -f "$sh_file" ] || { echo "install.sh: betterkill.sh not found next to me" >&2; exit 1; }

case "${SHELL##*/}" in
    zsh)  rc="$HOME/.zshrc" ;;
    bash) rc="$HOME/.bashrc"; [ -f "$rc" ] || rc="$HOME/.bash_profile" ;;
    *)    rc="$HOME/.profile" ;;
esac

if [ -f "$rc" ] && grep -q '# >>> betterkill >>>' "$rc"; then
    echo "betterkill: already installed in $rc — nothing to do."
    exit 0
fi

[ -f "$rc" ] && cp -- "$rc" "$rc.bak-betterkill-install"
{
    printf '\n# >>> betterkill >>>\n'
    printf '# a better kill: pids, %%jobs, :ports, names — `betterkill uninstall` to remove\n'
    printf 'source "%s"\n' "$sh_file"
    printf '# <<< betterkill <<<\n'
} >> "$rc"

echo "betterkill: installed into $rc (backup: $rc.bak-betterkill-install)"
echo "open a new shell, then try:  kill :3000   |   kill node   |   betterkill status"
