#!/bin/sh
# devproven recon - phase 1. Tells you what is in this repository, so you can
# pick which commit addresses are yours before running phase 2.
#   Usage:  sh recon.sh                 (run it INSIDE the repo you report on)
# It writes no file, opens no connection, and sends nothing anywhere.
# The address list is printed under [local-only]: that section is for you, the
# person at the keyboard. Our parser discards it and never forwards it, so
# other contributors' addresses cannot travel even if you paste the whole thing.
set -eu
AWK="${DEVPROVEN_AWK:-awk}"                    # test hook; plain `awk` for you
# Pinned because a company .gitconfig otherwise changes the output silently.
GIT="git -c log.showSignature=false"
# Everything below assumes a repository that can be READ. Check that once, here,
# rather than at each call site: the same missing check sat at three of them, and
# two of the three did not crash - they published an invented value at exit 0.
# git's own line stays visible above ours, because `detected dubious ownership`
# fails these same calls and answering "not a repository" to that would be a lie.
fail() { for l in "$@"; do echo "$l" >&2; done; exit 3; }
D=$(git rev-parse --git-dir) || fail \
  "recon.sh: git could not read a repository in this folder (its message is above)." \
  "  cd into the working copy you want to report on, then run this again." \
  "  A ZIP download is not a clone: no .git, so there is no history to read."
# The check above PASSES inside .git, where --git-dir returns "." and looks
# perfectly healthy. This is the one that catches that case.
TOP=$(git rev-parse --show-toplevel) || fail \
  "recon.sh: this is a git directory, but not a work tree (are you inside .git?)." \
  "  cd one level up, to the folder that CONTAINS .git, then run this again."
# `git init` with no commit yet. Unchecked, this reported completeness=full and an
# empty head= at exit 0 - a document that parses as complete about a history
# nobody read. -q keeps git silent, so this message stands alone and must not
# point at one that was never printed.
git rev-parse --verify -q HEAD >/dev/null || fail \
  "recon.sh: this repository has no commits, so there is no history to report." \
  "  If you ran 'git init' on a folder of files, that is not the original repo." \
  "  Clone the repository you actually worked in, and run this inside it."
# The address counts below come out of `shortlog | awk`, and a pipeline's status
# is awk's, not git's - so a walk that died mid-history would print counts quietly
# too low, and you would pick your address from them. Walk it once here, unpiped,
# where the status can be read.
$GIT rev-list --count HEAD >/dev/null || fail \
  "recon.sh: this repository's history could not be read to the end (git's message is above)." \
  "  The clone looks damaged or incomplete; a fresh clone should work."

# Recon needs commit objects only, so it stays offline even on a partial clone.
# A shallow clone still under-reports history, and the file has to say so.
DONE=full
[ -f "$D/shallow" ] && DONE=truncated_history || true

printf '# devproven-export v1\ngenerator: script-recon\ngenerated_at: %s\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '\n[meta]\ncompleteness=%s\nsanitization=sanitized_default\nref_range=HEAD\nmailmap=%s\n' \
  "$DONE" "$([ -f "$TOP/.mailmap" ] && echo present || echo absent)"
[ "$DONE" = truncated_history ] && printf 'history_starts_at=%s\n' \
  "$($GIT log HEAD --reverse --date=short --format=%ad | head -1)" || true
# Only a real hostname is emitted; otherwise the key is left out. A local or
# file:// remote has no host, and `file://C:/src/repo` reduces to "C" - not a
# missing value but an INVENTED one. The pattern is the same allowlist the
# importer applies, so this cannot produce what the reader has to reject.
DOM=$(git config --get remote.origin.url 2>/dev/null \
  | sed -e 's#^[a-z+]*://##' -e 's#^[^/@]*@##' -e 's#[:/].*##' | tr 'A-Z' 'a-z' \
  | grep -E '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' || true)
[ -n "$DOM" ] && printf 'remote_domain=%s\n' "$DOM" || true
printf 'head=%s\n' "$($GIT rev-parse --short=12 HEAD)"

# HEAD is not optional: with no revision, shortlog reads standard input instead
# of the repository, so from a script it prints NOTHING and still exits 0.
# Then aggregate by address - shortlog groups by name+email, so one developer
# with two past user.name values shows up as two rows with split counts.
printf '\n[local-only]\n'
printf 'Yours are the addresses you recognise. Columns: commits, names, address.\n'
$GIT shortlog -sne HEAD | $AWK '
  match($0, /<[^>]+>/) { e = substr($0, RSTART + 1, RLENGTH - 2)
                         n[e] += $1; d[e]++ }
  END { for (e in n) printf "%6d  %d  %s\n", n[e], d[e], e }' \
  | LC_ALL=C sort -k1,1nr
