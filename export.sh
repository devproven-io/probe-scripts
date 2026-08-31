#!/bin/sh
# devproven export - phase 2. Prints YOUR git metadata as a readable document.
#   Usage:  sh export.sh you@example.com > devproven-export.txt
#           sh export.sh you@work.com you@personal.com  (several of YOUR own)
#          Run it INSIDE the repo you report on, from its root or below.
# Several addresses produce ONE document: [emails] gets a row each, every other
# section is their union with each commit counted once. Name only addresses that
# are yours - a colleague's would claim their work as yours.
# It writes no file, opens no connection, and sends nothing anywhere. Read the
# output before you send it to anyone; every line of it is meant to be legible.
# EMITS: commit hashes, dates, and per-file-type line counts, per month.
# NEVER: file paths, commit messages, or other people's addresses.
# ONE NUANCE, stated because it is real: the FILE TYPE is the text after the
# last dot, up to 16 characters. A file named `.env.prod_db_key` therefore
# contributes `prod_db_key`. Normal extensions (cs, ts, md) carry nothing else.
# -f as well as -eu. The address list below is expanded UNQUOTED (POSIX sh has
# no arrays), and expansion is two steps, not one: word splitting AND pathname
# expansion. Splitting was guarded by rejecting whitespace; globbing was not,
# and the grammar accepts * ? [ ] and /. Measured: `export.sh '*@corp.com'`
# emitted two working-tree FILE NAMES as [emails] rows - into a document whose
# header promises it never emits paths - and a / in the pattern walks out of
# the repository, making it a directory listing of the reader's machine. The
# substituted words are never re-validated, so the value checked is not the
# value used. Neither script globs on purpose, so this is free.
#
# ONE CASE THIS CANNOT REACH, stated because it is real and NOT fixed here. On
# Windows, when a NATIVE parent process launches an MSYS/Cygwin sh, argv is
# rebuilt from a command LINE and the MSYS runtime expands a glob matching files
# in the working directory BEFORE the first line of this script runs. Every check
# below is downstream of that and never sees the pattern. Measured to behave
# identically in the single-address version that predates this line, so it is a
# property of the platform, not of multi-address support. It needs all three of:
# a native launcher, this script called directly instead of through devproven.sh,
# and a cwd containing matching names. Through the wrapper - the documented way -
# sh launches sh, argv passes intact, and the check fires.
set -euf
[ $# -ge 1 ] || { echo "usage: sh export.sh <your-email> [more-of-your-own...]" >&2; exit 2; }
AWK="${DEVPROVEN_AWK:-awk}"                    # test hook; plain `awk` for you
# EVERY address is checked BEFORE any git command runs. Validating one, walking
# the history, then rejecting the next would print a partial document about
# whichever addresses came first - and stdout is defined as "the text you paste
# back", so half a document is worse than none.
# Each is spliced into git arguments AND into a comma-separated row, so it is
# checked against the format's own email grammar, which rejects whitespace, a
# comma and angle brackets - a comma would forge a row, and <> would let a
# display name ride along. It does NOT reject a leading dash or a quote,
# though this comment claimed it did until 2026-08-31; those are refused by
# the two explicit checks below, and the claim is corrected here because a
# defense credited to the wrong line is what makes the next refactor unsafe.
# ONE LINE, checked before the grammar: `grep -E` is LINE-ORIENTED and succeeds if
# ANY line matches, so `^...$` does not mean "the whole value". Measured: an
# address with a trailing newline passed this check and reached
# `git log -F --author="<you@example.com\n>"`, which matches EVERY commit -
# colleagues' hashes and dates on stdout, and an [emails] row claiming their work,
# at exit 0. wc -l counts newlines in the value itself, so leading, trailing and
# embedded are all caught. Tabs and spaces the grammar below already rejects.
for ADDR in "$@"; do
  [ "$(printf '%s' "$ADDR" | wc -l)" -eq 0 ] \
    || { echo "export.sh: an address may not contain a line break: $ADDR" >&2; exit 2; }
  printf '%s' "$ADDR" | grep -qE '^[^[:space:],<>@]+@[^[:space:],<>@]+\.[^[:space:],<>@]+$' \
    && [ "${#ADDR}" -le 254 ] \
    || { echo "export.sh: not a plain email address: $ADDR" >&2; exit 2; }
  # The grammar above accepts these, and the comment used to claim it did not.
  # Belt to `set -f`'s braces: an address is a plain address, so a shell or
  # glob metacharacter in one is a mistake or an attack, never a name. A
  # LEADING DASH is refused separately because it is the one shape that
  # becomes an OPTION rather than a value if a future call site ever passes
  # the address on its own instead of inside --author=<...>.
  case $ADDR in
    -*) echo "export.sh: an address may not start with a dash: $ADDR" >&2; exit 2 ;;
  esac
  printf '%s' "$ADDR" | LC_ALL=C grep -q '[][*?/\\`$;|&(){}]' \
    && { echo "export.sh: an address may not contain a shell or glob character: $ADDR" >&2
         exit 2; } || true
done
# Deduplicated and sorted once, here: [emails] rows are ordered by address
# ascending (format section 8 rule 5), and naming the same address twice must
# not make two rows or double a count. The unquoted expansions below are safe
# BECAUSE of the grammar above - it rejects every whitespace character, so no
# value can split into two words.
EMAILS=$(printf '%s\n' "$@" | LC_ALL=C sort -u)
# Pinned because a company .gitconfig changes these numbers silently:
# diff.renames=false shifts volume 10-14%, log.showSignature=true prints "gpg:"
# lines into the output and runs 69x slower.
GIT="git -c diff.renames=true -c log.showSignature=false -c core.quotepath=true"
# Everything below assumes a repository that can be READ. Check that once, here,
# rather than at each call site: the same missing check sat at three of them, and
# two of the three did not crash - they published an invented value at exit 0.
# git's own line stays visible above ours, because `detected dubious ownership`
# fails these same calls and answering "not a repository" to that would be a lie.
fail() { for l in "$@"; do echo "$l" >&2; done; exit 3; }
D=$(git rev-parse --git-dir) || fail \
  "export.sh: git could not read a repository in this folder (its message is above)." \
  "  cd into the working copy you want to report on, then run this again." \
  "  A ZIP download is not a clone: no .git, so there is no history to read."
# The check above PASSES inside .git, where --git-dir returns "." and looks
# perfectly healthy. This is the one that catches that case.
TOP=$(git rev-parse --show-toplevel) || fail \
  "export.sh: this is a git directory, but not a work tree (are you inside .git?)." \
  "  cd one level up, to the folder that CONTAINS .git, then run this again."
# `git init` with no commit yet. Unchecked, this reported completeness=full and an
# empty head= at exit 0 - a document that parses as complete about a history
# nobody read. -q keeps git silent, so this message stands alone and must not
# point at one that was never printed.
git rev-parse --verify -q HEAD >/dev/null || fail \
  "export.sh: this repository has no commits, so there is no history to report." \
  "  If you ran 'git init' on a folder of files, that is not the original repo." \
  "  Clone the repository you actually worked in, and run this inside it."

# Shallow clone: its oldest commit has no parent, so git calls the whole tree an
# addition - 82% of one author's volume in our measurements. Exclude just that
# commit. `A..HEAD`, never `--not A HEAD`: --not flips every ref after it, so
# that form excludes HEAD too and prints nothing at all, exit code 0.
RANGE=HEAD; DONE=full; STARTS=
if [ -f "$D/shallow" ]; then
  RANGE="$($AWK 'NR==1{print $1}' "$D/shallow")..HEAD"; DONE=truncated_history
  # The oldest commit that SURVIVES. It cannot be the boundary's parent - that
  # parent is exactly what a shallow clone does not have.
  STARTS=$($GIT log $RANGE --reverse --date=short --format=%ad | head -1)
fi
# Partial (blobless) clone: --numstat needs file CONTENT, so git quietly fetches
# it from the server - 3m30s and 4.26MB on a 601-commit repo, from a script you
# were told is offline. --name-only costs nothing and gives the same timeline;
# only the line counts are lost, and the file says so.
# Matched by PATTERN, not by name: git stores this as remote.<name>.promisor, so
# checking only `origin` misses `clone -o upstream` and any renamed remote - and
# missing it means the fetch above happens silently, writing packfiles into .git.
MODE=--numstat; NL=0
if [ -n "$(git config --get-regexp '^remote\..*\.promisor$' || true)" ]; then
  MODE="--name-only --no-renames"; NL=1
  [ "$DONE" = full ] && DONE=no_line_counts || DONE="$DONE,no_line_counts"
fi

# Your addresses as literals (-F), inside <> so one cannot also match a display
# name or a longer address that contains it. Co-authored commits need a SECOND
# pass: -F would make the ".*" in --grep literal, so they cannot share a command
# - and without them a fifth of your work is missing in squash repos.
# Repeated --grep is ORed by git; --all-match would AND them and match nothing.
# Measured on this project: 253 + 0 = 253, so the set is the union with no
# commit counted twice.
set --
for ADDR in $EMAILS; do
  ESC=$(printf '%s' "$ADDR" | sed 's/[][\\.^$*+?(){}|]/\\&/g')
  set -- "$@" --grep="^Co-authored-by:.*<$ESC>"
done
# An EMPTY filter list is not a narrow query, it is NO query: `git log -E` with
# no --grep, and `git log -F` with no --author, both match EVERY commit - so an
# empty list would publish colleagues' hashes and dates and report an empty
# [emails] section, at exit 0. The list cannot be empty by construction today;
# this asserts it rather than trusting the construction to stay that way.
[ $# -gt 0 ] || fail "export.sh: internal error - no co-author filter was built."
CO=$($GIT log -E "$@" --format=%h $RANGE || true)
# Positional parameters are the only list POSIX sh has, so they are rebuilt for
# the author-filtered walks below. Repeated --author is ORed the same way:
# measured 284 + 22 = 306, this project's whole history and not one commit more.
set --
for ADDR in $EMAILS; do set -- "$@" --author="<$ADDR>"; done
[ $# -gt 0 ] || fail "export.sh: internal error - no author filter was built."

# %x01 prefixes every commit header. Without it the header is told apart by
# SHAPE, and in --name-only mode every row is a bare path - so a file named
# `deadbeef|2099-12-31` is read as a commit, forging a row and swallowing the
# real one. A control byte cannot appear in a path here: git C-quotes any path
# containing one, whatever core.quotepath says.
R=$({ $GIT log -F "$@" $MODE --date=short --pretty='%x01%h|%ad' "$RANGE"
      [ -n "$CO" ] && $GIT log --no-walk $MODE --date=short --pretty='%x01%h|%ad' $CO || true
    } | $AWK -v nl="$NL" '
function num(v) { return nl ? "" : v + 0 }            # empty = NOT MEASURED, never 0
BEGIN { FS = "\t" }
/^\001/ {                                              # commit header: \1 hash|date
  split(substr($0, 2), h, "|"); c = h[1]               # merges and empty commits
  skip = (c in seen); if (skip) next                   # emit a header and no rows
  seen[c] = 1; ord[++n] = c; dt[c] = h[2]; mo = substr(h[2],1,4) substr(h[2],6,2)
  next }
skip || NF == 0 { next }
{ if (nl) { p = $1; a = 0; x = 0; b = 0 }              # --name-only: path only
  else { p = $3; b = ($1 == "-"); a = b ? 0 : $1; x = b ? 0 : $2 }
  if (p ~ /^".*"$/) { p = substr(p, 2, length(p) - 2) }          # "non\303\244scii"
  if (p ~ /[{].* => .*[}]/) { sub(/[{][^{}]* => /, "", p); sub(/[}]/, "", p) }
  else if (p ~ / => /) { sub(/^.* => /, "", p) }                 # renames, both shapes
  # vendor_filter=v1 (73% of hugo JS volume). Filtered rows are dropped from the
  # commit totals too, so a commit that touched ONLY vendored files reports zero
  # files - indistinguishable from an empty commit unless it is in [merges].
  if (p ~ /(^|\/)(node_modules|vendor|dist|build|obj|bin)\//) next
  if (p ~ /[.](min|bundle)[.][a-z0-9]+$/) next
  sub(/^.*\//, "", p); sub(/^[.]+/, "", p)             # basename; .gitignore -> gitignore
  if (p ~ /[.]/) { m = split(p, q, "."); e = tolower(q[m]) } else { e = "noext" }
  # Length tested separately: traditional/BSD awk reads {1,16} as literal text,
  # the match never succeeds, and EVERY extension silently becomes "other".
  if (e !~ /^[a-z0-9_+-]+$/ || length(e) > 16) { e = "other" }
  cf[c]++; ca[c] += a; cx[c] += x; cb[c] += b
  k = e "," mo; if (!((k SUBSEP c) in kc)) { kc[k SUBSEP c] = 1; ec[k]++ }
  ef[k]++; ea[k] += a; ex[k] += x; eb[k] += b }
END { for (i = 1; i <= n; i++) { c = ord[i]
        printf "C|%s,%s,%d,%s,%s,%s\n", c, dt[c], cf[c], num(ca[c]), num(cx[c]), num(cb[c]) }
      for (k in ec) { split(k, y, ",")
        printf "E|%s,%s,%d,%d,%s,%s,%s\n", y[1], y[2], ec[k], ef[k], num(ea[k]), num(ex[k]), num(eb[k]) } }')

# Canonical order (spec section 8) is part of the format, and LC_ALL=C makes the
# comparison ordinal - a locale-aware sort would order non-ASCII differently on
# your machine than on ours, and the two files would stop matching.
C=$(printf '%s\n' "$R" | sed -n 's/^C|//p' | LC_ALL=C sort -t, -k2,2r -k1,1)
E=$(printf '%s\n' "$R" | sed -n 's/^E|//p' | LC_ALL=C sort -t, -k1,1 -k2,2)
MG=$($GIT log -F "$@" --merges --format=%h $RANGE | LC_ALL=C sort || true)
# One [emails] row per ADDRESS - per address is the point, while every section
# above is the union. Mixing the two reproduces F2, the 10.3% gap the format doc
# measures between the number recon showed you and the number you handed over.
# The count you AUTHORED - the same number recon showed when you picked this
# address. Co-authored commits were authored by someone else: they are carried
# in [commits] and named in [coauthored], and deliberately do not inflate this
# row. Otherwise the number you chose from and the number you hand over differ,
# and a later consistency check reads an honest export as a fabricated one.
# A pipeline's exit status is the LAST command's, so every `git ... | awk` above
# reported awk's success even when git died mid-walk. A damaged or incomplete
# clone therefore reached the end and printed completeness=full about a history
# git never finished reading - the same lie the no-commits check removed, through
# a different door. `set -o pipefail` is not POSIX sh and dash lacks it, so walk
# the range ONCE more with a command that has no pipe and whose status can be
# read. rev-list traverses the same commits, so it fails when they do, and its
# count is the number this row has to report anyway - which is why it REPLACES
# the piped `log | grep -c` rather than sitting beside it. Comparing two numbers
# taken from the same broken walk would not have caught this: both come out
# equally wrong and agree with each other.
ROWS=
for ADDR in $EMAILS; do
  ACNT=$($GIT rev-list --count -F --author="<$ADDR>" $RANGE) || fail \
    "export.sh: this repository's history could not be read to the end (git's message is above)." \
    "  The clone looks damaged or incomplete. Nothing was written and no partial" \
    "  document was produced; a fresh clone of the same repository should work."
  # Cheap: no --numstat, so no blob access and no second full walk.
  NCNT=$($GIT log -F --author="<$ADDR>" --format=%aN $RANGE | LC_ALL=C sort -u | grep -c . || true)
  # Zero is a legal value in this column, so the row stays: dropping it would
  # hide an address you named, and a measurement recorded as a healthy zero is
  # this project's most expensive bug family. But zero here is nearly always a
  # typo or the wrong repository, and only you can tell which - so it is said
  # out loud on STDERR, never on stdout, because stdout is the document.
  [ "$ACNT" -eq 0 ] && echo "export.sh: warning: $ADDR authored no commits here - its row says 0." >&2 || true
  ROWS="$ROWS$ADDR,$ACNT,$NCNT
"
done

printf '# devproven-export v1\ngenerator: script-export\ngenerated_at: %s\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
# ref_range stays HEAD even on a shallow clone: we still walk only HEAD's
# ancestry, and the truncation is carried by completeness + history_starts_at.
printf '\n[meta]\ncompleteness=%s\nsanitization=sanitized_default\nref_range=HEAD\nmailmap=%s\n' \
  "$DONE" "$([ -f "$TOP/.mailmap" ] && echo present || echo absent)"
[ -n "$STARTS" ] && printf 'history_starts_at=%s\n' "$STARTS" || true
printf 'vendor_filter=v1\n'
# Only a real hostname is emitted; otherwise the key is left out. A local or
# file:// remote has no host, and `file://C:/src/repo` reduces to "C" - not a
# missing value but an INVENTED one. The pattern is the same allowlist the
# importer applies, so this cannot produce what the reader has to reject.
DOM=$(git config --get remote.origin.url 2>/dev/null \
  | sed -e 's#^[a-z+]*://##' -e 's#^[^/@]*@##' -e 's#[:/].*##' | tr 'A-Z' 'a-z' \
  | grep -E '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' || true)
[ -n "$DOM" ] && printf 'remote_domain=%s\n' "$DOM" || true
printf 'head=%s\n' "$($GIT rev-parse --short=12 HEAD)"
[ -n "$C" ] && printf 'first_commit=%s\nlast_commit=%s\n' \
  "$(printf '%s\n' "$C" | tail -1 | cut -d, -f2)" "$(printf '%s\n' "$C" | head -1 | cut -d, -f2)" || true

# One row per ADDRESS. `git shortlog` groups by name+email, so a developer who
# changed their user.name is several rows there but one person here. ROWS already
# ends in a newline, hence %s and not %s\n.
printf '\n[emails]\n%s' "$ROWS"
[ -n "$C" ]  && printf '\n[commits]\n%s\n' "$C" || true
# A zero-row commit is not necessarily a merge - an empty release commit looks
# identical - so merges are listed explicitly rather than inferred.
[ -n "$MG" ] && printf '\n[merges]\n%s\n' "$MG" || true
[ -n "$CO" ] && printf '\n[coauthored]\n%s\n' "$(printf '%s\n' "$CO" | LC_ALL=C sort)" || true
[ -n "$E" ]  && printf '\n[extensions]\n%s\n' "$E" || true
