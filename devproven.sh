#!/bin/sh
# devproven - runs the other two scripts for you, so you do not have to.
#   Usage:  sh devproven.sh                                  (asks what it needs)
#           sh devproven.sh --repo <path> --email <you@example.com>
#           sh devproven.sh --repo <path> --list             (just show addresses)
# Run it from ANYWHERE; it asks which repository to read, so you never have to cd.
#
# This script orchestrates and nothing else: every number in the output is
# produced by export.sh, which this file does not modify and cannot influence.
# Read that one too - it is the one that touches your history.
#
# It puts the result on your clipboard so you can paste it into a reply. It
# writes no file, opens no connection, and sends nothing anywhere.
set -eu

# The other two live beside this file, wherever you put it. Resolved absolutely,
# because the next thing this script does is change directory.
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
RECON="$HERE/recon.sh"
EXPORT="$HERE/export.sh"

# Everything that is not the document goes to stderr: that keeps `> file` and a
# copy-paste both clean, and it is why the prompts below are not in the output.
say() { echo "$1" >&2; }
fail() { for l in "$@"; do echo "$l" >&2; done; exit 3; }

[ -f "$RECON" ] && [ -f "$EXPORT" ] || fail \
  "devproven.sh: recon.sh and export.sh must sit in the same folder as this script." \
  "  Looked in: $HERE" \
  "  Put all three files together, then run this one again."

REPO=''; EMAIL=''; LIST=0; CLIP=1
while [ $# -gt 0 ]; do
  case $1 in
    --repo)  [ $# -ge 2 ] || fail "devproven.sh: --repo needs a path."; REPO=$2; shift 2 ;;
    --email) [ $# -ge 2 ] || fail "devproven.sh: --email needs an address."; EMAIL=$2; shift 2 ;;
    --list)  LIST=1; shift ;;
    --no-clipboard) CLIP=0; shift ;;
    *) fail "devproven.sh: unknown option: $1" \
            "  Usage: sh devproven.sh [--repo <path>] [--email <you@example.com>] [--list]" ;;
  esac
done

# export.sh checks this too. Checking it HERE as well is not belt-and-braces: an
# unchecked value is spliced into a child command line, and a dash-prefixed one is
# eaten by the child's argument handling before its own grammar check can run. The
# only reason that was harmless is that export exposes exactly one parameter -
# a property of the callee, not a control in this file.
if [ -n "$EMAIL" ]; then
# ONE LINE, checked before the grammar: `grep -E` is LINE-ORIENTED and succeeds if
# ANY line matches, so `^...$` does not mean "the whole value". Measured: an
# address with a trailing newline passed this check and reached
# `git log -F --author="<you@example.com\n>"`, which matches EVERY commit -
# colleagues' hashes and dates on stdout, and an [emails] row claiming their work,
# at exit 0. wc -l counts newlines in the value itself, so leading, trailing and
# embedded are all caught. Tabs and spaces the grammar below already rejects.
  [ "$(printf '%s' "$EMAIL" | wc -l)" -eq 0 ] \
    || { echo "devproven.sh: an address may not contain a line break." >&2; exit 2; }
  printf '%s' "$EMAIL" | grep -qE '^[^[:space:],<>@]+@[^[:space:],<>@]+\.[^[:space:],<>@]+$' \
    && [ "${#EMAIL}" -le 254 ] \
    || { echo "devproven.sh: not a plain email address: $EMAIL" >&2
         echo "  Copy it exactly as --list shows it." >&2
         exit 2; }
fi

if [ -z "$REPO" ]; then
  say "Which repository should I read? Paste its folder, or press Enter for this one."
  printf '> ' >&2
  read -r REPO || REPO=''
  [ -n "$REPO" ] || REPO=$PWD
fi
# A path pasted from Windows Explorer arrives wrapped in quotes more often than not.
REPO=$(printf '%s' "$REPO" | sed 's/^"//; s/"$//')
# `--` and the -d test are both load-bearing: `cd` takes a leading-dash operand as
# an OPTION, so `cd -` switches to $OLDPWD and prints that directory to STDOUT -
# an absolute path above the document, in a script that promises to emit none.
# `-P`, `-L` and `--` fall through to $HOME instead, silently reporting on a
# repository nobody named.
[ -d "$REPO" ] || fail \
  "devproven.sh: no such folder: $REPO" \
  "  Paste the path to the repository you want to report on."
cd -- "$REPO" || fail "devproven.sh: could not enter: $REPO"

# recon already exits 3 with its own explanation for every unreadable repository -
# not a work tree, no commits, history that breaks mid-walk. Let that message
# stand instead of wrapping a second, vaguer one around it.
RECON_OUT=$(sh "$RECON") || exit $?

# Match the row SHAPE rather than counting header lines, so a wording change in
# recon's [local-only] preamble cannot silently turn a sentence into an address.
ADDRS=$(printf '%s\n' "$RECON_OUT" | sed -n '/^\[local-only\]/,$p' \
        | grep -E '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+[^[:space:]]+[[:space:]]*$' || true)
N=$(printf '%s' "$ADDRS" | grep -c '[^[:space:]]' || true)
# Guarded: printf on an empty ADDRS emits one blank line, which awk faithfully
# numbers into an option that does not exist.
menu() {
  [ "$N" -gt 0 ] || return 0
  say "Addresses in this repository's history. The ones that are not yours belong"
  say "to your colleagues; only the one you pick is ever sent."
  printf '%s\n' "$ADDRS" | awk '{ printf "  %d) %6s commits  %s\n", NR, $1, $3 }' >&2
}

# STDOUT IS THE DOCUMENT OR NOTHING. --list first shipped writing to stdout, on the
# reasoning that its answer IS its output; what that meant in practice was a
# colleague's real employer address printed onto the stream this artifact defines
# as "the text you paste back". One rule is auditable; deciding it per line is not.
[ "$LIST" -eq 0 ] || { [ "$N" -gt 0 ] || fail "devproven.sh: recon found no commit addresses in $REPO."; menu; exit 0; }

if [ -z "$EMAIL" ]; then
  if [ "$N" -eq 0 ]; then
    fail "devproven.sh: recon found no commit addresses in $REPO."
  elif [ "$N" -eq 1 ]; then
    EMAIL=$(printf '%s\n' "$ADDRS" | awk 'NR==1{print $3}')
    # Announced, never silent: one address is not a question worth asking, but it
    # is still a choice made on your behalf.
    say "Only one address in this repository, so I am using it: $EMAIL"
  else
    say "Which address is yours?"
    menu
    printf '> ' >&2
    read -r PICK || PICK=''
    EMAIL=$(printf '%s\n' "$ADDRS" | awk -v k="$PICK" 'NR==k{print $3}')
    [ -n "$EMAIL" ] || fail "devproven.sh: '$PICK' is not one of the numbers above."
  fi
fi

# export exits 2 for an address it will not accept. Passing that code through
# unchanged matters: a wrapper that renames failures is worse than no wrapper.
DOC=$(sh "$EXPORT" "$EMAIL") || exit $?

# The document first, byte for byte what export.sh produced: command substitution
# strips trailing newlines and export ends with exactly one, so this restores it.
printf '%s\n' "$DOC"

# Copy AFTER printing, never before: if the print is interrupted, the clipboard
# must not be holding text nobody has seen while the reassuring line never appears.
COPIED=0
if [ "$CLIP" -eq 1 ]; then
  # First tool that exists wins. None is a network client; each hands the text to
  # the local window system. clip.exe is listed because on Git Bash and WSL - the
  # likeliest home for a Windows recipient running the .sh - it is the only one of
  # these that is actually present.
  if command -v pbcopy >/dev/null 2>&1; then
    if printf '%s\n' "$DOC" | pbcopy; then COPIED=1; fi
  elif command -v wl-copy >/dev/null 2>&1; then
    if printf '%s\n' "$DOC" | wl-copy; then COPIED=1; fi
  elif command -v xclip >/dev/null 2>&1; then
    if printf '%s\n' "$DOC" | xclip -selection clipboard; then COPIED=1; fi
  elif command -v xsel >/dev/null 2>&1; then
    if printf '%s\n' "$DOC" | xsel --clipboard --input; then COPIED=1; fi
  elif command -v clip.exe >/dev/null 2>&1; then
    if printf '%s\n' "$DOC" | clip.exe; then COPIED=1; fi
  fi
fi

# Three states, said out loud. Silence would be the worst of them: you would press
# Ctrl+V and paste whatever happened to be on the clipboard before.
if [ "$CLIP" -eq 0 ]; then
  say "Clipboard skipped (--no-clipboard). The document is above."
elif [ "$COPIED" -eq 1 ]; then
  say "Copied to your clipboard - paste it into your reply. Read it through first."
else
  say "No clipboard tool found (pbcopy, wl-copy, xclip, xsel, clip.exe): nothing copied."
  say "The document is above; select it, or re-run adding: > devproven-export.txt"
fi
