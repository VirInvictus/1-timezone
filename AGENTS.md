# AGENTS.md

Guidance for any coding agent working in this repo.

## What this is

A single-file KOReader user patch (`1-timezone.lua`) that forces a correct
POSIX `TZ` inside the KOReader process on framework-less installs, where
nothing else sets the timezone. Public, complete, deliberately one file.

## Conventions

- One file. Behavior belongs in `1-timezone.lua`; keep it that way.
- The `Version:` comment in the patch header is the source for the
  release version. Mirror it in the README's current release link.
- The KOReader Lua dialect and the device workflow (SSH deploy on port
  2222, no SFTP, crash.log first, restart on device) are documented by
  the sibling patch:
  `~/.gitrepos/2-kobo-style-sleepscreen-banner-prettified/AGENTS.md`.

## Early patch invariants

- KOReader prints the startup time with `os.date()` before it loads
  `1-` patches. Call `tzset()` after a successful `setenv()` to
  refresh libc's timezone for later calls.
- `G_reader_settings` and `UIManager` initialize later. KOReader
  catches Lua errors from early patches and logs them to `crash.log`
  without showing an error popup.
- Read the saved choice through `datastorage` during early startup.
  Register the picker in the late patch phase, after Bidi and UIManager
  initialize but before either menu is instantiated.
- Validate the configured value before calling FFI. LuaJIT passes a
  Lua `nil` pointer argument as C `NULL`, which can crash inside
  `setenv()` before KOReader can catch a Lua error.

## Testing

Run `luac -p 1-timezone.lua` and `luajit test/harness.lua` from the
repository root on Linux with tzdata. The harness exercises real libc
for POSIX rules, fixed offsets, and bundled named zones without native
zoneinfo. It uses a stub for rejected input and `setenv()` failure.
GitHub Actions runs both checks in `harness.yml`.

## Release flow

Commit and push verified work. Verify the workflow and a KOReader device
or emulator run for the release commit before tagging it. Use an
annotated `vX.Y.Z` tag with the corresponding `patchnotes.md` entry
verbatim as its message (`--cleanup=verbatim`). Follow the tag procedure
in `~/.zcode/AGENTS.md` and attach `1-timezone.lua` to the GitHub Release.
