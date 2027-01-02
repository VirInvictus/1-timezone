# 1-timezone

> **Status: stable.** Bug reports welcome.

Current release: [v1.2.0](https://github.com/VirInvictus/1-timezone/releases/tag/v1.2.0).

A tiny [KOReader](https://koreader.rocks) user patch that forces a correct timezone inside the KOReader process. It fixes a wrong footer clock, a "Synchronize time" that never seems to help, and AutoWarmth picking up a nonsense timezone, on devices that run KOReader **without the vendor reader framework**.

Ships with a default of Eastern Time (`America/Toronto`). Choose your timezone from KOReader's **Time and date** menu. KOReader keeps your choice across patch updates.

## The problem it solves

When KOReader runs standalone, without the device maker's reading app around it (the common case on a jailbroken Kindle that boots straight into KOReader), nothing exports a `TZ` to the process. The base system then resolves `os.date()` against whatever `/etc/localtime` happens to be. On many devices that is not your real zone but a **Local Mean Time** entry, which produces a fractional-hour offset like `-4:56`.

The symptoms all trace back to that one cause:

- **The footer clock is off**, typically by around an hour, sometimes an odd number of minutes.
- **"Synchronize time" does not fix it.** NTP sync corrects the absolute instant (UTC). The wrong part is the *offset* the device applies for display, which sync never touches, so the clock snaps right back.
- **AutoWarmth stores a strange timezone.** Its `getTimezoneOffset()` just asks the OS for `localtime - UTC`, so it faithfully records the bogus offset (for example `-4.9333`), and the warm-light schedule ends up shifted from real local time.

## What it does

The patch sets the POSIX `TZ` environment variable inside the KOReader process and calls `tzset()`. It runs after the startup time banner in `crash.log` and before KOReader loads its settings, UI, and plugins. The footer clock and AutoWarmth can then use the configured local time, with daylight saving handled automatically.

It only touches the KOReader process. The vendor OS clock and its own settings are left alone, so nothing changes if you ever boot back into the stock reader.

## Requirements

- KOReader on a device where you can drop files into `koreader/patches/` (Kindle, Kobo, PocketBook, reMarkable, Android, and so on). Android F-Droid builds disable user patches.
- A build with the FFI POSIX header available (standard on all the above). The patch uses `setenv` from `ffi/posix_h` plus a one-line `tzset` declaration.

This is aimed at framework-less installs, but it is harmless anywhere: if a correct `TZ` is already in effect, setting the same value again is a no-op.

## Installation

1. Copy `1-timezone.lua` into your `koreader/patches/` directory. Create the directory if it is missing.
   - **Keep the `1-` filename prefix.** KOReader uses it to run the patch early in startup.
2. Restart KOReader to load the patch.
3. Open **Settings → Device → Time and date → Time zone**, choose your timezone, and restart KOReader again to apply it.

When upgrading from v1.0.1 or earlier, copy your POSIX timezone rule into `koreader/settings/timezone.txt` before replacing the old patch. If your inline value is an IANA name or another device-specific value, carry the `local TZ` line into the new patch.

## Configuration

The picker works offline in the file browser and the reader:

- **City or region** groups 418 locations from IANA tzdb 2026f. Browse by region or search by city, country, IANA name, or an older name. A location follows the daylight-saving rules in the bundled database.
- **Fixed UTC offset** offers UTC and offsets from UTC−12:00 to UTC+14:00 in 15-minute steps. The offset stays the same throughout the year.
- **Use device time zone** lets KOReader inherit its launch timezone.
- **Reset to patch default** restores the `local TZ` line inside `1-timezone.lua`. It defaults to Toronto's rule.
- **Custom POSIX rule** accepts a rule such as `EST5EDT,M3.2.0,M11.1.0`.

The picker saves to `koreader/settings/timezone.txt`. An existing POSIX rule in that file still works. If KOReader cannot read or apply the saved choice, the patch logs a warning and uses the inline rule.

### POSIX examples

The value is a POSIX `TZ` string: `STDoffset[DST[offset][,startrule,endrule]]`. The offset sign is inverted from UTC, so zones west of UTC are positive. The `,M<month>.<week>.<day>` rules encode the daylight-saving switchover, so DST flips automatically twice a year with no further edits.

| Zone | `TZ` value |
| --- | --- |
| America/Toronto (Eastern) | `EST5EDT,M3.2.0,M11.1.0` (shipped default) |
| America/Chicago (Central) | `CST6CDT,M3.2.0,M11.1.0` |
| America/Denver (Mountain) | `MST7MDT,M3.2.0,M11.1.0` |
| America/Los_Angeles (Pacific) | `PST8PDT,M3.2.0,M11.1.0` |
| Europe/London | `GMT0BST,M3.5.0/1,M10.5.0` |
| Europe/Berlin (Central Europe) | `CET-1CEST,M3.5.0,M10.5.0/3` |
| Fixed offset, no DST (example UTC-5) | `EST5` |

On Linux with tzdata installed, run `tail -n 1 /usr/share/zoneinfo/Area/Location`, replacing `Area/Location` with your IANA zone, for example `America/Toronto`. TZif v2 and newer files can store the POSIX rules in a text footer. If the footer is empty, use the rules above to write a POSIX string.

## Verifying it worked

After a full restart:

- The footer clock matches a known-good clock (your phone).
- If you use AutoWarmth, check the sunrise and sunset times under **Sun position information** against your local times. The saved `autowarmth_timezone` in `settings.reader.lua` can lag behind the offset AutoWarmth uses for calculations. Re-save **Coordinates** in AutoWarmth’s **Location settings** to refresh it.

Check `koreader/crash.log` for the `1-timezone: TZ=` line. It reports the applied rule, local time and UTC offset. The opening `[*] Current time:` line uses the timezone in effect before the patch runs. If neither a timezone line nor a patch error appears, confirm the patch has the `1-` prefix and sits directly in `koreader/patches/`.

## How it works

```lua
local ffi = require("ffi")
require("ffi/posix_h")            -- provides setenv()
ffi.cdef[[ void tzset(void); ]]
assert(ffi.C.setenv("TZ", TZ, 1) == 0,
    "1-timezone: could not set the TZ environment variable")
ffi.C.tzset()
```

The patch checks that `TZ` is a non-blank string without NUL bytes before passing it to `setenv()`. If validation or `setenv()` fails, KOReader logs the Lua error and continues starting up. On success, `tzset()` makes libc reload the timezone after the banner's earlier call to `os.date()`. KOReader's `ffi/posix_h` declares `setenv()` and the patch declares `tzset()`.

The patch applies the saved timezone before the UI loads and adds its menu after KOReader initializes the UI. For a named location it extracts a bundled TZif file into the settings directory and checks representative offsets and abbreviations after applying it. It can also use native timezone data when libc resolves the selected zone with matching results.

### Updating the bundled timezone data

Unpack the chosen [IANA tzdb release](https://www.iana.org/time-zones), then run `python3 tools/generate-timezones.py /path/to/tzdata` with Python 3.11+ and `zic`. Review the generated catalog, update the version and location count in this README, and run `luajit test/harness.lua`. Update the named-zone fixtures when the new data changes their expected offsets.

## On the site

The [1-timezone entry](https://virinvictus.github.io/codex/1-timezone/) in the Vir Invictus software catalogue.

## License

Licensed under the **GNU Affero General Public License v3.0** (AGPL-3.0), matching KOReader, on which this patch depends. See [`LICENSE`](LICENSE) for the full text.

### support

if any of this is useful to you and you'd like to chip in:

- liberapay · [liberapay.com/bdkl](https://liberapay.com/bdkl/)
- bitcoin
  ```
  bc1qkge6zr45tzqfwfmvma2ylumt6mg7wlwmhr05yv
  ```
