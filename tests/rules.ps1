# Checks the alert and cool-down rules against made-up reading histories.
# Run after build.cmd:  powershell -ExecutionPolicy Bypass -File tests\rules.ps1
$ErrorActionPreference = 'Stop'
$exe = Join-Path (Split-Path -Parent $PSScriptRoot) 'dist\DriveWatch365.exe'
$asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
$health = $asm.GetType('DriveWatch.Health')
$flags = [Reflection.BindingFlags]'Public,Static'
$level = $health.GetMethod('Level', $flags)
$rulesField = $health.GetField('Rules', $flags)
$fail = 0

function New-Obj($name) { [Activator]::CreateInstance($asm.GetType("DriveWatch.$name")) }
function Day($ago) { (Get-Date).Date.AddDays(-$ago).ToString('yyyy-MM-dd') }

# $counts: hashtable of counter name -> scriptblock taking "days ago" and returning the count
function New-Drive($counts, $history = 120) {
    $d = New-Obj 'Drive'; $d.Media = 'HDD'
    $s = New-Obj 'Smart'; $s.Ok = $true; $s.Temp = 30; $s.Reallocated = 0; $s.Pending = 0; $s.Uncorrectable = 0; $s.Crc = 0
    for ($i = $history; $i -ge 0; $i--) {
        $r = New-Obj 'Reading'; $r.Date = Day $i; $r.Temp = 30
        $r.Realloc = 0; $r.Pending = 0; $r.Uncorr = 0; $r.Crc = 0
        foreach ($k in $counts.Keys) { $r.$k = [long](& $counts[$k] $i) }
        $d.Trend.Add($r)
    }
    $last = $d.Trend[$d.Trend.Count - 1]
    $s.Reallocated = $last.Realloc; $s.Pending = $last.Pending; $s.Uncorrectable = $last.Uncorr; $s.Crc = $last.Crc; $s.WinErrors = $last.WinErr
    $d.Smart = $s
    return $d
}
function Check($name, $drive, $want, $rules = $null) {
    if ($null -eq $rules) { $rules = New-Obj 'Rules' }
    $rulesField.SetValue($null, $rules)
    $got = $level.Invoke($null, @($drive))
    $word = @{1 = 'green'; 2 = 'yellow'; 3 = 'RED'}
    if ($got -eq $want) { "ok    $name -> $($word[$got])" } else { "FAIL  $name -> $($word[$got]), wanted $($word[$want])"; $script:fail++ }
}
function Jump($ago, $size) { $script:j = $ago; $script:n = $size; { param($i) if ($i -le $script:j) { $script:n } else { 0 } } }

foreach ($c in @(@(0,3), @(2,3), @(6,3), @(7,2), @(30,2), @(59,2), @(60,1), @(100,1))) {
    $ago = $c[0]
    $d = New-Drive @{ Uncorr = (Jump $ago 16) }
    Check "16 errors found $ago days ago" $d $c[1]
}
Check "a single new bad sector 2 days ago" (New-Drive @{ Realloc = (Jump 2 1) }) 2
Check "7 at once (just under the limit of 8)" (New-Drive @{ Realloc = (Jump 1 7) }) 2
Check "rising on 3 separate days in two weeks" (New-Drive @{ Realloc = { param($i) if ($i -le 1) { 3 } elseif ($i -le 5) { 2 } elseif ($i -le 9) { 1 } else { 0 } } }) 3
Check "steady 8 for the whole history" (New-Drive @{ Realloc = { param($i) 8 } }) 1
Check "100 cable errors yesterday (never red)" (New-Drive @{ Crc = (Jump 1 100) }) 2
Check "one pending sector, unchanged for 90 days" (New-Drive @{ Pending = { param($i) 1 } } 90) 1
Check "one pending sector, first seen 10 days ago" (New-Drive @{ Pending = { param($i) 1 } } 10) 2

Check "16 of Windows' read errors yesterday" (New-Drive @{ WinErr = (Jump 1 16) }) 3
Check "1408 reallocated sectors, steady the whole time (never green)" (New-Drive @{ Realloc = { param($i) 1408 } }) 2
Check "184 pending sectors, steady the whole time (never green)" (New-Drive @{ Pending = { param($i) 184 } }) 2
Check "99 reallocated sectors, steady the whole time" (New-Drive @{ Realloc = { param($i) 99 } }) 1

$quick = New-Obj 'Rules'; $quick.RedHoldDays = 2
Check "16 errors 2 days ago, red set to hold only 2 days" (New-Drive @{ Uncorr = (Jump 2 16) }) 2 $quick
$strict = New-Obj 'Rules'; $strict.RedJump = 20
Check "16 errors yesterday, red set to need 20" (New-Drive @{ Uncorr = (Jump 1 16) }) 2 $strict
$short = New-Obj 'Rules'; $short.AmberHoldDays = 14
Check "16 errors 20 days ago, yellow set to 14 days" (New-Drive @{ Uncorr = (Jump 20 16) }) 1 $short

if ($fail) { "$fail check(s) FAILED"; exit 1 } else { "all checks passed" }
