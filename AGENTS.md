# AGENTS.md

Guidance for any coding agent working in this repo.

## What this is

A single-file KOReader user patch (`1-timezone.lua`) that forces a correct
POSIX `TZ` inside the KOReader process on framework-less installs, where
nothing else sets the timezone. Public, complete, deliberately one file.

## Conventions

- One file. Behavior belongs in `1-timezone.lua`; keep it that way.
- The version lives in the patch header comment (the single source for
  the version); keep header and README in step.
- The KOReader Lua dialect and the device workflow (SSH deploy on port
  2222, no SFTP, crash.log first, restart on device) are documented by
  the sibling patch:
  `~/.gitrepos/2-kobo-style-sleepscreen-banner-prettified/AGENTS.md`.

## Release flow

Commit and push verified work (the standing push grant in the global
file; force-pushes still need approval). Tag a release as annotated
`vX.Y.Z` at the release commit; once a `patchnotes.md` exists, its entry
verbatim is the tag message (`--cleanup=verbatim`; the full tag procedure
lives in `~/.zcode/AGENTS.md`). There is no CI; the gate is a device or
emulator run.
