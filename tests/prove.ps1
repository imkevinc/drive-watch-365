# Checks Read-Prove / Write-Prove against pretend drives (nothing touches a real drive).
# Run after build.cmd:  powershell -ExecutionPolicy Bypass -File tests\prove.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$src = if ($env:DW_EXE) { $env:DW_EXE } else { Join-Path $root 'dist\DriveWatch365.exe' }
# a private copy, so the real program (which may be running) is never locked
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('dw-prove-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $tmp | Out-Null
$exe = Join-Path $tmp 'DriveWatchBuild.dll'   # (a .dll name, so it can be referenced)
Copy-Item $src $exe
[void][Reflection.Assembly]::LoadFrom($exe)

Add-Type -ReferencedAssemblies $exe, 'System.Core' -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using DriveWatch;

// A pretend drive kept in memory. Sector numbers are 512-byte sectors.
public class FakeDisk : IBlockDevice
{
    public byte[] Data;
    public HashSet<long> Unreadable = new HashSet<long>();   // pending: cannot be read until written over
    public HashSet<long> Dead = new HashSet<long>();         // can be neither read nor written
    public HashSet<long> Flaky = new HashSet<long>();        // writes fine, reads back wrong
    public bool WriteProtected;
    public int GoneAfterReads = -1, GoneError = 55;
    public int ReadCalls, WriteCalls, err;
    public FakeDisk(long size) { Data = new byte[size]; for (long i = 0; i < size; i++) Data[i] = 0xAA; }
    public long Size { get { return Data.LongLength; } }
    public int SectorSize { get { return 512; } }
    public int LastError { get { return err; } }
    bool Gone() { return GoneAfterReads >= 0 && ReadCalls > GoneAfterReads; }
    public bool Read(long off, IntPtr buf, int count)
    {
        ReadCalls++;
        if (Gone()) { err = GoneError; return false; }
        for (long s = off / 512; s < (off + count) / 512; s++)
            if (Unreadable.Contains(s) || Dead.Contains(s)) { err = 1117; return false; }
        Marshal.Copy(Data, (int)off, buf, count);
        for (long s = off / 512; s < (off + count) / 512; s++)
            if (Flaky.Contains(s)) for (int i = 0; i < 512; i++) Marshal.WriteByte(buf, (int)((s - off / 512) * 512 + i), 0x55);
        return true;
    }
    public bool Write(long off, IntPtr buf, int count)
    {
        WriteCalls++;
        if (Gone()) { err = GoneError; return false; }
        if (WriteProtected) { err = 19; return false; }
        for (long s = off / 512; s < (off + count) / 512; s++)
            if (Dead.Contains(s)) { err = 1117; return false; }
        Marshal.Copy(buf, Data, (int)off, count);
        for (long s = off / 512; s < (off + count) / 512; s++) Unreadable.Remove(s);
        return true;
    }
    public void Dispose() { }
    public bool AllZero() { foreach (byte b in Data) if (b != 0) return false; return true; }
}
'@

$fail = 0
function Check($name, $ok) {
    if ($ok) { "ok    $name" } else { "FAIL  $name"; $script:fail++ }
}
$MiB = 1MB
function Run-Prove($disk, [bool]$write, [long]$start = 0, [long]$budget = 0, $cancel = $null) {
    $run = New-Object DriveWatch.ProveRun
    $run.Write = $write; $run.Start = $start; $run.Cursor = $start
    if ($budget -le 0) { $budget = $disk.Size }
    $c = $null; if ($cancel) { $c = [Func[bool]]$cancel }
    [DriveWatch.Prover]::Run($disk, $run, $budget, $c, $null, 60)
    return $run
}
function Pair($run, $i) { @($run.Bad[2 * $i], $run.Bad[2 * $i + 1]) }

# ---- a clean drive
$d = New-Object FakeDisk (5 * $MiB)
$r = Run-Prove $d $true
Check "write: whole drive done, none bad" ($r.Cursor -eq $d.Size -and $r.BadBytes -eq 0 -and $r.Bad.Count -eq 0 -and $null -eq $r.Stopped)
Check "write: every byte is now zero" $d.AllZero()
Check "write: the speeds are measured" ($r.WriteMBps -gt 0 -and $r.ReadMBps -gt 0)

$d = New-Object FakeDisk (5 * $MiB)
$r = Run-Prove $d $false
Check "read: changes nothing on the drive" ($d.WriteCalls -eq 0 -and $d.Data[0] -eq 0xAA)

# ---- bad spots (4 KB blocks; 8 sectors each)
$d = New-Object FakeDisk (5 * $MiB)
$at = ($MiB + 8192) / 512; 0..7 | ForEach-Object { [void]$d.Unreadable.Add($at + $_) }
$r = Run-Prove $d $false
$p = Pair $r 0
Check "read: one unreadable block found, at the right place" ($r.Bad.Count -eq 2 -and $p[0] -eq ($MiB + 8192) -and $p[1] -eq 4096 -and $r.BadSectors -eq 8)

$d = New-Object FakeDisk (5 * $MiB)
$at = ($MiB + 8192) / 512; 0..15 | ForEach-Object { [void]$d.Unreadable.Add($at + $_) }
$r = Run-Prove $d $false
$p = Pair $r 0
Check "read: two touching blocks become one range of 8 KB" ($r.Bad.Count -eq 2 -and $p[1] -eq 8192 -and $r.BadSectors -eq 16)

$d = New-Object FakeDisk (5 * $MiB)
[void]$d.Unreadable.Add(100); [void]$d.Unreadable.Add(5000); [void]$d.Unreadable.Add(9000)
$r = Run-Prove $d $false
Check "read: a single bad sector in each of three places = three blocks" ($r.Bad.Count -eq 6 -and $r.BadSectors -eq 24)

# ---- writing repairs a pending sector; a dead one stays bad; a flaky one is caught
$d = New-Object FakeDisk (5 * $MiB)
0..7 | ForEach-Object { [void]$d.Unreadable.Add(2048 + $_) }
$r = Run-Prove $d $true
Check "write: a pending block is repaired by being written, so none bad" ($r.BadBytes -eq 0 -and $d.Unreadable.Count -eq 0)

$d = New-Object FakeDisk (5 * $MiB)
0..7 | ForEach-Object { [void]$d.Dead.Add(4096 + $_) }
$r = Run-Prove $d $true
Check "write: a dead block is counted once (not for the write and again for the read)" ($r.BadBytes -eq 4096 -and $r.BadSectors -eq 8)

$d = New-Object FakeDisk (5 * $MiB)
0..7 | ForEach-Object { [void]$d.Flaky.Add(6000 + $_) }
$r = Run-Prove $d $true
Check "write: a block that reads back wrong is caught" ($r.BadBytes -eq 4096)

# ---- slices
$d = New-Object FakeDisk (5 * $MiB)
$r1 = Run-Prove $d $true 0 (2 * $MiB)
Check "slice 1: stops after 2 MB" ($r1.Cursor -eq 2 * $MiB -and $null -eq $r1.Stopped -and $d.Data[2 * $MiB - 1] -eq 0 -and $d.Data[2 * $MiB] -eq 0xAA)
$r2 = Run-Prove $d $true $r1.Cursor (2 * $MiB)
Check "slice 2: picks up where slice 1 stopped" ($r2.Start -eq 2 * $MiB -and $r2.Cursor -eq 4 * $MiB)
$r3 = Run-Prove $d $true $r2.Cursor (2 * $MiB)
Check "slice 3: ends at the end of the drive" ($r3.Cursor -eq $d.Size -and $r3.Total -eq $d.Size -and $d.AllZero())

# ---- stopping part way, then carrying on
$d = New-Object FakeDisk (5 * $MiB)
$n = 0
$r1 = Run-Prove $d $true 0 0 { $script:n++; $script:n -gt 2 }
Check "stop: the run says it was stopped, and not at the start or the end" ($r1.Stopped -eq 'Stopped.' -and $r1.Cursor -gt 0 -and $r1.Cursor -lt $d.Size)
$r2 = Run-Prove $d $true $r1.Cursor
Check "stop: the next run finishes the drive" ($r2.Cursor -eq $d.Size -and $d.AllZero())

# ---- the drive goes away, or is write-protected
$d = New-Object FakeDisk (5 * $MiB); $d.GoneAfterReads = 3
$r = Run-Prove $d $false
Check "gone: stops, says so, and does not count the unread part as bad" ($null -ne $r.Stopped -and $r.Stopped -like '*stopped answering*' -and $r.BadBytes -eq 0 -and $r.Cursor -lt $d.Size)

$d = New-Object FakeDisk (5 * $MiB); $d.GoneAfterReads = 3; $d.GoneError = 0
$r = Run-Prove $d $false
Check "gone, with no error number: the chunk fails all through and so does sector 0, so it still stops" ($r.Stopped -like '*stopped answering*' -and $r.BadBytes -eq 0)

$d = New-Object FakeDisk (5 * $MiB); $d.WriteProtected = $true
$r = Run-Prove $d $true
Check "write-protected: stops at once, nothing counted as bad" ($r.Stopped -like '*write-protected*' -and $r.Cursor -eq 0 -and $r.BadBytes -eq 0)

$d = New-Object FakeDisk (5 * $MiB)
4096..6143 | ForEach-Object { [void]$d.Dead.Add($_) }   # all of the third megabyte
$r = Run-Prove $d $true
Check "a whole megabyte dead but the drive still answers: counted, run carries on" ($r.BadBytes -eq $MiB -and $r.Cursor -eq $d.Size -and $null -eq $r.Stopped)

# ---- the plan
function Plan($size, $pct) { [DriveWatch.ProvePlan]::Describe([long]$size, [double]$pct) }
Check "suggestion: 1 TB is 30%" ([DriveWatch.ProvePlan]::DefaultPercent([long]1e12) -eq 30)
Check "suggestion: a 4 TB drive is 7.5%" ([DriveWatch.ProvePlan]::DefaultPercent(4000787030016) -eq 7.5)
Check "suggestion: a small drive is the whole thing" ([DriveWatch.ProvePlan]::DefaultPercent([long]200e9) -eq 100)
Check "10% is 10 runs" ([DriveWatch.ProvePlan]::Runs([long]1e12, 10) -eq 10)
Check "20% is 5 runs" ([DriveWatch.ProvePlan]::Runs([long]1e12, 20) -eq 5)
Check "30% of 1 TB is 4 runs" ([DriveWatch.ProvePlan]::Runs([long]1e12, 30) -eq 4)
Check "10% of an odd-sized drive is still 10 runs" ([DriveWatch.ProvePlan]::Runs(4000787030016, 10) -eq 10)
Check "plan text, 1 TB at 30%" ((Plan 1e12 30) -eq "4 runs: 3 $([char]0xD7) 300 GB + 1 $([char]0xD7) 100 GB")
Check "plan text, 4 TB at 7.5%" ((Plan 4000787030016 7.5) -eq "14 runs: 13 $([char]0xD7) 300 GB + 1 $([char]0xD7) 100 GB")
Check "plan text, equal runs" ((Plan 1e12 50) -eq "2 runs of 500 GB")
Check "plan text, the whole drive" ((Plan 1e12 100) -eq "1 run: the whole drive (1 TB)")

# ---- the schedule
$P = [DriveWatch.ProvePlan]
function T($s) { [datetime]::ParseExact($s, 'yyyy-MM-dd HH:mm', $null) }
Check "first run: before the time today -> today" ($P::FirstRun((T '2026-12-06 01:00'), '02:00') -eq (T '2026-12-06 02:00'))
Check "first run: after the time today -> tomorrow" ($P::FirstRun((T '2026-12-06 10:00'), '02:00') -eq (T '2026-12-07 02:00'))
Check "after a run: next slot, every day" ($P::After((T '2026-12-06 02:00'), 1, (T '2026-12-06 04:00')) -eq (T '2026-12-07 02:00'))
Check "after a run: every 3 days" ($P::After((T '2026-12-06 02:00'), 3, (T '2026-12-06 04:00')) -eq (T '2026-12-09 02:00'))
Check "PC was off for 4 days: ONE catch-up, then the next slot after now" ($P::After((T '2026-12-06 02:00'), 1, (T '2026-12-10 14:00')) -eq (T '2026-12-11 02:00'))
Check "PC was off, every 3 days: keeps its rhythm" ($P::After((T '2026-12-06 02:00'), 3, (T '2026-12-10 14:00')) -eq (T '2026-12-12 02:00'))
Check "a nonsense time falls back to 02:00" ($P::ParseAt('banana') -eq [TimeSpan]::FromHours(2))

# ---- the rules about which drive may be touched
function Info($bus, $letters = '', $parts = 0, $boot = $false, $matches = 1) {
    $i = New-Object DriveWatch.DiskInfo
    $i.Matches = $matches; $i.Partitions = $parts; $i.Boot = $boot
    if ($matches -ge 1) { $dd = New-Object DriveWatch.Drive; $dd.Bus = $bus; $dd.Letters = $letters; $i.D = $dd }
    return $i
}
$G = [DriveWatch.ProveGuard]
Check "guard: a USB drive is refused, and told to plug in directly" ((($G::Check($false, $false, $false, (Info 'USB'), 'C:')) -like '*USB*') -and (($G::Check($false, $false, $false, (Info 'USB'), 'C:')) -like '*straight into the PC*'))
Check "guard: a USB drive is refused for writing too" ($null -ne $G::Check($true, $true, $false, (Info 'USB'), 'C:'))
Check "guard: a SATA drive may be read" ($null -eq $G::Check($false, $false, $false, (Info 'SATA' 'J:' 1), 'C:'))
Check "guard: an NVMe drive may be read" ($null -eq $G::Check($false, $false, $false, (Info 'NVMe'), 'C:'))
Check "guard: a drive of unknown connection is refused" ($null -ne $G::Check($false, $false, $false, (Info ''), 'C:'))
Check "guard: not connected" ((($G::Check($false, $false, $false, (Info 'SATA' '' 0 $false 0), 'C:')) -like '*not connected*'))
Check "guard: two identical drives are refused" ((($G::Check($false, $false, $false, (Info 'SATA' '' 0 $false 2), 'C:')) -like '*exactly alike*'))
Check "guard: writing needs the person's confirmation" ((($G::Check($true, $false, $false, (Info 'SATA'), 'C:')) -like '*not been confirmed*'))
Check "guard: a blank, confirmed SATA drive may be written" ($null -eq $G::Check($true, $true, $false, (Info 'SATA'), 'C:'))
Check "guard: writing is refused once a partition has appeared" ((($G::Check($true, $true, $false, (Info 'SATA' '' 1), 'C:')) -like '*partition*'))
Check "guard: writing is refused once a drive letter has appeared" ((($G::Check($true, $true, $false, (Info 'SATA' 'K:' 0), 'C:')) -like '*drive letter*'))
Check "guard: ...but those are allowed at the moment of the person's confirmation" ($null -eq $G::Check($true, $true, $true, (Info 'SATA' 'K:' 1), 'C:'))
Check "guard: the boot drive is never written, even at confirmation" ((($G::Check($true, $true, $true, (Info 'SATA' '' 1 $true), 'C:')) -like '*starts from*'))
Check "guard: the system drive letter is never written" ((($G::Check($true, $true, $true, (Info 'SATA' 'C: D:' 1), 'C:')) -like '*starts from*'))
Check "guard: D: is not mistaken for C:" ($null -eq $G::Check($true, $true, $true, (Info 'SATA' 'D:' 1), 'C:'))

# ---- the record and what it says
$ps = New-Object DriveWatch.ProveState
Check "alerts: not quiet when off" (-not $ps.Quiet([datetime]::Now))
$ps.Mode = 'write'; $ps.Cursor = 1
Check "alerts: quiet while a pass is under way" $ps.Quiet([datetime]::Now)
$ps.Cursor = 0; $ps.LastRun = [datetime]::Now.AddHours(-2).ToString('yyyy-MM-ddTHH:mm:ss')
Check "alerts: still quiet a couple of hours after a run" $ps.Quiet([datetime]::Now)
$ps.LastRun = [datetime]::Now.AddDays(-3).ToString('yyyy-MM-ddTHH:mm:ss')
Check "alerts: not quiet three days after" (-not $ps.Quiet([datetime]::Now))

function Pass($n, $mode, $start, $end, $bad, $rb = -1, $ra = -1, $pb = -1, $pa = -1) {
    $x = New-Object DriveWatch.ProvePass
    $x.Number = $n; $x.Mode = $mode; $x.Started = $start; $x.Finished = $end; $x.Runs = 14; $x.Bad = $bad
    $x.ReallocBefore = $rb; $x.ReallocAfter = $ra; $x.PendingBefore = $pb; $x.PendingAfter = $pa
    return $x
}
$ps = New-Object DriveWatch.ProveState
[void]$ps.Passes.Add((Pass 1 'write' '2026-01-01T02:00:00' '2026-01-14T06:00:00' 12))
[void]$ps.Passes.Add((Pass 2 'write' '2026-01-15T02:00:00' '2026-01-28T06:00:00' 0))
[void]$ps.Passes.Add((Pass 3 'write' '2026-02-01T02:00:00' '2026-02-11T06:00:00' 0))
$s = [DriveWatch.ProvePlan]::Summaries($ps)
Check "summary: says how many times and over how many days, and nothing more" ($s.Count -eq 1 -and $s[0] -eq 'Full write completed 3 times over 41 days.')
$ps2 = New-Object DriveWatch.ProveState
[void]$ps2.Passes.Add((Pass 1 'read' '2026-01-01T02:00:00' '2026-01-03T06:00:00' 5))
Check "summary: one pass says 'once'" (([DriveWatch.ProvePlan]::Summaries($ps2))[0] -like 'Full read completed once over 2 days.')
$line = [DriveWatch.ProvePlan]::PassLine((Pass 3 'write' '2026-02-01T02:00:00' '2026-02-11T06:00:00' 0 1440 1452 264 0), (Pass 2 'write' '2026-01-15T02:00:00' '2026-01-28T06:00:00' 7))
Check "pass line: plain numbers, before and after, no verdict" ($line -like '*0 sectors could not be written*(pass 2: 7)*Reallocated 1,440*1,452*+12*Pending 264*0*')
Check "pass line: nothing alarming when nothing is pending" ($line -notlike '*still waiting*')
$line2 = [DriveWatch.ProvePlan]::PassLine((Pass 1 'write' '2026-01-01T02:00:00' '2026-01-02T06:00:00' 0 10 10 40 40), $null)
Check "pass line: pending left after a full write is stated as a fact" ($line2 -like '*40 sectors were still waiting to be remapped after the full write*')
$m = [DriveWatch.ProvePlan]::MergeBad(([long[]](0, 4096)), ([long[]](4096, 4096, 20000, 4096)))
Check "ranges that touch are joined, others kept" ($m.Count -eq 4 -and $m[1] -eq 8192 -and $m[2] -eq 20000)

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { "$fail check(s) FAILED"; exit 1 } else { "all checks passed" }



