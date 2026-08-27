@echo off
REM devproven - double-click this on Windows. It only starts devproven.ps1, which
REM sits beside it; read that file (and export.ps1) to see what actually runs.
REM
REM The full path is deliberate. cmd.exe searches the CURRENT DIRECTORY before
REM PATH, and a double-click makes that the folder you unpacked this into -
REM usually Downloads. A stray powershell.exe sitting there would be run instead,
REM with the Bypass below applied to it.
REM
REM -ExecutionPolicy Bypass is here because Windows refuses unsigned scripts by
REM default. It changes no machine setting, but be precise about the scope: it
REM sets PSExecutionPolicyPreference in the environment, which the child
REM PowerShell processes started by devproven.ps1 inherit. It ends with them.
REM
REM %~dp0 is this file's own folder, so the scripts find each other no matter
REM where you unpacked them or which folder the window opens in.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0devproven.ps1" %*
REM Without this the window closes before you can read anything, which on a
REM double-click is indistinguishable from the script never having run.
echo.
pause
