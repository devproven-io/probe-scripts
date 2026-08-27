# devproven recon - phase 1. Tells you what is in this repository, so you can
# pick which commit addresses are yours before running phase 2.
#   Usage:  pwsh -File recon.ps1        (run it INSIDE the repo you report on)
# It writes no file, opens no connection, and sends nothing anywhere.
# The address list is printed under [local-only]: that section is for you, the
# person at the keyboard. Our parser discards it and never forwards it, so
# other contributors' addresses cannot travel even if you paste the whole thing.
$ErrorActionPreference = 'Stop'
# 7.3+ can be told to treat a native non-zero exit as a terminating error, and a
# company profile may well do that. It would break the SUCCESS path here, not the
# failure one: `git config --get-regexp ...promisor` exits 1 on every ordinary
# clone, and `--get remote.origin.url` exits 1 whenever origin is unset. Both are
# normal answers, read as values below. Pinned off so every git call in this file
# reports by exit code, the way the checks below assume - one line instead of
# wrapping thirteen call sites, and it does not leak out of this process.
$PSNativeCommandUseErrorActionPreference = $false
# Pinned because a company .gitconfig otherwise changes the output silently.
$G = @('-c', 'log.showSignature=false')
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
  Stop-Probe @("recon.ps1: git could not read a repository in this folder (its message is above).",
    "  cd into the working copy you want to report on, then run this again.",
    "  A ZIP download is not a clone: no .git, so there is no history to read.")
}
# The check above PASSES inside .git, where --git-dir returns "." and looks
# perfectly healthy. This is the one that catches that case.
$TOP = Read-Git @('rev-parse', '--show-toplevel')
if (-not $TOP) {
  Stop-Probe @("recon.ps1: this is a git directory, but not a work tree (are you inside .git?).",
    "  cd one level up, to the folder that CONTAINS .git, then run this again.")
}
# `git init` with no commit yet. Unchecked, this reported completeness=full and an
# empty head= at exit 0 - a document that parses as complete about a history
# nobody read. -q keeps git silent, so this message stands alone and must not
# point at one that was never printed.
if (-not (Read-Git @('rev-parse', '--verify', '-q', 'HEAD'))) {
  Stop-Probe @("recon.ps1: this repository has no commits, so there is no history to report.",
    "  If you ran 'git init' on a folder of files, that is not the original repo.",
    "  Clone the repository you actually worked in, and run this inside it.")
}
# The address counts below come out of `git shortlog`, whose failure the loop
# around it cannot see. Walk the history once here, where the status is read, so
# a clone that dies mid-walk stops instead of printing counts quietly too low.
if ($null -eq (Read-Git @('rev-list', '--count', 'HEAD'))) {
  Stop-Probe @("recon.ps1: this repository's history could not be read to the end (git's message is above).",
    "  The clone looks damaged or incomplete; a fresh clone should work.")
}

# Recon needs commit objects only, so it stays offline even on a partial clone.
# A shallow clone still under-reports history, and the file has to say so.
$done = if (Test-Path (Join-Path $D 'shallow')) { 'truncated_history' } else { 'full' }
$nl = "`n"
# InvariantCulture is load-bearing, not decoration: .NET substitutes the
# CULTURE's time separator for ':', so on a Finnish machine this same call
# renders 08.22.40Z and the timestamp stops being a valid ISO instant.
$iso = [System.Globalization.CultureInfo]::InvariantCulture
$out = "# devproven-export v1${nl}generator: script-recon${nl}generated_at: " +
       (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $iso) + $nl
$out += "${nl}[meta]${nl}completeness=$done${nl}sanitization=sanitized_default${nl}" +
        "ref_range=HEAD${nl}mailmap=" +
        $(if (Test-Path (Join-Path $TOP '.mailmap')) { 'present' } else { 'absent' }) + $nl
if ($done -eq 'truncated_history') {
  # Read-Git, not a bare call: `(...)[0]` on a failed log is the same null index
  # the preconditions removed elsewhere, and a shallow clone is where log is
  # likeliest to fail. A shallow clone that cannot name its oldest date cannot
  # honestly declare truncated_history either, so this stops rather than guesses.
  $first = Read-Git @($G + @('log', 'HEAD', '--reverse', '--date=short', '--format=%ad'))
  if (-not $first) {
    Stop-Probe @("recon.ps1: this clone is shallow, but its history could not be read.",
      "  It holds only part of its history; fetch the rest (--unshallow), then retry.")
  }
  $out += 'history_starts_at=' + $first[0] + $nl
}
# Only a real hostname is emitted; otherwise the key is left out. A local or
# file:// remote has no host, and `file://C:/src/repo` reduces to "C" - not a
# missing value but an INVENTED one. The pattern is the same allowlist the
# importer applies, so this cannot produce what the reader has to reject.
$u = (& git config --get remote.origin.url) 2>$null
$h = if ($u) { ($u -replace '^[a-z+]*://', '' -replace '^[^/@]*@', '' -replace '[:/].*', '').ToLowerInvariant() } else { '' }
if ($h -match '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$') { $out += "remote_domain=$h$nl" }
$out += 'head=' + (& git @G rev-parse --short=12 HEAD) + $nl

# HEAD is not optional: with no revision, shortlog reads standard input instead
# of the repository, so from a script it prints NOTHING and still exits 0.
# Then aggregate by address - shortlog groups by name+email, so one developer
# with two past user.name values shows up as two rows with split counts.
$n = @{}; $d = @{}
foreach ($line in (& git @G shortlog -sne HEAD)) {
  if ($line -match '<([^>]+)>') {
    $e = $Matches[1]; $n[$e] = [int]$n[$e] + [int]($line.Trim() -split '\s+')[0]; $d[$e] = [int]$d[$e] + 1
  }
}
$out += "${nl}[local-only]${nl}Yours are the addresses you recognise. Columns: commits, names, address.$nl"
# Ordinal, never culture-aware: a locale-sensitive sort orders non-ASCII
# differently here than under `sort` on Linux, and the two files stop matching.
foreach ($e in ($n.Keys | Sort-Object -Property @{E = { $n[$_] }; Descending = $true }, @{E = { $_ }; Descending = $false })) {
  $out += ('{0,6}  {1}  {2}' -f $n[$e], $d[$e], $e) + $nl
}
# Explicit write: on Windows PowerShell 5.1, `>` and Out-File emit UTF-16LE+BOM,
# and -Encoding utf8 means WITH bom on 5.1 but WITHOUT on 7 - the same script
# would produce different bytes depending on which PowerShell you happen to run.
[Console]::Out.Write($out)
