---
name: verify
description: Run Hitori verification (static widget/glyph/legacy/ownership rules check and optional C++ MSBuild for HitoriHeaderTool + HitoriEngine) with bounded output. Use after code/widget changes or when running /verify.
disable-model-invocation: false
---

# /verify — Static Rules & C++ Build Verification

Run `Tools/Agent/code-rules-check.ps1` and `Tools/Agent/build-verify.ps1` instead of ad-hoc multi-step checks.

## Arguments
- `$ARGUMENTS`: Optional flags mapped to `build-verify.ps1`:
  - Default (empty): `-Mode auto` (runs static rules; runs MSBuild only if `Source/` files changed).
  - `static`: `-Mode static` (Lua/widget/glyph/legacy/ownership rules only).
  - `build`: `-Mode build` (always run `HitoriHeaderTool` + `HitoriEngine` MSBuild `Debug|x64`).
  - `all`: `-Mode all` (static rules + C++ MSBuild).

## Steps

1. Execute the verification wrapper (single command):
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/build-verify.ps1 -Mode auto
   ```
   (Adjust `-Mode` based on `$ARGUMENTS` and task scope.)

2. Inspect the structured summary lines (`CODE_RULES`, `VIOLATIONS`, `WIDGET_JSON_ERRORS`, `MISSING_GALMURI_GLYPHS`, `LEGACY_STRINGS`, `OWNERSHIP_NOTES`, `CPP_BUILD`):
   - Fix any `VIOLATIONS > 0` before proceeding.
   - Check `OWNERSHIP_NOTES` to verify no teammate-owned files were modified unintentionally.

3. Report exact verified scope (which checks ran, exact command, pass/fail result) and remind the user of manual Hitori Editor / PIE verification steps. Never mark PIE playtest as verified unless actually executed.
