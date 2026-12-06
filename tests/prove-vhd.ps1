# Checks the REAL disk code (opening a disk by number, geometry, aligned reads and writes) against a small
# throwaway virtual disk that this script creates and removes. Needs administrator rights (it uses diskpart).
# It only ever touches the virtual disk it made itself, and refuses to go on if the disk it finds is not it.
#   powershell -ExecutionPolicy Bypass -File tests\prove-vhd.ps1 [exe] [log]
param([string]$Exe = '', [string]$Log = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Exe) { $Exe = Join-Path $root 'dist\DriveWatch365.exe' }
if (-not $Log) { $Log = Join-Path $root 'dist\vhd-test.log' }
Set-Content $Log "started $(Get-Date -Format s)"
function L($m) { Add-Content $Log $m }
$fail = 0
function Check($name, $ok) { if ($ok) { L "ok    $name" } else { L "FAIL  $name"; $script:fail++ } }

$vhd = Join-Path $env:TEMP 'dw-prove-test.vhd'
$tmp = Join-Path $env:TEMP ('dw-prove-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $tmp | Out-Null
function Diskpart($text) {
    $f = Join-Path $tmp 'dp.txt'; Set-Content $f $text -Encoding ASCII
    & diskpart.exe /s $f | Out-Null
}
try {
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'needs administrator rights' }
    Copy-Item $Exe (Join-Path $tmp 'DW.dll')
    [void][Reflection.Assembly]::LoadFrom((Join-Path $tmp 'DW.dll'))

    if (Test-Path $vhd) { Diskpart "select vdisk file=`"$vhd`"`r`ndetach vdisk"; Remove-Item $vhd -Force }
    Diskpart "create vdisk file=`"$vhd`" maximum=64 type=expandable`r`nattach vdisk"
    Start-Sleep 3
    $disk = Get-Disk | Where-Object { $_.Location -eq $vhd }
    if (-not $disk) { throw 'could not find the virtual disk' }
    # never go on unless this is exactly the 64 MB virtual disk that was just made
    if ($disk.Size -ne 64MB -or $disk.BusType -ne 'File Backed Virtual') { throw "the disk found is not the test disk ($($disk.Size) bytes, $($disk.BusType))" }
    $n = [string]$disk.Number
    L "test disk is number $n"

    $err = $null
    $dev = [DriveWatch.RawDisk]::Open($n, $true, [ref]$err)
    Check "opens for writing" ($null -ne $dev)
    Check "knows its size" ($dev.Size -eq 64MB)
    Check "knows its sector size" ($dev.SectorSize -eq 512 -or $dev.SectorSize -eq 4096)

    # fill it with a pattern, so a write that did not happen would show up
    $raw = [Runtime.InteropServices.Marshal]::AllocHGlobal(1MB + 4096)
    $buf = [IntPtr]::new(([long]$raw + 4095) -band (-bnot 4095L))
    $pat = New-Object byte[] 1MB; for ($i = 0; $i -lt $pat.Length; $i++) { $pat[$i] = 0xAA }
    [Runtime.InteropServices.Marshal]::Copy($pat, 0, $buf, 1MB)
    $ok = $true; for ($o = 0L; $o -lt $dev.Size; $o += 1MB) { if (-not $dev.Write($o, $buf, 1MB)) { $ok = $false } }
    Check "can write a pattern to every megabyte" $ok

    # Write-Prove, 16 MB at a time
    $cursor = 0L; $slices = 0; $bad = 0L; $stopped = $null
    while ($cursor -lt $dev.Size) {
        $run = New-Object DriveWatch.ProveRun
        $run.Write = $true; $run.Start = $cursor; $run.Cursor = $cursor
        [DriveWatch.Prover]::Run($dev, $run, 16MB, $null, $null, 60)
        $cursor = $run.Cursor; $slices++; $bad += $run.BadBytes
        if ($run.Stopped) { $stopped = $run.Stopped; break }
        if ($slices -eq 1) {
            Check "after slice 1, the first 16 MB is zero and the rest still has the pattern" ($cursor -eq 16MB)
            [void]$dev.Read(0, $buf, 1MB); $a = [Runtime.InteropServices.Marshal]::ReadByte($buf, 12345)
            [void]$dev.Read(20MB, $buf, 1MB); $b = [Runtime.InteropServices.Marshal]::ReadByte($buf, 12345)
            Check "  (first part $a, later part $b)" ($a -eq 0 -and $b -eq 0xAA)
        }
    }
    Check "Write-Prove finished all 4 slices with nothing bad and nothing stopped" ($slices -eq 4 -and $bad -eq 0 -and -not $stopped)

    # now everything must be zero, by reading it independently
    $allZero = $true
    for ($o = 0L; $o -lt $dev.Size; $o += 1MB) {
        [void]$dev.Read($o, $buf, 1MB)
        [Runtime.InteropServices.Marshal]::Copy($buf, $pat, 0, 1MB)
        foreach ($b in $pat) { if ($b -ne 0) { $allZero = $false; break } }
        if (-not $allZero) { break }
    }
    Check "every byte of the disk reads back as zero" $allZero
    $dev.Dispose()

    # Read-Prove on a read-only handle
    $dev = [DriveWatch.RawDisk]::Open($n, $false, [ref]$err)
    $run = New-Object DriveWatch.ProveRun
    [DriveWatch.Prover]::Run($dev, $run, 0, $null, $null, 60)
    $run2 = New-Object DriveWatch.ProveRun; $run2.Write = $false
    [DriveWatch.Prover]::Run($dev, $run2, $dev.Size, $null, $null, 60)
    Check "Read-Prove reads the whole disk, nothing bad" ($run2.Cursor -eq $dev.Size -and $run2.BadBytes -eq 0 -and -not $run2.Stopped -and $run2.ReadMBps -gt 0)

    # a write through a read-only handle must be refused cleanly, not counted as bad sectors
    $run3 = New-Object DriveWatch.ProveRun; $run3.Write = $true
    [DriveWatch.Prover]::Run($dev, $run3, 4MB, $null, $null, 60)
    Check "Write-Prove on a read-only handle stops at once and says why" ($run3.Stopped -and $run3.Cursor -eq 0 -and $run3.BadBytes -eq 0)
    L "  that message was: $($run3.Stopped)"
    $dev.Dispose()
    [Runtime.InteropServices.Marshal]::FreeHGlobal($raw)
}
catch { L "ERROR $($_.Exception.Message)"; $fail++ }
finally {
    try { Diskpart "select vdisk file=`"$vhd`"`r`ndetach vdisk" } catch { }
    try { if (Test-Path $vhd) { Remove-Item $vhd -Force } } catch { }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
if ($fail) { L "$fail check(s) FAILED" } else { L "all checks passed" }
L "done"

