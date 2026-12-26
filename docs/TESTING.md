# Testing

We can't run the game in CI, so TinyTweaks is verified in layers. Each layer catches what
the one before it can't. A change is done when every layer that applies to it has passed.

| Tier | Command | What it proves | Where |
|---|---|---|---|
| Static | `make lint`, `make static` | Lua 5.1 syntax, no stray globals and no oversized functions (luacheck); addon layout and TOC, taint-contract lint, test layout, agent setup | `.luacheckrc`, `tools/check.py` |
| Specs | `make test` | Whole features, driven like a player through the simulated client, with the taint contract enforced; the shared code | `*_spec.lua` |
| Budgets | `make test-budgets` (part of `make test`) | Performance properties: skipped work, allocation ceilings | `*_budget_spec.lua` |
| Bench | `make bench` | Time and KB per op on warm paths, compared across commits (never fails the build) | `*_bench.lua` |
| In game | `/ingame-verify` | Agreement with the real client: look, taint.log, SavedVariables | the user's client |

`tests/` is laid out like `src/`. A feature's files are in `tests/features/<Name>/`: `<Name>_spec.lua`,
`<Name>_budget_spec.lua`, `<Name>_bench.lua`, and `helpers.lua` for what they share, such as reading what the
feature shows. No feature's tests use another's helpers; `tools/check.py` checks both.

`make check` runs static, specs and budgets, and CI runs the same
(`.github/workflows/ci.yml`, on Lua 5.1 and LuaJIT). `make hooks` makes git run it
on the staged files before every commit. After an edit,
`scripts/check-file.sh <path>` runs the checks that apply to that file. Any editor or coding
agent can call it from an edit hook; Claude Code does, through `scripts/claude-post-edit.sh`.

## The simulated client

`tests/emulator/` is a model of the parts of the client the addon touches, one file per area:
widgets, events, loading, Edit Mode, raid frames, the objective tracker and so on. `wow.lua` loads
them all and explains how it works. Each test gets a fresh world:

```lua
local world = wow.new()            -- optionally with existing saved data, to test migrations
                                   -- (wow.featuresOff() is a save with every feature off)
local ns = world:loadAddon()       -- loads the TOC's files in order, isolated env (no os/io/require)
world:selectSystem(frame)          -- player-like helpers: typeInto, moveSlider, dragSystem, switchLayout, setCombat…
world:nextFrame()                  -- runs C_Timer.After(0) callbacks
```

It enforces the taint contract (principle P2). Blizzard frames are guarded proxies, and
a flag records whether Blizzard's code or the addon's is running. A test fails if the
addon:

- writes a field on a Blizzard frame or table;
- calls a Blizzard method that changes Edit Mode or raid layout state, or `SetScript`
  on a Blizzard frame;
- opens the game's settings with `SettingsPanel:Open` or `:OpenToCategory` instead of
  `Settings.OpenToCategory`;
- parents a frame to the Edit Mode settings dialog or `MinimapCluster`;
- moves, scales, resizes, shows or hides a protected frame in combat.

**It is a model, not the game.** Every assumption about Blizzard behavior is listed at
the top of its area's file. When the game disagrees, fix the emulator first (with source from
`/blizzard-source`), then the addon (P11). New Blizzard surface the addon starts
touching is modeled in the same change, with state-changing methods added to the guard
lists.

## Conventions

- Names are scenarios: `test("given_<setup>_when_<action>_then_<outcome>", fn)`. Bodies are
  sectioned with `-- Given`, `-- When`, `-- Then`. See the `behavioral-testing` skill.
- Drive behavior through what a player does and sees: positions, scales, panel text,
  saved data. Reach into internals only when that is strictly the stronger test.
- Every behavior change carries a scenario that fails without
  it. Every storage change carries a migration test that starts from the old saved data.
- Known gaps are `skip(name, reason)`, never deleted tests.
- A fix's regression test must fail without the fix. To prove it, load the pre-fix revision of
  the file in place of the working copy:
  `world:loadAddon({ replace = { ["src/features/ItemGlow/ItemGlow.lua"] = "<path to the old copy>" } })`
  (for example from `git show HEAD:src/features/ItemGlow/ItemGlow.lua`), run the test, and confirm that it fails.
- Budgets are measured, with their headroom explained in the test. A failing
  budget means the change is wrong; raise it only with a measurement.
- Bench numbers include the emulator's overhead and run on LuaJIT, so trust trends and
  allocation, not absolute client time (see [PERFORMANCE.md](PERFORMANCE.md)).

## Running

```sh
luajit tests/run.lua                               # every spec and budget
luajit tests/run.lua tests/features/LootInfo       # one folder, or one file
luajit tests/run.lua -f grid                       # tests whose name contains "grid"
luajit tests/run.lua bench tests/features/LootInfo # benchmarks, of one folder or of all
```

## In game

The emulator is a model; a change is done only after it runs in the client (`/ingame-verify`).
That step is click-and-look for the person playing; recording is automatic:

- `make link` installs the addon and the dev-only recorder `dev/!TinyTweaksDev` (never
  packaged). The recorder loads before TinyTweaks, turns on `taintLog`, and saves Lua errors
  and warnings, blocked actions, slider moves and snapshots of the Edit Mode frames and raid
  groups to `TinyTweaksDevLog` (written on `/reload` or logout).
- `make ingame-wait` blocks until the game logs out, then prints the report for every
  session since the wait began. `make ingame-wait SAVES=n` also ends after n saves: each
  `/reload` and each logout writes once, so a test script with two `/reload`s that ends with a
  third passes `SAVES=3`. `make ingame-report` prints the report for the last session. The
  report lists TinyTweaks' errors and taint.log entries, checks every saved typed value and
  offset against the frames' state when the last session ended, shows the raid grid as placed
  on screen, and replays each session's trail.
- The report's checks live in `tools/ingame_report.lua` and are unit-tested in
  `tests/tools/ingame_report_spec.lua`. The recorder itself only runs in the client; the taint
  lint and luacheck cover it.

Taint logging costs a little. When not developing, uncheck **Record debug sessions** on the
Debug tab of TinyTweaks settings (minimap button, or Options → AddOns → TinyTweaks → Open
Settings) and click Reload UI: that disables the recorder and turns `taintLog` off. Check it
again to resume recording. The tab is shown only while the recorder is installed.
