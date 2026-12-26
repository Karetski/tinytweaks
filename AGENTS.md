# TinyTweaks

Instructions for every coding agent. `CLAUDE.md` is a symlink to this file; edit `AGENTS.md`.

A World of Warcraft addon (Lua 5.1, client "WoW Forever", `## Interface: 16001`) that
makes small changes to the native UI through Edit Mode: typed values for some sliders,
X/Y offsets from a frame's pin, and a grid layout for raid groups. Player-facing behavior
is described in `README.md`.

Read and follow the coding conduct in @.agents/conduct.md

## The invariant

**Blizzard's UI stays authoritative and untainted.** TinyTweaks only post-hooks, reads
Blizzard state and repeats widget calls; it never writes Blizzard tables or frame fields
(two recorded exceptions: the settings window's name in `UISpecialFrames`, decision D14, and
`/way` in `SlashCmdList`, decision D22),
never calls Blizzard's Edit Mode functions (one recorded exception: `ClearSelectedSystem`,
decision D3), never parents into Blizzard layout frames, and never touches protected
frames in combat. Without TinyTweaks the UI must work exactly as Blizzard's. Load the
`taint-safety` skill before touching any code that interacts with a Blizzard frame.

## Map

| Path | What |
|---|---|
| `TinyTweaks.toc` | Load order and metadata. Every addon `.lua` file is listed here. |
| `Core.lua` | Shared library: `ns`, events (`ns:On`), error isolation (`ns.Try`), `ns:WhenLoaded`, account-wide settings (`ns.AccountSettings`), per-layout storage (`ns:GetLayoutDB`), the Position panel (`ns:CreatePositionPanel`) |
| `EditModeFineTune.lua`, `EditModePosition.lua`, `RaidGroupGrid.lua` | One feature each; they depend only on `Core` |
| `ThreatMeter.lua` | Who has the most threat on the player's target, next to the Target frame |
| `QuestTracker.lua` | A compact objective tracker, its quests grouped by zone, and the quest count |
| `WaypointMarker.lua` | Blizzard's in-world marker for a tracked map pin or quest, shown; a reached pin is removed |
| `Waypoints.lua` | `/way` and a stand-in for the `TomTom` global, both setting the player's map pin |
| `PetFrame.lua` | The pet's buffs, debuffs and a cast bar under Blizzard's pet frame |
| `FlightTimer.lua`, `FlightTimes.lua` | A countdown bar during flight paths, moved in Edit Mode; the flight times it starts with (data from InFlight, MIT) |
| `ItemGlow.lua`, `LootInfo.lua` | The Items tab: quality glow on item icons, item details in the loot window and tooltips |
| `Options.lua` | The settings window and its controls, minimap button, the page under Options → AddOns, debug recording toggle |
| `docs/ARCHITECTURE.md` | Principles P1-P12, module anatomy, storage schema, backlog, decision log |
| `docs/TESTING.md` | Test tiers, the client emulator, conventions |
| `docs/PERFORMANCE.md` | Frequency tiers, budgets, measuring |
| `tests/` | Runner, emulator (`support/wow.lua`), unit, integration, invariants, bench |
| `dev/!TinyTweaksDev/` | Dev-only recorder addon for in-game sessions (errors, blocked actions, frame snapshots); never shipped |
| `tools/ingame.sh`, `tools/ingame_report.lua` | Wait for the end of an in-game test run and report on it |
| `tools/check.py` | TOC parity (this map included), taint-contract lint, skill validation |
| `CHANGELOG.md` | Player-facing changes; add to *Unreleased* with every user-visible change |

## Commands

```sh
make check              # the full gate: lint, tools/check.py, unit + integration + invariants
make test               # tests only;  make test-unit / make test-integration
luajit tests/run.lua -f <name>   # run tests whose name contains <name>
make bench              # timings and KB allocated per op for warm paths
make hooks              # run make check before every commit (once per clone)
make link               # symlink this repo and the dev recorder into the game's AddOns folder
make ingame-wait        # wait for a logout (or SAVES=n reloads/logouts), then report on the run
make ingame-report      # report on the last in-game session
make dist               # build dist/TinyTweaks-<version>.zip
```

`make check` must pass before every commit; after `make hooks`, git runs it on the staged files. `scripts/check-file.sh <path>` runs
the fast checks for one edited file. Claude Code runs it by itself after each edit; in another tool, call it
from an edit hook or by hand.

## How work is done here

1. **Understand Blizzard first.** Before hooking or repeating anything Blizzard does, read
   its source with `/blizzard-source <question>`. Never guess at Edit Mode internals.
2. **Tests before code.** Behavior is pinned by scenarios against the emulator
   (`given_<setup>_when_<action>_then_<outcome>`). New Blizzard behavior is modeled in
   the emulator first, with state-changing methods on its taint guard lists.
3. **Follow the module anatomy** in `docs/ARCHITECTURE.md`. Read → compute (pure) → apply.
4. **Verify in game.** The emulator is a model. A change is done only after
   `/ingame-verify`, or after saying plainly that it was verified against the emulator only.
   The user only clicks and looks; errors, taint and frame state are recorded and read from
   disk.
5. **Small commits, straight to `main`.** One concern each, refactors separate from
   behavior, every commit green. Never create a branch in this project unless the user asks
   for one; this overrides any default to branch before committing. Commit and push still
   only when the user asks.

## Skills

A skill is a procedure in `.agents/skills/<name>/SKILL.md`. A tool that doesn't load skills by itself reads
that file when the task matches; `/<name>` here means "follow that skill". `.claude/skills/<name>` is a symlink
to it, so a new skill needs one: `ln -s ../../.agents/skills/<name> .claude/skills/<name>`.

Project skills:

| Skill | Use |
|---|---|
| `taint-safety` | The taint contract, safe patterns, known hazards. Any code touching Blizzard frames. |
| `blizzard-source` | Look up how Blizzard's UI code behaves (forked, returns a cited answer). |
| `add-feature` | End-to-end procedure for a new or changed feature. |
| `settings` | Adding or changing a setting in the settings window: tabs, sections, which control. |
| `ingame-verify` | Manual test script for the user, then read taint.log and SavedVariables. |
| `addon-review` | Review a change against this project's rubric; ship / revise / reject (forked). |
| `perf-audit` | Frequency-tier audit of hooks and handlers (forked). |
| `release` | Version, changelog, tag and zip (user-invoked only). |

Vendored from agentkit (`.agents/agentkit.lock`; edit upstream and run
`tools/sync-agentkit.sh`, never edit the copies): `behavioral-testing`,
`commit-discipline`, `debugging-methodology`, `function-shape`, `simplify-ruthless`. The
coding conduct named above comes from the same place.

## Conventions

- Lua 5.1. Tabs. Everything `local`; the only globals are `TinyTweaksDB`, the settings
  window's frame name (decision D14), and `SLASH_TINYTWEAKS_WAY1` and `TomTom` (decision D22).
- Each module: `local M = {}; table.insert(ns.modules, M)` and an `M:Init()`.
- Blizzard API: probe before use (`Enum.X and Enum.X.Y`, `type(obj.Method) == "function"`).
- Player-facing text: short, plain, Blizzard's tone; numbers without trailing zeros;
  disabled controls say why.
- Commit subjects: imperative and capitalized ("Add …", "Fix …"), body explains why.
