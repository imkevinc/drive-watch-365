# Changelog

## 1.3.0

- **Read-Prove and Write-Prove**, in a collapsible "Prove this drive" group at the bottom of each drive's
  health window (closed until you open it, and it stays the way you left it).
  - **Read-Prove** reads every sector and counts the ones that cannot be read. It changes nothing.
  - **Write-Prove** erases the drive, writes zeros to every sector, reads them back and counts the sectors
    that fail. A write is what makes a drive deal with a "pending" sector (repair it or swap it out), so this
    finds more than a read can, and the drive's own reallocated and pending counters show what happened.
  - Works in slices: you choose a percent of the drive per run (it shows "14 runs: 13 x 300 GB + 1 x 100 GB",
    and suggests about 300 GB) and how often, every N days at a time of day. Each run picks up where the last
    stopped, so a big drive takes many days. A PC that was off catches up once, not once per missed day.
  - Reports facts only: each finished pass with its dates, runs, failed sectors and the change since the
    pass before, the drive's own counters before and after, and a plain line such as "Full write completed
    3 times over 41 days." It does not say what that means.
  - Safety: it refuses a drive that is in a USB dock, enclosure or stick, the drive Windows starts from, and
    a Write-Prove drive that has gained a partition or drive letter since it was erased. Write-Prove asks
    you to type the drive's serial number first, then removes the partitions with Windows' own disk tool.
    Every run looks the drive up again first and checks it is still the same one.
  - While a prove is under way the drive's own counters climb because of it. Those rises are still written
    to the problem history, labelled "during Write-Prove", but with no pop-up or sound.
  - Shows how fast the drive wrote and read back on the last run.
- **A drive moved out of a dock keeps its name and history.** A drive that was in a USB dock (so it was known by
  its real model and serial since 1.2) and is then plugged in directly used to look like a new drive.
  Now its record carries over.
- New `--snap-prove out.png` command line option for the screenshot, `tests\prove.ps1` (pretend drives with bad
  sectors, a dying drive, write protection, schedules, safety checks) and `tests\prove-vhd.ps1` (the real
  disk code against a throwaway virtual disk).

## 1.2.0

- **Full health data from drives in USB docks and enclosures.** The drive is asked directly through the
  bridge (SAT), read-only, with nothing extra to install: reallocated, pending and uncorrectable sectors,
  the whole attribute table, and the real model and serial of the drive inside the dock.
- Windows' own count of uncorrected read errors is kept as its own series, with the history it already had.
- A dock that misses one check keeps showing the last full reading.
- Large totals (100+ reallocated, or pending at or above the red threshold) are never shown as green.

## 1.1.0

- **A chart for each bad-sector and error count**: a bar on each day new ones appeared, marks for every
  day checked, and a caption saying between which two checks they were found.
- **Alerts cool down by themselves**: red drops to yellow after 7 quiet days, yellow to green after 60.
  The health window says on which date.
- **Settings window**: how big or how repeated a rise has to be for red, the cool-down times, temperature
  warnings, and how often to check (once a day, or as often as hourly).
- Readings now carry the time they were taken, and two years of them are kept (was 180 days). Existing
  history is converted automatically.
- USB drives that only give Windows' counters now call that number "uncorrected read errors", and no
  longer show an SSD life figure.
- A one-off pending sector that never changes now goes green after the same quiet period.

## 1.0.0

First public release.

- Lists every drive Windows can see, with a 30-day strip of day squares per drive.
- Checks at every login, once a day, and on demand. After a reboot it looks again a few times
  before raising the alarm, because drives can be slow to appear.
- Tells you when a drive goes missing; **I removed it** tells the app you pulled one on purpose.
- Permanent **problem history**: one record per disappearance (not one per day), with how long the
  drive was gone, repeat-trouble tags, slow-to-appear drives, and health changes.
- **Drive health** (SMART) with a one-time admin startup task: temperature, power-on time, bad-sector
  counts, SSD life, the full attribute table, and daily trends. Judged by how numbers move, not
  just whether they are zero.
- Nicknames and notes for each drive.
- System tray icon (green / amber / red), single instance, optional start with Windows.
- `--demo` mode with made-up drives, used for the screenshots.
