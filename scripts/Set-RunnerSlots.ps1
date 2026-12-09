#Requires -Version 7.2
# Sets how many Linux and Windows slots this host runs, in one command, from the host's own checkout:
#
#   1. writes linux.count and windows.count into runners.local.json (only those keys; the rest of the file is kept);
#   2. runs Manage-RunnerHost -Action Plan and shows the changes;
#   3. asks before going on (or not, with -Yes), then runs Apply -ExpectPlan with the planHash it showed, so nothing is
#      applied that was not shown; with -Retire the slots the counts no longer want are retired too;
#   4. prints Status.
#
# With no count it reviews and applies what the settings already ask for (an interrupted add, a drifted slot).
# -PlanOnly shows the plan for the given counts and puts runners.local.json back as it was. Declining does the same.
# Exit 0: done, or nothing to do; 3: a change was not applied (declined, -PlanOnly, or Apply skipped or deferred one);
# 1: failed. A failed Apply keeps the new counts: run this script again (or Apply) to finish.
#
#   .\scripts\Set-RunnerSlots.ps1 -Linux 3               # add a third Linux slot
#   .\scripts\Set-RunnerSlots.ps1 -Linux 2 -Retire       # back to two: retires the highest-numbered slot
#   .\scripts\Set-RunnerSlots.ps1 -Windows 2 -PlanOnly   # what a second Windows slot would change
param(
    [ValidateRange(0, 16)] [Nullable[int]] $Linux,
    [ValidateRange(0, 16)] [Nullable[int]] $Windows,
    # Retire the slots the counts no longer want. Without it a retire is shown and skipped.
    [switch] $Retire,
    # Show the plan for the counts and change nothing.
    [switch] $PlanOnly,
    # Apply without asking.
    [switch] $Yes
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'RunnerConfig.ps1')

$root = Split-Path $PSScriptRoot -Parent
$localConfig = Join-Path $root 'runners.local.json'
$manager = Join-Path $PSScriptRoot 'Manage-RunnerHost.ps1'
$pwsh = (Get-Process -Id $PID).Path

function Invoke-Manager([string[]] $Arguments) { & $pwsh -NoProfile -NonInteractive -File $manager @Arguments }
function Get-Count($Settings, [string] $Side) {
    $section = $Settings.$Side
    if ((IsSettingsObject $section) -and $section.PSObject.Properties['count']) { $section.count }
}
function Format-Count($Value) { if ($null -eq $Value) { 'unmanaged' } else { $Value } }

if (-not (Test-Path -LiteralPath $localConfig)) {
    [Console]::Error.WriteLine("$localConfig does not exist: this checkout is not a runner host yet. Run Manage-RunnerHost.ps1 -Action Init, then -Action Adopt.")
    exit 1
}
$original = [IO.File]::ReadAllText($localConfig)
try { $settings = $original | ConvertFrom-Json } catch { [Console]::Error.WriteLine("$localConfig cannot be read ($($_.Exception.Message)); it was not changed."); exit 1 }
if (-not (IsSettingsObject $settings)) { [Console]::Error.WriteLine("$localConfig is not a JSON object; it was not changed."); exit 1 }

$changed = $false
foreach ($side in @(@{ Name = 'linux'; Value = $Linux }, @{ Name = 'windows'; Value = $Windows })) {
    if ($null -eq $side.Value) { continue }
    $before = Get-Count $settings $side.Name
    if ($before -eq $side.Value) { "$($side.Name).count is already $($side.Value)."; continue }
    if (-not (IsSettingsObject $settings.($side.Name))) {
        $settings | Add-Member -NotePropertyName $side.Name -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    $settings.($side.Name) | Add-Member -NotePropertyName 'count' -NotePropertyValue ([int]$side.Value) -Force
    "$($side.Name).count: $(Format-Count $before) -> $($side.Value)"
    $changed = $true
}
if ($changed) { Write-FileAtomic $localConfig ((ConvertTo-Json -InputObject $settings -Depth 32) + "`n") }
function Restore-Settings { if ($changed) { Write-FileAtomic $localConfig $original; "runners.local.json is back as it was." } }

$planError = New-TemporaryFile
try {
    $planText = (Invoke-Manager @('-Action', 'Plan', '-Json') 2>$planError.FullName) -join "`n"
    $planExit = $LASTEXITCODE
    $planStderr = (Get-Content -Raw -LiteralPath $planError.FullName)
} finally { Remove-Item -LiteralPath $planError.FullName -Force -ErrorAction SilentlyContinue }
$plan = $null
# The JSON document is the plan; a line a helper printed before or after it is not part of it.
$start = "$planText".IndexOf('{'); $end = "$planText".LastIndexOf('}')
try { if ($start -ge 0 -and $end -gt $start) { $plan = $planText.Substring($start, $end - $start + 1) | ConvertFrom-Json } } catch { }
if ($planExit -notin 0, 3 -or -not $plan) {
    if ($planStderr) { [Console]::Error.WriteLine($planStderr.TrimEnd()) }
    [Console]::Error.WriteLine("Plan failed (exit $planExit); nothing was applied.")
    Restore-Settings
    exit 1
}

"Plan for host $($plan.hostId):"
if (-not @($plan.changes).Count) { '  no changes' }
foreach ($change in $plan.changes) {
    $what = @($change.platform, $change.slotId, $change.runnerName, $(if ($change.reasons) { "($(@($change.reasons) -join ', '))" })) | Where-Object { $_ }
    $note = if ($change.kind -eq 'retire' -and -not $Retire) { '  (skipped without -Retire)' } elseif ($change.requires -and $change.kind -ne 'retire') { "  (needs $($change.requires))" } else { '' }
    "  $($change.kind) $($what -join ' ')$note"
}
foreach ($item in $plan.findings) { "  [$($item.severity)] $($item.subject): $($item.message)" }

if ($planExit -eq 0) {
    ''
    Invoke-Manager @('-Action', 'Status')
    exit 0
}
if ($PlanOnly) { Restore-Settings; exit 3 }
if (-not $Yes) {
    $answer = Read-Host "Apply plan $($plan.planHash)? [y/N]"
    if ($answer -notmatch '^(y|yes)$') { 'Nothing was applied.'; Restore-Settings; exit 3 }
}

$apply = @('-Action', 'Apply', '-ExpectPlan', $plan.planHash)
if ($Retire) { $apply += '-Retire' }
Invoke-Manager $apply
$applyExit = $LASTEXITCODE
if ($applyExit -eq 1) { [Console]::Error.WriteLine('Apply failed. The counts stay in runners.local.json; run this script again, or Manage-RunnerHost.ps1 -Action Apply, to finish.') }
''
Invoke-Manager @('-Action', 'Status')
exit $applyExit
