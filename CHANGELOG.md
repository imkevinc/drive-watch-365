# Changelog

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
