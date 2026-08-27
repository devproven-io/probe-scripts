param(
  [string]$Repo,
  [string]$Email,
  [switch]$List,
  [switch]$NoClipboard
)
# devproven - runs the other two scripts for you, so you do not have to.
#   Usage:  pwsh -File devproven.ps1                          (asks what it needs)
#           pwsh -File devproven.ps1 -Repo <path> -Email <you@example.com>
#           pwsh -File devproven.ps1 -Repo <path> -List       (just show addresses)
#   On Windows you can double-click devproven.cmd instead, which runs this.
# Run it from ANYWHERE; it asks which repository to read, so you never have to cd.
#
# This script orchestrates and nothing else: every number in the output is
# produced by export.ps1, which this file does not modify and cannot influence.
# Read that one too - it is the one that touches your history.
#
# It puts the result on your clipboard so you can paste it into a reply. It
# writes no file, opens no connection, and sends nothing anywhere.
$ErrorActionPreference = 'Stop'
# 7.3+ can be told to treat a native non-zero exit as a terminating error, and a
# company profile may do exactly that. Pinned off so the checks below can read
# exit codes as values, the way the two scripts beside this one also do.
$PSNativeCommandUseErrorActionPreference = $false

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$recon = Join-Path $here 'recon.ps1'
$export = Join-Path $here 'export.ps1'

# Everything that is not the document goes to stderr: that keeps `> file` and a
# copy-paste both clean, and it is why the prompts below are not in the output.
function Say { param([string]$Line) [Console]::Error.WriteLine($Line) }
function Stop-Probe {
  param([string[]]$Lines)
  foreach ($l in $Lines) { [Console]::Error.WriteLine($l) }
  exit 3
}

if (-not (Test-Path -LiteralPath $recon) -or -not (Test-Path -LiteralPath $export)) {
  Stop-Probe @("devproven.ps1: recon.ps1 and export.ps1 must sit in the same folder as this script.",
    "  Looked in: $here",
    "  Put all three files together, then run this one again.")
}

# MEASURED, not assumed: export.ps1 writes with [Console]::Out.Write, which
# bypasses the PowerShell pipeline entirely. `$doc = & .\export.ps1 a@b.co`
# returns NOTHING and prints straight to the terminal. So both scripts are run as
# child processes of this same host, which is also what makes their exit codes
# readable here.
$hostExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
function Invoke-Probe {
  param([string]$Script, [string[]]$ProbeArgs = @())
  $out = & $hostExe -NoProfile -NonInteractive -File $Script @ProbeArgs
  # Their stderr passes through to ours untouched, so the child's own explanation
  # is already on screen; adding a second, vaguer one would only bury it.
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  return $out
}

# export.ps1 checks this too. Checking it HERE as well is not belt-and-braces: the
# value is spliced into a child PowerShell command line, and on Windows PowerShell
# 5.1 a dash-prefixed value is eaten by the child's PARAMETER BINDER before
# export's own grammar check ever runs - measured, exit 1 with export's binder
# error. The only reason that was harmless is that export exposes exactly one
# parameter and no file-valued one; that is a property of the callee, not a
# control in this file.
# \A and \z, never ^ and $: in .NET `$` also matches BEFORE a final newline, so
# `^...$` accepted `you@example.com\n` - which then reached
# `git log -F --author="<you@example.com\n>"` and matched EVERY commit, putting
# colleagues' hashes on stdout and claiming their work, at exit 0. \z is the only
# anchor that means end of string.
if ($Email -and ($Email -notmatch '\A[^\s,<>@]+@[^\s,<>@]+\.[^\s,<>@]+\z' -or $Email.Length -gt 254)) {
  [Console]::Error.WriteLine("devproven.ps1: not a plain email address: $Email")
  [Console]::Error.WriteLine("  Copy it exactly as -List shows it.")
  exit 2
}

if (-not $Repo) {
  Say "Which repository should I read? Paste its folder, or press Enter for this one."
  [Console]::Error.Write('> ')
  # [Console]::In, not Read-Host: this one can also be fed from a pipe, which is
  # the difference between a testable path and a hopeful one.
  $Repo = [Console]::In.ReadLine()
  if (-not $Repo) { $Repo = (Get-Location).Path }
}
# A path pasted from Explorer arrives wrapped in quotes more often than not.
$Repo = $Repo.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $Repo -PathType Container)) {
  Stop-Probe @("devproven.ps1: no such folder: $Repo",
    "  Paste the path to the repository you want to report on.")
}
Set-Location -LiteralPath $Repo

# recon already exits 3 with its own explanation for every unreadable repository -
# not a work tree, no commits, history that breaks mid-walk.
$reconOut = Invoke-Probe -Script $recon

# Match the row SHAPE rather than counting header lines, so a wording change in
# recon's [local-only] preamble cannot silently turn a sentence into an address.
$addrs = @()
$inSection = $false
foreach ($line in $reconOut) {
  if ($line -match '^\[local-only\]') { $inSection = $true; continue }
  if (-not $inSection) { continue }
  if ($line -match '^\s*(\d+)\s+(\d+)\s+(\S+)\s*$') {
    $addrs += , @([int]$Matches[1], $Matches[3])
  }
}

function Format-Menu {
  $i = 0
  foreach ($a in $addrs) { $i++; "  {0}) {1,6} commits  {2}" -f $i, $a[0], $a[1] }
}

function Show-Menu {
  Say "Addresses in this repository's history. The ones that are not yours belong"
  Say "to your colleagues; only the one you pick is ever sent."
  foreach ($row in Format-Menu) { Say $row }
}

# STDOUT IS THE DOCUMENT OR NOTHING. -List first shipped writing to stdout, on the
# reasoning that its answer IS its output; what that meant in practice was a
# colleague's real employer address printed onto the stream this artifact defines
# as "the text you paste back". One rule is auditable; deciding it per line is not.
if ($List) {
  if ($addrs.Count -eq 0) { Stop-Probe @("devproven.ps1: recon found no commit addresses in $Repo.") }
  Show-Menu
  exit 0
}

if (-not $Email) {
  if ($addrs.Count -eq 0) {
    Stop-Probe @("devproven.ps1: recon found no commit addresses in $Repo.")
  } elseif ($addrs.Count -eq 1) {
    $Email = $addrs[0][1]
    # Announced, never silent: one address is not a question worth asking, but it
    # is still a choice made on your behalf.
    Say "Only one address in this repository, so I am using it: $Email"
  } else {
    Say "Which address is yours?"
    Show-Menu
    [Console]::Error.Write('> ')
    $pick = [Console]::In.ReadLine()
    $n = 0
    if (-not [int]::TryParse($pick, [ref]$n) -or $n -lt 1 -or $n -gt $addrs.Count) {
      Stop-Probe @("devproven.ps1: '$pick' is not one of the numbers above.")
    }
    $Email = $addrs[$n - 1][1]
  }
}

# export exits 2 for an address it will not accept. Invoke-Probe passes that code
# through unchanged: a wrapper that renames failures is worse than no wrapper.
$doc = Invoke-Probe -Script $export -ProbeArgs @($Email)
# The child hands back one string per line; export ends with exactly one newline.
$text = ($doc -join "`n") + "`n"

[Console]::Out.Write($text)

# Copy AFTER printing, never before: if the print is interrupted, the clipboard
# must not be holding text nobody has seen while the reassuring line never appears.
$copied = $false
if (-not $NoClipboard) {
  # Local window-system buffer, not a network client, and not a file.
  try { Set-Clipboard -Value $text; $copied = $true } catch { $copied = $false }
}

# Three states, said out loud. Silence would be the worst of them: you would press
# Ctrl+V and paste whatever happened to be on the clipboard before.
if ($NoClipboard) {
  Say "Clipboard skipped (-NoClipboard). The document is above."
} elseif ($copied) {
  Say "Copied to your clipboard - paste it into your reply. Read it through first."
} else {
  Say "The clipboard could not be written to, so nothing was copied."
  Say "The document is above; select it, or re-run adding: > devproven-export.txt"
}
