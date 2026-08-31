# DevProven probe scripts

Three scripts that read your local git history and print a small text document about
**your own** commits: which file types, how many lines, over which months.

I am building a tool that shows what a developer has actually worked on, derived from real
repositories rather than from a CV. To know whether it works on real code I need samples from real
repositories — ideally one you are paid to work in, because that is where the interesting history
lives and where the hard questions are.

**You are reading this because I asked you personally.** If the answer is no, please read
[the last section](#and-if-the-answer-is-no) — a no is genuinely as useful to me as a yes.

---

## What these scripts do, and what they will not do

- **They write no file.** The result is printed and copied to your clipboard. You decide whether to
  send it.
- **They open no network connection** and send nothing anywhere. There is no upload, no telemetry,
  no "phone home". `grep` for `curl`, `Invoke-WebRequest`, `Out-File` — there are none.
- **They do not modify your repository.** `git status` is identical before and after.
- **They never emit** source code, file paths, file names, commit messages, or other people's email
  addresses.

Those are claims, and you should not take them on trust. The scripts are written to be read:

| File | Lines | What it is |
|---|---:|---|
| `devproven.cmd` | 21 | Windows launcher. Double-click target. Starts `devproven.ps1`. |
| `devproven.ps1` / `devproven.sh` | 231 / 238 | Asks which repository, shows the addresses found, runs the other two. No measurement of its own. |
| `recon.ps1` / `recon.sh` | 125 / 75 | Lists the commit addresses in the repository, so you can pick yours. |
| `export.ps1` / `export.sh` | 312 / 271 | **The one that reads your history.** If you only read one, read this. |

Roughly a third of every file is comments explaining *why* a line is the way it is, including the
traps that were measured and the mistakes that were fixed. Reading them, or pasting them into an AI
and asking "what does this actually do", is an expected step — not a sign of distrust.

## Getting the files

**You need all of them, in one folder.** They call each other by name from wherever they sit, so a
single file downloaded on its own will not work — it will tell you so rather than misbehave, but it
is a wasted minute.

**Easiest: download everything as a ZIP.**

1. Click the green **Code** button at the top of this page → **Download ZIP**.
2. **Extract it.** On Windows, right-click the ZIP → *Extract All*. Do not run anything from inside
   the ZIP preview window — Windows opens it like a folder, but the scripts cannot find each other
   in there.
3. Open the extracted folder. Windows usually nests it — you will likely find
   `probe-scripts-main` inside another `probe-scripts-main`. The inner one is the real folder; the
   seven scripts and this README are all sitting in it.

**Or, if you have git:**

```sh
git clone https://github.com/devproven-io/probe-scripts.git
cd probe-scripts
```

Cloning has one small advantage: `git log` then shows you what changed and when, which is one more
way to check that this is what it claims to be.

### Windows will warn you, and here is exactly what it says

Double-clicking `devproven.cmd` after a download opens **Open File - Security Warning**:

> The publisher could not be verified. Are you sure you want to run this software?
> **Publisher:** Unknown Publisher · **Type:** Windows Command Script
> This file does not have a valid digital signature that verifies its publisher. You should only run
> software from publishers you trust.

Click **Run**.

That dialog appears for *every* unsigned script downloaded from the internet; it is not Windows
detecting anything about this one in particular. "Unknown Publisher" means precisely that nobody
paid for a code-signing certificate — not that the file was found suspicious.

Which is a fair warning, and the honest answer to it is not "trust me". It is that this is
1 200-odd lines of readable text — half of it comments — the table above says which file does
what, and the one that touches your history is `export.*`. Read it, or paste it into an AI and
ask. Then decide.

## Running it

From the extracted folder:

**Windows** — double-click `devproven.cmd`.

**macOS / Linux**

```sh
sh devproven.sh
```

It asks two questions:

```
Which repository should I read?
> paste the folder and press Enter

Addresses in this repository's history. The ones that are not yours belong
to your colleagues; only the ones you pick are ever sent.
  1)    280 commits  your.address@example.com
  2)     22 commits  your.other.address@example.com
  3)     94 commits  a.colleague@example.com
> type the number of your row and press Enter
```

**If more than one of those addresses is yours, name them all**: `1,2` or `1 2`. People change
employer, laptop or `git config` mid-project, and one repository often holds two or three of
their addresses. You get **one** document either way: each address gets its own line in the
`[emails]` block, and everything else is the combined history with each commit counted once.
Running the script twice and sending two documents does not work as well — the counts in them
cannot be added up by the person reading them.

Pick only addresses that are **yours**. One that belongs to a colleague would claim their work.

Then it runs for a few seconds — up to about half a minute on a large repository on Windows, which
is process startup, not network — and prints the result. The result is also on your clipboard.

You never have to `cd` anywhere; the script asks for the path.

## What comes out, and what to check before sending it

The document contains commit hashes, dates, and line counts per file type per month, plus the
address you picked and the domain of the repository's `origin` remote.

It does **not** contain source code, paths, file names, commit messages, or your colleagues'
addresses — their addresses appear in the menu on screen so you can find yours, and go no further.

Two lines can identify your employer: `remote_domain=` and your own address in the `[emails]`
block. **You may delete both.** The numbers are still useful to me without them.

One clarification, offered because it is real: a "file type" is whatever follows the last dot, up to
16 characters. A file named `.env.prod_db_key` therefore appears as type `prod_db_key`. Ordinary
extensions (`ts`, `cs`, `md`) carry nothing else.

## If something goes wrong

The scripts stop with a message and exit; they never produce half a document.

| Message | What it means |
|---|---|
| `recon.* and export.* must sit in the same folder` | The files were separated, or one is still named `.txt`. |
| `fatal: not a git repository` | The folder you gave is not a working copy. git searches parent directories too, so this is not a "wrong subfolder" problem. A ZIP download is not a clone — it has no `.git`. On Windows `.git` is hidden, and a folder named `.github` is a different thing entirely (it is repository *content*). |
| `not a work tree (are you inside .git?)` | You gave the `.git` directory. Give the folder that **contains** it. |
| `this repository has no commits` | No history to read. This happens if `git init` was run on a folder of files. |
| `an address may not contain a line break` | The address was pasted with a stray newline. |
| `an address may not contain a space or tab` | Same cause: something invisible came along with the paste. |
| `an address may not contain a shell or glob character` | The address holds one of `* ? [ ] / \\ ` $ ; \| & ( ) { }`. A real address does not, and these characters can make a shell substitute something else in its place. |
| `an address may not start with a dash` | A leading `-` would be read as a command-line option rather than a value. |
| `--email was given but names no address` | The flag was passed with an empty value. |
| The window closes instantly | Tell me. That is my bug, not yours. |

Exit codes: **2** = the address was not accepted, **3** = the repository could not be read.

## And if the answer is no

If you cannot or would rather not run this on a work repository, **that is as valuable an answer as
running it** — arguably more so, because it is the thing I am actually trying to find out.

If you are willing, tell me only which it is: does a rule or policy prevent it, or is it your own
judgement? And if it is a rule — do you know who would be able to approve it, and how something like
Copilot or another tool was approved for that same repository?

You do not owe me a justification. I ask because the answer changes what I build next.

---

## Provenance

These scripts are developed in a private repository and copied here; this repository is the
distribution point, not the source of truth. The commit history here shows what changed and when,
including security fixes. Most recently (2026-08-31): support for several of your own addresses
in one document, and — found while adding it — a fix for an address containing a `*` or `/`
being expanded by the shell into **file names from your working directory**, which would then
have appeared in a document that promises it never emits file names. Before that, a check
rejecting an address containing a line break, which could otherwise have attributed colleagues'
commits to you.

Provided as-is, for the purpose described above. If you find a problem, please tell me rather than
working around it.
