# Drive Watch 365

**A tray app for Windows that remembers your drives.**

If you have a pile of hard drives, you have probably had that moment after a reboot: *did they all
come up?* You can't remember how many there were a year ago. Drive Watch 365 does remember. It keeps
a record of every drive Windows can see, tells you when fewer show up than before, and keeps a
permanent log of anything that goes wrong, so a drive that drops out, comes back for a few weeks and
drops out again leaves a trail you can read.

It also reads each drive's health data (SMART: temperature, hours, bad sectors) and tracks it over
time, because one reading tells you little, but a number that keeps climbing tells you a lot.

![Main window](docs/screenshots/main.png)

*(Screenshots use made-up demo drives. Run `DriveWatch365.exe --demo` to look around with them.)*

## What it does

- **Lists every drive** with letter, size, bus (SATA / USB / NVMe), HDD or SSD, and a 30-day strip of
  squares per drive: green = showing, red = missing, amber = was missing at one check and came back,
  dark = no check that day.
- **Checks** every time it starts (at login), once a day, and when you press *Check now*. After a
  reboot, if a drive is missing it looks again three more times, 30 seconds apart, before raising the
  alarm, because drives can be slow to spin up.
- **Tells you** with a tray notification, a sound and the window popping up, but only when something
  *new* goes missing. A drive that stays gone keeps the tray icon red and gets a quiet reminder at
  startup; it doesn't nag every day.
- **I removed it** button on a missing drive: tells the app you pulled it on purpose, so it stops
  expecting it.
- **Nicknames and notes**: double-click a drive to call it "Backup 2" and note "bay 3, the loud one".
  They stick to the drive itself, not its letter.
- **Problem history** (kept forever, it is tiny): one record per problem, not one per day. A drive that
  stays gone for six months is one line ("still gone, 183 days"). Records close when the drive returns
  ("gone 18 days") or when you remove it. Repeat offenders get a "3rd problem in 90 days" tag. A drive
  that wasn't there on the first look after startup but showed up on a re-look is logged as "slow to
  appear", often an early sign of a dying drive or a bad cable.

![Problem history](docs/screenshots/history.png)

## Drive health

Press **Health** on any drive for temperature, power-on time, power cycles, SSD life left, reallocated /
pending / uncorrectable sectors, cable (CRC) errors, the full attribute table the drive reports, and
trend charts built from one reading per day.

![A drive where 16 errors turned up in one day](docs/screenshots/health-jump.png)

Each counter that has ever found something gets its own chart: **one bar on each day new ones appeared**,
with the small marks along the bottom showing every day the drive was checked. Sixteen errors found in
one go look very different from sixteen that crept in over a month. The caption gives the window in
which they were found.

It judges numbers by **how they move**, not by whether they are zero, because a small count that
holds steady for months is usually fine, and a *climbing* count is the real warning. Alerts **cool
down** on their own when nothing new shows up:

- **Red** when 8 or more new bad sectors or read errors appear within 7 days, or a count goes up on 3
  separate days within two weeks.
- Red drops to **yellow** after 7 quiet days.
- Yellow drops to **green** after 60 quiet days. A steady non-zero count is then just noted.
- A smaller rise goes straight to yellow. Cable (CRC) errors never go red. Pending sectors above zero
  stay yellow until they too have been quiet for 60 days.
- Some totals are never shown as green however long they hold steady: 100 or more reallocated sectors,
  or pending sectors at or above the red threshold (8).
- Red regardless of the clock: Windows' own failure prediction, an attribute at its failure limit, SSD
  life left 10% or less.
- Every rise is written to the problem history with the drive's name, and stays there.

All of those numbers, the temperature warnings, and how often it checks are adjustable under
**Settings**. The health window says when a red or yellow drive will cool down.

![Settings](docs/screenshots/settings.png)

### Why it needs administrator rights, and how that works

Windows only gives SMART data to programs running as administrator. Drive Watch 365 works without
admin rights (you still get the drive list, history and alerts), and shows "needs administrator
rights" where health data would be.

To get health data, press **Turn on health details**. Windows asks for permission **once**, and the app
creates a Windows scheduled task named `DriveWatch365` that starts it at login with the rights it needs
and no further prompts. Unticking **Start with Windows** removes that task again. You can also see or
delete it yourself in Task Scheduler, or from an administrator command prompt:
`schtasks /delete /tn DriveWatch365 /f`.

### Drives in USB docks and enclosures

Windows itself only gives a few counters for a USB drive. Drive Watch 365 asks the drive directly
through the bridge (SAT, "SCSI/ATA Translation", the same road CrystalDiskInfo and smartmontools take),
which usually gets the **full SMART table** and the **real model and serial of the drive inside**, so a
dock that calls everything "SSK Disk0" stops hiding what is in it. Nothing extra to install. Only read
questions are sent (identify, and read the health data); nothing is ever written to the drive.

Some bridges still refuse. Then you get Windows' basic counters (temperature, hours, uncorrected read
errors), or nothing, and the app says which.

### Proving a drive: read or write every sector

A drive only reports a bad sector when something happens to touch it. To find out how a drive really
stands, Drive Watch 365 can go over **every sector**, a slice at a time, and keep count. It lives in a
group called **Prove this drive** at the bottom of each drive's Health window. It is closed until you open
it, and stays the way you left it.

![Prove this drive](docs/screenshots/prove.png)

- **Read-Prove** reads every sector and counts the ones that cannot be read. It changes nothing on the drive.
  Counts can move up or down between read-only passes (a sector that would not read once sometimes reads
  the next time), so a small change is normal.
- **Write-Prove** **erases the drive**, writes zeros to every sector, reads them back and counts the
  sectors that fail. Writing makes a drive deal with a sector it has been unable to read (repair it, or
  swap it for a spare), so it finds more than reading does, and the drive's own reallocated and pending
  counters, shown before and after, say what the drive did. You are asked to type the serial number before
  anything is erased.
- **A slice per run.** Say what percent of the drive each run should do (it suggests about 300 GB and shows
  the plan, for example "14 runs: 13 × 300 GB + 1 × 100 GB"), and how often: every N days at a time of day.
  Each run carries on where the last stopped. If the PC was off at the time, it catches up once.
- **It reports, and does not advise.** Each finished pass is listed with its dates, the sectors that failed,
  and the change since the pass before, with a line such as "Full write completed 3 times over 41 days."
- **Where it will not run:** on a drive in a USB dock, enclosure or stick (plug it straight into the PC:
  some docks hide problems or add their own), on the drive Windows starts from, or on a Write-Prove drive that
  has had a partition or drive letter put on it since it was erased. Every run looks the drive up again
  first and checks it is still the same one. Needs administrator rights, like the health data.
- **Alerts stay quiet** for a drive that is being proved, because its own counters rise as a result. The
  rises are still written to the problem history, labelled "during Write-Prove".

## Install

1. Download `DriveWatch365-1.3.0.zip` from the [Releases](../../releases) page and unzip it anywhere.
2. Run `DriveWatch365.exe`. Tick **Start with Windows** if you want it at every login.
3. Optional: **Turn on health details** (see above).

Requires Windows 10 or 11 (it uses the .NET Framework 4.8 that comes with Windows; nothing to install).
Windows may show a blue "unknown publisher" warning the first time, because the program isn't
code-signed. The source is in this repository and builds in seconds, so you can check it or build it
yourself.

**Privacy:** it never connects to the internet. Everything it records stays on your PC in
`%APPDATA%\DriveWatch365\` (`history.json`, and `error.log` if something went wrong).

**Uninstall:** untick *Start with Windows*, exit from the tray icon, delete the program and the
`%APPDATA%\DriveWatch365` folder.

## Build from source

No installs needed. It uses the C# compiler that ships with Windows.

```
build.cmd
```

The result is `dist\DriveWatch365.exe`. `tests\rules.ps1` checks the alert and cool-down rules, `tests\prove.ps1`
checks Read-Prove and Write-Prove against pretend drives (bad sectors, a dying drive, write protection, the
schedule and the safety checks), and `tests\prove-vhd.ps1` (run as administrator) checks the real disk code
against a throwaway virtual disk it makes and removes. The whole program is one file, `DriveWatch.cs`, written for the
C# 5 compiler that Windows includes.

## Command line

| Option | What it does |
|---|---|
| `--startup` | Start hidden in the tray (what the login entry uses) |
| `--demo` | Run on made-up demo drives; nothing is read or saved |
| `--scan out.txt` | Write the list of drives it sees to a file |
| `--health out.txt` | Write everything it can read about drive health (run as administrator). Handy for bug reports |
| `--snap out.png` | Render the main window to a picture (with `--snap-history` / `--snap-health` / `--snap-prove` / `--snap-drive` / `--snap-rules` for the other windows) |

Set the environment variable `DRIVEWATCH_DATA` to a folder to keep the history somewhere other than
`%APPDATA%\DriveWatch365`.

## Honest limits

- It was built and tested on one Windows 10 PC with SATA drives and USB enclosures. NVMe drives,
  Windows 11 and other USB bridges are untested; the health reading will say plainly when it can't
  get data from a drive.
- SMART values are vendor-specific. Temperature, power-on hours and the bad-sector counts are read
  the common way and match what other tools show on the drives it was tested with, but some
  manufacturers pack extra information into those numbers.
- It watches your drives; it is not a backup. A "Health: OK" drive can still fail tomorrow.
- It doesn't repair anything or touch your data. It only reads. The one exception is Write-Prove, which
  you turn on yourself per drive, which erases the drive, and which asks for its serial number first.
- Read-Prove and Write-Prove have been tested against pretend drives and a virtual disk, not yet on
  many real ones. A drive that is already failing may get worse under a full pass; copy off anything
  that matters before using either one.

## Contributing

Bug reports and improvements are welcome. If a drive shows no health data, run `--health` as
administrator and attach the output to an issue.

## Credit

Credit: Claude (Anthropic's AI). Requested, tested and steered by imkevinc.

## License

[MIT](LICENSE). Do whatever you like with it.
