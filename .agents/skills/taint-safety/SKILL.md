---
name: taint-safety
description: The taint contract for TinyTweaks, which runs inside Blizzard's secure UI. Covers which Blizzard interactions are safe (post-hooks, reading state, re-doing a widget call) and which taint (writing Blizzard tables or frame fields, calling Blizzard Edit Mode functions, parenting into Blizzard layout frames, touching protected frames in combat). Use when writing or reviewing any code that hooks, reads, moves, scales or parents relative to a Blizzard frame, when adding a Blizzard method to the emulator's guard lists, or when diagnosing "action blocked", "execution tainted by TinyTweaks" or secret-value errors.
paths:
  - "src/**/*.lua"
  - "dev/**/*.lua"
  - "tests/emulator/**"
---

# taint safety

The rules are project documentation, for people and agents alike:

1. Read `docs/TAINT.md` in full: the contract, how it is enforced, and the red flags in a diff.
2. Read `docs/taint/patterns.md` before writing code that applies a value after Blizzard, follows system
   frames, defers work for combat, or adds a panel or window: it has the safe recipe.
3. Read `docs/taint/hazards.md` when diagnosing "action blocked", "execution tainted by TinyTweaks" or a
   secret-value error, and add an entry when a new hazard is found.
4. Check the change against every line of the contract and every red flag. A finding is a blocker.
