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
`/way` and `/addon` in `SlashCmdList`, decisions D22 and D31),
never calls Blizzard's Edit Mode functions (one recorded exception: `ClearSelectedSystem`,
decision D3), never parents into Blizzard layout frames, and never touches protected
frames in combat (one recorded exception: a snippet that Blizzard's secure code runs, decision D29). Without TinyTweaks the UI must work exactly as Blizzard's. Read
`docs/TAINT.md` before touching any code that interacts with a Blizzard frame.

## Map

| Path | What |
|---|---|
| `TinyTweaks.toc` | Load order and metadata. The list of the addon's files. |
| `src/core/` | What everything else may use: events, error isolation, storage, layouts |
| `src/ui/` | Controls, panels and art that several places use |
| `src/settings/` | The settings window, the minimap button, the page under Options → AddOns |
| `src/features/<Name>/` | One feature each. The comment at the top of `<Name>.lua` says what it does, stores and touches; `DESIGN.md` says why. |
| `docs/ARCHITECTURE.md` | Principles P1-P12, module anatomy, storage, backlog, decisions about the whole addon |
| `docs/TAINT.md`, `docs/taint/` | The taint contract, safe patterns, known hazards |
| `docs/TESTING.md` | Test tiers, the client emulator, conventions |
| `docs/PERFORMANCE.md` | Frequency tiers, budgets, measuring |
| `tests/features/<Name>/` | A feature's specs, performance budgets, benchmarks and test helpers; `tests/core/` and `tests/settings/` likewise |
| `tests/emulator/` | The simulated client, one file per area of Blizzard's UI |
| `dev/!TinyTweaksDev/` | Dev-only recorder addon for in-game sessions (errors, blocked actions, frame snapshots); never shipped |
| `tools/`, `scripts/` | What `make` runs, and what git and editor hooks run |

### Where things go

| Change | Goes in |
|---|---|
| Anything only one feature needs | that feature's folder, even if another feature might want it one day |
| A feature's tests and test helpers | `tests/features/<Name>/` |
| How Blizzard's UI behaves in tests | the area's file in `tests/emulator/` |
| Code that several features need | `src/core/`, or `src/ui/` if it draws something, in a commit of its own |
| A new addon file | under `src/`, and in `TinyTweaks.toc` |
| Why something works the way it does | the feature's `DESIGN.md`, or the decision log in `docs/ARCHITECTURE.md` when it is about the whole addon |
| A new Blizzard global | `.luacheckrc` |
| A change the player notices | `README.md`, and *Unreleased* in `CHANGELOG.md` |

Folders depend on each other in one direction, `src/core/` ← `src/ui/` ← `src/settings/` ← `src/features/<Name>/`,
and a feature never uses another feature; `tools/check.py` checks both. A change to one feature that has to touch another one, or a list of
features anywhere, is a sign that something is in the wrong place: say so before going on.

## Commands

```sh
make check              # the full gate: lint, tools/check.py, every spec
make test               # specs only;  make test-budgets for the performance budgets
luajit tests/run.lua tests/features/<Name>   # one feature's specs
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
  window's frame name (decision D14), the name of the button over Edit Mode's X (decision D27),
  `SLASH_TINYTWEAKS_WAY1` and `TomTom` (decision D22), and `SLASH_TINYTWEAKS_ADDON1` (decision D31).
- Each module: `local M = {}; table.insert(ns.modules, M)` and an `M:Init()`.
- Blizzard API: probe before use (`Enum.X and Enum.X.Y`, `type(obj.Method) == "function"`).
- Player-facing text: short, plain, Blizzard's tone; numbers without trailing zeros;
  disabled controls say why.
- Commit subjects: imperative and capitalized ("Add …", "Fix …"), body explains why.
