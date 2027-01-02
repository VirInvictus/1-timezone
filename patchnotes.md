# Patch Notes

## v1.2.0 (2027-01-02): Choose a timezone in KOReader’s Time and date settings

- Add an offline time zone picker to the reader and file browser with city search, fixed UTC offsets, device time zone, reset, and custom POSIX rules.
- Bundle IANA tzdb 2026f with 418 searchable locations. Apply the saved choice during early startup and keep it across patch updates.
- Cover named and fixed offsets, seasonal and dated transitions, and preference fallback in the LuaJIT harness.

## v1.1.0 (2027-01-02): Preserve timezone settings across updates and log the active offset

- Read an optional POSIX timezone from `settings/timezone.txt` before KOReader loads its settings and plugins. Use the inline rule when the file is absent, unreadable, or invalid.
- Log the applied timezone, local time, and UTC offset after refreshing libc.
- Cover preference loading, invalid input, and startup logging in the LuaJIT harness.

## v1.0.1 (2027-01-01): Validate timezone settings and correct setup guidance

- Report missing, blank, or NUL-containing timezone values as Lua errors before calling libc. Report a failed `setenv()` call before attempting to refresh the timezone.
- Add a LuaJIT regression harness and run it on GitHub Actions. The harness checks invalid input, libc failure, documented timezone offsets, child process inheritance, and reloads.
- Correct the TZif lookup, AutoWarmth verification, and KOReader startup notes. Document how to carry forward a configured timezone when upgrading.
- Record the patch version in the Lua header and README, and document the constraints of KOReader's early patch loader.
