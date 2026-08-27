param([Parameter(Mandatory = $true)][string]$Email)
# devproven export - phase 2. Prints YOUR git metadata as a readable document.
#   Usage:  pwsh -File export.ps1 you@example.com > devproven-export.txt
#          Run it INSIDE the repo you report on, from its root or below.
# It writes no file, opens no connection, and sends nothing anywhere. Read the
# output before you send it to anyone; every line of it is meant to be legible.
# EMITS: commit hashes, dates, and per-file-type line counts, per month.
# NEVER: file paths, commit messages, or other people's addresses.
# ONE NUANCE, stated because it is real: the FILE TYPE is the text after the
# last dot, up to 16 characters. A file named `.env.prod_db_key` therefore
# contributes `prod_db_key`. Normal extensions (cs, ts, md) carry nothing else.
$ErrorActionPreference = 'Stop'
# 7.3+ can be told to treat a native non-zero exit as a terminating error, and a
# company profile may well do that. It would break the SUCCESS path here, not the
# failure one: `git config --get-regexp ...promisor` exits 1 on every ordinary
# clone, and `--get remote.origin.url` exits 1 whenever origin is unset. Both are
# normal answers, read as values below. Pinned off so every git call in this file
# reports by exit code, the way the checks below assume - one line instead of
# wrapping thirteen call sites, and it does not leak out of this process.
$PSNativeCommandUseErrorActionPreference = $false
# The address is spliced into git arguments AND into a comma-separated row, so
# it is checked against the format's own email grammar before either. On Windows
# PowerShell 5.1 an embedded quote is NOT escaped for native commands, so an
# unchecked value splits into extra git arguments - `--output=<file>` is a real
# git option, which turns "this script writes nothing" into arbitrary file write.
# \A and \z, never ^ and $: in .NET `$` also matches BEFORE a final newline, so
# `^...$` accepted `you@example.com\n` - which then reached
# `git log -F --author="<you@example.com\n>"` and matched EVERY commit, putting
# colleagues' hashes on stdout and claiming their work, at exit 0. \z is the only
# anchor that means end of string.
if ($Email -notmatch '\A[^\s,<>@]+@[^\s,<>@]+\.[^\s,<>@]+\z' -or $Email.Length -gt 254) {
  [Console]::Error.WriteLine("export.ps1: not a plain email address: $Email"); exit 2
}
$nl = "`n"
# InvariantCulture is load-bearing: .NET substitutes the CULTURE's time
# separator for ':', so on a Finnish machine the timestamp would render as
# 08.22.40Z and stop being a valid ISO instant.
$iso = [System.Globalization.CultureInfo]::InvariantCulture
# Pinned because a company .gitconfig changes these numbers silently:
# diff.renames=false shifts volume 10-14%, log.showSignature=true prints "gpg:"
# lines into the output and runs 69x slower.
$G = @('-c', 'diff.renames=true', '-c', 'log.showSignature=false', '-c', 'core.quotepath=true')
# The 0x01 byte git prefixes each commit header with (see the --pretty below).
# Written as [char]1 rather than a literal: a raw control byte in source is
# invisible to a reader and editors silently eat it.
$SEN = [char]1
# Everything below assumes a repository that can be READ. Check that once, here,
# rather than at each call site: the same missing check sat at three of them, and
# two of the three did not crash - they published an invented value at exit 0.
# Read by EXIT CODE, never by truthiness. PowerShell does not stop on a native
# command's exit code, so an unchecked result reaches Join-Path as null and the
# reader gets a binder error where a sentence was owed - and a profile that sets
# $PSNativeCommandUseErrorActionPreference makes the same call THROW instead, so
# a truthiness test would never run at all. Both end up here. git's own line
# stays visible above ours (the catch re-prints it when the call throws) because
# `detected dubious ownership` fails these same calls, and answering "not a
# repository" to that would be a confident lie.
function Read-Git {
  param([string[]]$GitArgs)
  $v = $null
  try { $v = (& git @GitArgs) } catch { [Console]::Error.WriteLine($_.Exception.Message) }
  if ($LASTEXITCODE -ne 0) { return $null }
  return $v
}
function Stop-Probe {
  param([string[]]$Lines)
  foreach ($l in $Lines) { [Console]::Error.WriteLine($l) }
  exit 3
}
$D = Read-Git @('rev-parse', '--git-dir')
if (-not $D) {
  Stop-Probe @("export.ps1: git could not read a repository in this folder (its message is above).",
    "  cd into the working copy you want to report on, then run this again.",
    "  A ZIP download is not a clone: no .git, so there is no history to read.")
}
# The check above PASSES inside .git, where --git-dir returns "." and looks
# perfectly healthy. This is the one that catches that case.
$TOP = Read-Git @('rev-parse', '--show-toplevel')
if (-not $TOP) {
  Stop-Probe @("export.ps1: this is a git directory, but not a work tree (are you inside .git?).",
    "  cd one level up, to the folder that CONTAINS .git, then run this again.")
}
# `git init` with no commit yet. Unchecked, this reported completeness=full and an
# empty head= at exit 0 - a document that parses as complete about a history
# nobody read. -q keeps git silent, so this message stands alone and must not
# point at one that was never printed.
if (-not (Read-Git @('rev-parse', '--verify', '-q', 'HEAD'))) {
  Stop-Probe @("export.ps1: this repository has no commits, so there is no history to report.",
    "  If you ran 'git init' on a folder of files, that is not the original repo.",
    "  Clone the repository you actually worked in, and run this inside it.")
}

# Shallow clone: its oldest commit has no parent, so git calls the whole tree an
# addition - 82% of one author's volume in our measurements. Exclude just that
# commit. `A..HEAD`, never `--not A HEAD`: --not flips every ref after it, so
# that form excludes HEAD too and prints nothing at all, exit code 0.
$range = 'HEAD'; $done = 'full'; $starts = $null
$shallow = Join-Path $D 'shallow'
if (Test-Path $shallow) {
  $range = ((Get-Content $shallow)[0].Split(' ')[0]) + '..HEAD'; $done = 'truncated_history'
  # The oldest commit that SURVIVES. It cannot be the boundary's parent - that
  # parent is exactly what a shallow clone does not have.
  # Read-Git, not a bare call: `(...)[0]` on a failed log is the same null index
  # the preconditions removed elsewhere, and a shallow clone is where log is
  # likeliest to fail. A shallow clone that cannot name its oldest date cannot
  # honestly declare truncated_history either, so this stops rather than guesses.
  $firstDates = Read-Git @($G + @('log', $range, '--reverse', '--date=short', '--format=%ad'))
  if (-not $firstDates) {
    Stop-Probe @("export.ps1: this clone is shallow, but its history could not be read.",
      "  It holds only part of its history; fetch the rest (--unshallow), then retry.")
  }
  $starts = $firstDates[0]
}
# Partial (blobless) clone: --numstat needs file CONTENT, so git quietly fetches
# it from the server - 3m30s and 4.26MB on a 601-commit repo, from a script you
# were told is offline. --name-only costs nothing and gives the same timeline;
# only the line counts are lost, and the file says so.
# Matched by PATTERN, not by name: git stores this as remote.<name>.promisor, so
# checking only `origin` misses `clone -o upstream` and any renamed remote - and
# missing it means the fetch above happens silently, writing packfiles into .git.
$mode = @('--numstat'); $noLines = $false
if (& git config --get-regexp '^remote\..*\.promisor$') {
  $mode = @('--name-only', '--no-renames'); $noLines = $true
  $done = if ($done -eq 'full') { 'no_line_counts' } else { "$done,no_line_counts" }
}

# Your address as a literal (-F), inside <> so it cannot also match a display
# name or a longer address that contains yours. Co-authored commits need a
# SECOND pass: -F would make the ".*" in --grep literal, so they cannot share a
# command - and without them a fifth of your work is missing in squash repos.
$esc = [regex]::Escape($Email)
$co = @(& git @G log -E --grep="^Co-authored-by:.*<$esc>" --format=%h $range)
# %x01 prefixes every commit header. Without it the header is told apart by
# SHAPE, and in --name-only mode every row is a bare path - so a file named
# `deadbeef|2099-12-31` is read as a commit, forging a row and swallowing the
# real one. A control byte cannot appear in a path here: git C-quotes any path
# containing one, whatever core.quotepath says.
$stream = @(& git @G log -F --author="<$Email>" @mode --date=short --pretty='%x01%h|%ad' $range)
if ($co.Count) { $stream += @(& git @G log --no-walk @mode --date=short --pretty='%x01%h|%ad' $co) }

$ord = [System.Collections.Generic.List[string]]::new()
$dt = @{}; $cf = @{}; $ca = @{}; $cx = @{}; $cb = @{}
$ec = @{}; $ef = @{}; $ea = @{}; $ex = @{}; $eb = @{}; $seenKC = @{}
$cur = $null; $mo = $null; $skip = $false
foreach ($line in $stream) {
  if ($line.StartsWith($SEN)) {                    # commit header: <0x01>hash|date
    $p = $line.Substring(1).Split('|'); $cur = $p[0] # merges and empty commits
    $skip = $dt.ContainsKey($cur); if ($skip) { continue }   # emit a header, no rows
    $dt[$cur] = $p[1]; $mo = $p[1].Substring(0, 4) + $p[1].Substring(5, 2)
    $ord.Add($cur); $cf[$cur] = 0; $ca[$cur] = 0; $cx[$cur] = 0; $cb[$cur] = 0
    continue
  }
  if ($skip -or $line -eq '') { continue }
  if ($noLines) { $path = $line; $a = 0; $x = 0; $b = 0 }   # --name-only: path only
  else {
    $f = $line.Split("`t"); $path = $f[2]; $b = if ($f[0] -eq '-') { 1 } else { 0 }
    $a = if ($b) { 0 } else { [int]$f[0] }; $x = if ($b) { 0 } else { [int]$f[1] }
  }
  if ($path -match '^".*"$') { $path = $path.Substring(1, $path.Length - 2) }  # "non\303\244scii"
  if ($path -match '\{.* => .*\}') {                                # renames, both shapes
    $path = $path -replace '\{[^{}]* => ', '' -replace '\}', ''
  } elseif ($path -match ' => ') { $path = $path -replace '^.* => ', '' }
  # vendor_filter=v1 (73% of hugo JS volume). Filtered rows are dropped from the
  # commit totals too, so a commit that touched ONLY vendored files reports zero
  # files - indistinguishable from an empty commit unless it is in [merges].
  # -cmatch, not -match: PowerShell's operators are case-INSENSITIVE by default,
  # and awk's are not. With -match, `Vendor/lib.rb` and `app.MIN.css` vanish here
  # but survive in export.sh, so the same repository yields two different
  # documents depending on which shell the developer happened to have.
  if ($path -cmatch '(^|/)(node_modules|vendor|dist|build|obj|bin)/') { continue }
  if ($path -cmatch '\.(min|bundle)\.[a-z0-9]+$') { continue }
  $path = $path -replace '^.*/', '' -replace '^\.+', ''   # basename; .gitignore -> gitignore
  $e = if ($path -match '\.') { ($path -split '\.')[-1].ToLowerInvariant() } else { 'noext' }
  if ($e -cnotmatch '^[a-z0-9_+-]+$' -or $e.Length -gt 16) { $e = 'other' }
  $cf[$cur]++; $ca[$cur] += $a; $cx[$cur] += $x; $cb[$cur] += $b
  $k = "$e,$mo"
  if (-not $seenKC.ContainsKey("$k`0$cur")) {
    $seenKC["$k`0$cur"] = 1; $ec[$k] = [int]$ec[$k] + 1
  }
  $ef[$k] = [int]$ef[$k] + 1; $ea[$k] += $a; $ex[$k] += $x; $eb[$k] += $b
}
function Num($v) { if ($noLines) { '' } else { [string][int]$v } }

# Canonical order (spec section 8) is part of the format, and CompareOrdinal
# makes it ordinal - a culture-aware sort orders non-ASCII differently here
# than `LC_ALL=C sort` does, and the two files would stop matching.
$C = [string[]]@($ord | ForEach-Object {
  '{0},{1},{2},{3},{4},{5}' -f $_, $dt[$_], $cf[$_], (Num $ca[$_]), (Num $cx[$_]), (Num $cb[$_]) })
[Array]::Sort($C, [System.Comparison[string]] {
  param($a, $b); $x = $a.Split(','); $y = $b.Split(',')
  $r = [string]::CompareOrdinal($y[1], $x[1]); if ($r -ne 0) { $r } else { [string]::CompareOrdinal($x[0], $y[0]) } })
$E = [string[]]@($ec.Keys | ForEach-Object { $k = $_; $p = $k.Split(',')
  '{0},{1},{2},{3},{4},{5},{6}' -f $p[0], $p[1], $ec[$k], $ef[$k], (Num $ea[$k]), (Num $ex[$k]), (Num $eb[$k]) })
[Array]::Sort($E, [System.Comparison[string]] {
  param($a, $b); $x = $a.Split(','); $y = $b.Split(',')
  $r = [string]::CompareOrdinal($x[0], $y[0]); if ($r -ne 0) { $r } else { [string]::CompareOrdinal($x[1], $y[1]) } })
$MG = [string[]]@(& git @G log -F --author="<$Email>" --merges --format=%h $range)
[Array]::Sort($MG, [StringComparer]::Ordinal)
$CO = [string[]]@($co); [Array]::Sort($CO, [StringComparer]::Ordinal)
# Both cheap: no --numstat, so no blob access and no second full walk.
$names = @(& git @G log -F --author="<$Email>" --format=%aN $range | Sort-Object -Unique).Count
# The count you AUTHORED - the same number recon showed when you picked this
# address. Co-authored commits were authored by someone else: they are carried
# in [commits] and named in [coauthored], and deliberately do not inflate this
# row. Otherwise the number you chose from and the number you hand over differ,
# and a later consistency check reads an honest export as a fabricated one.
# Read-Git, not a bare call: this is the one walk whose status is readable, and a
# damaged or incomplete clone otherwise printed completeness=full about a history
# git never finished reading - the same lie the no-commits check removed, through
# a different door. rev-list traverses the same commits as the reducer above (a
# pipeline's status is its last command's, so that one cannot report), and its
# count is the number this row has to report anyway. It matches export.sh, which
# has to produce the identical document. Comparing two numbers taken from the
# same broken walk would not have caught this: both come out equally wrong.
$authList = Read-Git @($G + @('rev-list', '--count', '-F', "--author=<$Email>", $range))
if ($null -eq $authList) {
  Stop-Probe @("export.ps1: this repository's history could not be read to the end (git's message is above).",
    "  The clone looks damaged or incomplete. Nothing was written and no partial",
    "  document was produced; a fresh clone of the same repository should work.")
}
$auth = [int]($authList | Select-Object -First 1)

$out = "# devproven-export v1${nl}generator: script-export${nl}generated_at: " +
       (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $iso) + $nl
# ref_range stays HEAD even on a shallow clone: we still walk only HEAD's
# ancestry, and the truncation is carried by completeness + history_starts_at.
$out += "${nl}[meta]${nl}completeness=$done${nl}sanitization=sanitized_default${nl}" +
        "ref_range=HEAD${nl}mailmap=" +
        $(if (Test-Path (Join-Path $TOP '.mailmap')) { 'present' } else { 'absent' }) + $nl
if ($starts) { $out += "history_starts_at=$starts$nl" }
$out += "vendor_filter=v1$nl"
# Only a real hostname is emitted; otherwise the key is left out. A local or
# file:// remote has no host, and `file://C:/src/repo` reduces to "C" - not a
# missing value but an INVENTED one. The pattern is the same allowlist the
# importer applies, so this cannot produce what the reader has to reject.
$u = (& git config --get remote.origin.url) 2>$null
$h = if ($u) { ($u -replace '^[a-z+]*://', '' -replace '^[^/@]*@', '' -replace '[:/].*', '').ToLowerInvariant() } else { '' }
if ($h -match '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$') { $out += "remote_domain=$h$nl" }
$out += 'head=' + (& git @G rev-parse --short=12 HEAD) + $nl
if ($C.Count) { $out += 'first_commit=' + $C[-1].Split(',')[1] + $nl + 'last_commit=' + $C[0].Split(',')[1] + $nl }

# One row per ADDRESS. `git shortlog` groups by name+email, so a developer who
# changed their user.name is several rows there but one person here.
$out += "${nl}[emails]${nl}$Email,$auth,$names$nl"
if ($C.Count)  { $out += "${nl}[commits]${nl}" + ($C -join $nl) + $nl }
# A zero-row commit is not necessarily a merge - an empty release commit looks
# identical - so merges are listed explicitly rather than inferred.
if ($MG.Count) { $out += "${nl}[merges]${nl}" + ($MG -join $nl) + $nl }
if ($CO.Count) { $out += "${nl}[coauthored]${nl}" + ($CO -join $nl) + $nl }
if ($E.Count)  { $out += "${nl}[extensions]${nl}" + ($E -join $nl) + $nl }
# Explicit write: on Windows PowerShell 5.1, `>` and Out-File emit UTF-16LE+BOM,
# and -Encoding utf8 means WITH bom on 5.1 but WITHOUT on 7 - the same script
# would produce different bytes depending on which PowerShell you happen to run.
[Console]::Out.Write($out)
