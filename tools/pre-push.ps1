# Runs the desktop scenarios (apps/desktop/test/scenarios) before a push, and refuses the push when one fails.
# Started by git through .githooks\pre-push, with one line per pushed branch on standard input:
#   <local ref> <local sha> <remote ref> <remote sha>
# Skipped when the pushed commits touch nothing the scenarios exercise. They never run on GitHub (ci.yml).
#
# Usage: powershell -ExecutionPolicy Bypass -File tools\pre-push.ps1 [-DryRun]
#   -DryRun  only says RUN or SKIP, and why.
param([switch]$DryRun)

$root = Split-Path $PSScriptRoot -Parent
$none = '^0+$'

# Files changed by the commits of one pushed branch. Unknown range: $null (run, to be safe).
function Get-PushedFiles([string]$local, [string]$remote) {
  $base = $null
  if ($remote -notmatch $none) {
    git -C $root cat-file -e "$remote^{commit}" 2>$null
    if ($LASTEXITCODE -eq 0) { $base = $remote }
  }
  # A new branch, or a remote state never fetched: since it left main.
  if (-not $base) { $base = git -C $root merge-base $local origin/main 2>$null }
  if (-not $base) { return $null }
  $files = git -C $root diff --name-only $base $local
  if ($LASTEXITCODE -ne 0) { return $null }
  return , @($files)
}

$run = $false
$reason = 'nothing pushed that scenarios exercise'
$head = git -C $root rev-parse HEAD
$otherCommit = $false
foreach ($line in ([Console]::In.ReadToEnd() -split "`n")) {
  $part = $line.Trim() -split '\s+'
  if ($part.Count -ne 4 -or $part[1] -match $none) { continue }  # nothing, or a deleted branch
  $sha = git -C $root rev-parse "$($part[1])^{commit}" 2>$null
  if ($sha -ne $head) { $otherCommit = $true }
  $files = Get-PushedFiles $part[1] $part[3]
  if ($null -eq $files) { $run = $true; $reason = 'pushed commits unknown'; continue }
  $exercised = @($files | Where-Object {
      $_ -notlike '*.md' -and
      $_ -match '^(apps/desktop/|packages/|\.githooks/|tools/pre-push\.ps1$|pubspec\.(yaml|lock)$|\.flutter-version$)'
    })
  if ($exercised.Count -gt 0) { $run = $true; $reason = "$($exercised.Count) file(s), such as $($exercised[0])" }
}

if (-not $run) { Write-Host "Scenarios: SKIP ($reason)"; exit 0 }
Write-Host "Scenarios: RUN ($reason)" -ForegroundColor Cyan
if ($otherCommit) { Write-Host 'NOTE: the pushed commit is not the one checked out: the files on disk are tested.' -ForegroundColor Yellow }
if (git -C $root status --porcelain) { Write-Host 'NOTE: uncommitted changes are tested too, but not pushed.' -ForegroundColor Yellow }
if ($DryRun) { exit 0 }

# Set by git for its hooks: Flutter would read this repository as its own.
foreach ($name in 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_PREFIX') {
  Remove-Item "Env:$name" -ErrorAction SilentlyContinue
}
$flutterBin = & (Join-Path $PSScriptRoot 'find-flutter.ps1')
if (-not $flutterBin) {
  Write-Host 'Scenarios: the Flutter of .flutter-version is missing. Run setup.bat, then push again.' -ForegroundColor Red
  exit 1
}
$env:Path = "$flutterBin;$env:Path"
$watch = [Diagnostics.Stopwatch]::StartNew()
Push-Location (Join-Path $root 'apps\desktop')
try { & (Join-Path $flutterBin 'flutter.bat') test --tags scenario --timeout 60s test/scenarios } finally { Pop-Location }
$code = $LASTEXITCODE
$seconds = [int]$watch.Elapsed.TotalSeconds
if ($code -eq 0) { Write-Host "Scenarios: passed in $seconds s." -ForegroundColor Green }
else { Write-Host "Scenarios: FAILED after $seconds s. Push refused." -ForegroundColor Red }
exit $code
