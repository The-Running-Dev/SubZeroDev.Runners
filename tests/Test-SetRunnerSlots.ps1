#Requires -Version 7.2
# Tests for scripts\Set-RunnerSlots.ps1: it changes only the count keys, applies only the plan it showed, and puts
# runners.local.json back when nothing is applied (-PlanOnly, declined, a failed Plan).
# Each case runs the script from its own copy of scripts\ with a fake Manage-RunnerHost.ps1 that records its calls.
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
function Assert($Condition, [string] $Message) { if (-not $Condition) { throw $Message } }

$temp = Join-Path ([IO.Path]::GetTempPath()) ('szr-setslots-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $temp | Out-Null
$pwshPath = (Get-Process -Id $PID).Path

$fakeManager = @'
param([string] $Action, [string] $ExpectPlan, [switch] $Retire, [switch] $Json)
$root = Split-Path $PSScriptRoot -Parent
$call = [ordered]@{ action = $Action; expectPlan = $ExpectPlan; retire = [bool]$Retire; json = [bool]$Json
    settings = (Get-Content -Raw -LiteralPath (Join-Path $root 'runners.local.json')) }
Add-Content -LiteralPath (Join-Path $root 'calls.log') -Value (ConvertTo-Json -InputObject $call -Compress)
switch ($Action) {
    'Plan' {
        Get-Content -Raw -LiteralPath (Join-Path $root 'plan.json')
        $code = [int](Get-Content -Raw -LiteralPath (Join-Path $root 'plan-exit.txt'))
        if ($code -eq 1) { [Console]::Error.WriteLine('fake plan failure') }
        exit $code
    }
    'Apply' { 'fake apply'; exit [int](Get-Content -Raw -LiteralPath (Join-Path $root 'apply-exit.txt')) }
    'Status' { 'fake status'; exit 0 }
}
'@

$changesPlan = ConvertTo-Json -Depth 10 -InputObject ([ordered]@{
        schema = 'subzerodev.runners.host-plan'; version = 1; hostId = 'testhost'; planHash = 'hash-1'
        changes = @([ordered]@{ kind = 'add'; platform = 'linux'; slotId = 'linux-03'; runnerName = 'subzerodev.runner.linux.testhost.03' })
        findings = @()
    })
$noChangesPlan = ConvertTo-Json -Depth 10 -InputObject ([ordered]@{ schema = 'subzerodev.runners.host-plan'; version = 1; hostId = 'testhost'; planHash = 'hash-0'; changes = @(); findings = @() })
$localText = @'
{
  "hostId": "testhost",
  "github": {
    "url": "https://github.com/Example"
  },
  "linux": {
    "count": 2,
    "docker": {
      "mode": "dind"
    }
  }
}
'@

function New-Root([string] $Plan = $changesPlan, [int] $PlanExit = 3, [int] $ApplyExit = 0, [string] $Local = $localText, [switch] $NoLocal) {
    $root = Join-Path $temp ([guid]::NewGuid().ToString('N').Substring(0, 12))
    $scripts = Join-Path $root 'scripts'
    New-Item -ItemType Directory -Path $scripts | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'scripts\Set-RunnerSlots.ps1'), (Join-Path $repo 'scripts\RunnerConfig.ps1') -Destination $scripts
    Set-Content -LiteralPath (Join-Path $scripts 'Manage-RunnerHost.ps1') -Value $fakeManager
    Set-Content -LiteralPath (Join-Path $root 'plan.json') -Value $Plan
    Set-Content -LiteralPath (Join-Path $root 'plan-exit.txt') -Value $PlanExit
    Set-Content -LiteralPath (Join-Path $root 'apply-exit.txt') -Value $ApplyExit
    if (-not $NoLocal) { [IO.File]::WriteAllText((Join-Path $root 'runners.local.json'), $Local) }
    $root
}
function Invoke-SetSlots([string] $Root, [string[]] $Arguments, [string] $Answer) {
    $script = Join-Path $Root 'scripts\Set-RunnerSlots.ps1'
    $output = if ($PSBoundParameters.ContainsKey('Answer')) { $Answer | & $pwshPath -NoProfile -File $script @Arguments 2>&1 } else { & $pwshPath -NoProfile -File $script @Arguments 2>&1 }
    [pscustomobject]@{ Exit = $LASTEXITCODE; Output = ($output -join "`n") }
}
function Get-Calls([string] $Root) {
    $log = Join-Path $Root 'calls.log'
    if (-not (Test-Path -LiteralPath $log)) { return @() }
    @(Get-Content -LiteralPath $log | ForEach-Object { $_ | ConvertFrom-Json })
}
function Get-Local([string] $Root) { Get-Content -Raw -LiteralPath (Join-Path $Root 'runners.local.json') }

$cases = [Collections.Generic.List[object]]::new()
function Test-Case([string] $Name, [scriptblock] $Body) {
    try { & $Body | Out-Null; $cases.Add([pscustomobject]@{ Name = $Name; Passed = $true }); Write-Host "PASS  $Name" }
    catch { $cases.Add([pscustomobject]@{ Name = $Name; Passed = $false }); Write-Host "FAIL  $Name`n        $($_.Exception.Message)" }
}

try {
    Test-Case 'a new count is written, planned, applied with the shown planHash and followed by Status' {
        $root = New-Root
        $run = Invoke-SetSlots $root @('-Linux', '3', '-Yes')
        Assert ($run.Exit -eq 0) "exit $($run.Exit): $($run.Output)"
        $calls = Get-Calls $root
        Assert (($calls.action -join ',') -eq 'Plan,Apply,Status') "calls: $($calls.action -join ',')"
        Assert ($calls[0].json) 'Plan was not asked for JSON'
        Assert (($calls[0].settings | ConvertFrom-Json).linux.count -eq 3) 'Plan did not see linux.count 3'
        Assert ($calls[1].expectPlan -eq 'hash-1') "Apply got ExpectPlan '$($calls[1].expectPlan)'"
        Assert (-not $calls[1].retire) 'Apply got -Retire without being asked'
        $local = Get-Local $root | ConvertFrom-Json
        Assert ($local.linux.count -eq 3 -and $local.linux.docker.mode -eq 'dind' -and $local.github.url -eq 'https://github.com/Example' -and $local.hostId -eq 'testhost') 'other settings were not kept'
        Assert ($run.Output -match 'linux.count: 2 -> 3') 'the count change was not shown'
        Assert ($run.Output -match 'add linux linux-03') 'the plan was not shown'
    }

    Test-Case '-Retire is passed to Apply, and a section that is absent is created' {
        $root = New-Root
        $run = Invoke-SetSlots $root @('-Windows', '0', '-Retire', '-Yes')
        Assert ($run.Exit -eq 0) "exit $($run.Exit): $($run.Output)"
        $calls = Get-Calls $root
        Assert ($calls[1].action -eq 'Apply' -and $calls[1].retire) 'Apply did not get -Retire'
        $local = Get-Local $root | ConvertFrom-Json
        Assert ($local.windows.count -eq 0 -and $local.linux.count -eq 2) 'windows.count was not added beside linux'
    }

    Test-Case 'a retire without -Retire is shown as skipped' {
        $plan = ConvertTo-Json -Depth 10 -InputObject ([ordered]@{ hostId = 'testhost'; planHash = 'hash-2'; findings = @()
                changes = @([ordered]@{ kind = 'retire'; platform = 'linux'; slotId = 'linux-02'; runnerName = 'r2'; requires = '-Retire' }) })
        $root = New-Root -Plan $plan
        $run = Invoke-SetSlots $root @('-Linux', '1', '-PlanOnly')
        Assert ($run.Output -match 'retire linux linux-02 r2  \(skipped without -Retire\)') "output: $($run.Output)"
    }

    Test-Case '-PlanOnly puts runners.local.json back byte for byte and applies nothing' {
        $root = New-Root
        $run = Invoke-SetSlots $root @('-Linux', '5', '-PlanOnly')
        Assert ($run.Exit -eq 3) "exit $($run.Exit)"
        Assert ((Get-Local $root) -ceq $localText) 'runners.local.json changed'
        Assert (((Get-Calls $root).action -join ',') -eq 'Plan') 'something other than Plan ran'
    }

    Test-Case 'declining puts runners.local.json back and applies nothing' {
        $root = New-Root
        $run = Invoke-SetSlots $root @('-Linux', '3') -Answer 'n'
        Assert ($run.Exit -eq 3) "exit $($run.Exit): $($run.Output)"
        Assert ((Get-Local $root) -ceq $localText) 'runners.local.json changed'
        Assert (((Get-Calls $root).action -join ',') -eq 'Plan') 'something other than Plan ran'
    }

    Test-Case 'answering yes applies' {
        $root = New-Root
        $run = Invoke-SetSlots $root @('-Linux', '3') -Answer 'y'
        Assert ($run.Exit -eq 0) "exit $($run.Exit): $($run.Output)"
        Assert (((Get-Calls $root).action -join ',') -eq 'Plan,Apply,Status') 'Apply did not run'
    }

    Test-Case 'a failed Plan puts runners.local.json back, shows its error and applies nothing' {
        $root = New-Root -PlanExit 1
        $run = Invoke-SetSlots $root @('-Linux', '3', '-Yes')
        Assert ($run.Exit -eq 1) "exit $($run.Exit)"
        Assert ($run.Output -match 'fake plan failure') 'the Plan error was not shown'
        Assert ((Get-Local $root) -ceq $localText) 'runners.local.json changed'
        Assert (((Get-Calls $root).action -join ',') -eq 'Plan') 'something other than Plan ran'
    }

    Test-Case 'no changes: Status only, exit 0' {
        $root = New-Root -Plan $noChangesPlan -PlanExit 0
        $run = Invoke-SetSlots $root @('-Linux', '2', '-Yes')
        Assert ($run.Exit -eq 0) "exit $($run.Exit)"
        Assert ($run.Output -match 'linux.count is already 2') 'the unchanged count was not reported'
        Assert ((Get-Local $root) -ceq $localText) 'runners.local.json was rewritten'
        Assert (((Get-Calls $root).action -join ',') -eq 'Plan,Status') "calls: $((Get-Calls $root).action -join ',')"
    }

    Test-Case 'a line printed before the plan JSON does not stop it being read' {
        $root = New-Root -Plan ("Waiting for Docker...`n" + $changesPlan)
        $run = Invoke-SetSlots $root @('-Linux', '3', '-Yes')
        Assert ($run.Exit -eq 0) "exit $($run.Exit): $($run.Output)"
        Assert ((Get-Calls $root)[1].expectPlan -eq 'hash-1') 'Apply did not get the planHash'
    }

    Test-Case 'a failed Apply keeps the counts, still shows Status and exits 1' {
        $root = New-Root -ApplyExit 1
        $run = Invoke-SetSlots $root @('-Linux', '3', '-Yes')
        Assert ($run.Exit -eq 1) "exit $($run.Exit)"
        Assert ((Get-Local $root | ConvertFrom-Json).linux.count -eq 3) 'the count was not kept'
        Assert (((Get-Calls $root).action -join ',') -eq 'Plan,Apply,Status') 'Status did not run'
        Assert ($run.Output -match 'run this script again') 'the way to finish was not shown'
    }

    Test-Case 'an Apply that skipped or deferred a change exits 3' {
        $root = New-Root -ApplyExit 3
        $run = Invoke-SetSlots $root @('-Linux', '3', '-Yes')
        Assert ($run.Exit -eq 3) "exit $($run.Exit)"
    }

    Test-Case 'without runners.local.json nothing runs' {
        $root = New-Root -NoLocal
        $run = Invoke-SetSlots $root @('-Linux', '3', '-Yes')
        Assert ($run.Exit -eq 1) "exit $($run.Exit)"
        Assert ($run.Output -match 'Action Init') "Init was not suggested: $($run.Output)"
        Assert (-not (Test-Path -LiteralPath (Join-Path $root 'runners.local.json'))) 'runners.local.json was created'
        Assert (-not @(Get-Calls $root).Count) 'the host manager ran'
    }

    Test-Case 'a count above 16 is refused before anything runs' {
        $root = New-Root
        $run = Invoke-SetSlots $root @('-Linux', '17', '-Yes')
        Assert ($run.Exit -ne 0) 'exit 0'
        Assert ((Get-Local $root) -ceq $localText) 'runners.local.json changed'
        Assert (-not @(Get-Calls $root).Count) 'the host manager ran'
    }
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}

$failed = @($cases | Where-Object { -not $_.Passed })
Write-Host "$($cases.Count - $failed.Count)/$($cases.Count) passed"
exit $(if ($failed.Count) { 1 } else { 0 })
