# Architecture

TinyTweaks makes small changes to World of Warcraft's native UI (Interface 16001, the
"Forever" client). This document is the project's design rubric: the principles every
change is reviewed against, the shape of the code, the storage model, and the record of
decisions that are not obvious from the code. Review skills (`addon-review`,
`principle-review`) read it as the source of truth.

Companion documents: [TESTING.md](TESTING.md) (how changes are verified) and
[PERFORMANCE.md](PERFORMANCE.md) (budgets and measurement). The taint rules live in the
`taint-safety` skill (`.agents/skills/taint-safety/`).

## The one invariant

**Blizzard's UI stays authoritative and untainted.** TinyTweaks only *observes* Blizzard
state and *adds* to what the player sees. If TinyTweaks is disabled, deleted, or throws an
error, the native UI works exactly as it would without it. Every principle below is a
consequence of this one.

## Principles

Each principle names its inspiration, what it means here, and what it forbids. Chris
Lattner's work (LLVM, Clang, Swift, MLIR, Mojo) supplies most of the spine; sources are
listed at the end. A principle is a hard constraint: a change that breaks one is revised,
or the principle is changed here first, with the reasoning recorded in the decision log.

### P1. Overlay, don't own

*Inspiration: single source of truth; Swift's value semantics (state you hold is a value,
not a shared reference you mutate).*

Blizzard's Edit Mode layout is the source of truth for everything it stores. TinyTweaks
stores **deltas** next to it, and each delta records the Blizzard value it was made
against: a typed slider value stores the raw slider step (`raw`); a position offset stores
the pin (`pin`). The delta applies only while that Blizzard value is unchanged. When the
player moves the slider, re-pins the frame, reverts or resets the layout, the delta
invalidates itself instead of fighting Blizzard.

- **Forbids:** writing TinyTweaks values into Blizzard's layout, settings tables or saved
  layouts; a delta without the Blizzard value it was made against; a delta that survives
  a Blizzard change it was not made for.
- **Red flag:** a stored value that is applied unconditionally on every hook.

### P2. Safe by default: make the right thing easy and the wrong thing hard

*Inspiration: Lattner's Swift Concurrency Manifesto asks for a "safe by default" model
in which "there should be a structured 'right' way to achieve most tasks".*

Taint is the failure mode that breaks other people's UI (secret-value errors, blocked
actions) and it surfaces far from its cause. So the safe operations are the only
convenient ones, and the unsafe ones are refused mechanically:

- Post-hooks only (`hooksecurefunc`, `HookScript`). Never replace or pre-hook a Blizzard
  function or script.
- Read Blizzard state; never write fields into Blizzard frames or tables. The two exceptions
  are the settings window's name in `UISpecialFrames`, Blizzard's list for Escape (D14), and `/way` in
  `SlashCmdList`, Blizzard's registry for addon commands (D22).
- Never call a Blizzard function that changes Edit Mode state, except `ClearSelectedSystem` outside
  combat (D3). Re-do only the *widget* call Blizzard's handler makes, through the original
  widget methods: `SetAlpha`, and on
  system frames `SetScaleBase`, `SetPointBase` and `ClearAllPointsBase`. Blizzard replaces
  `SetScale`, `SetPoint` and `ClearAllPoints` on system frames with Lua overrides.
- TinyTweaks frames are parented to `UIParent` and anchored to Blizzard frames, never
  parented into Blizzard layout frames.
- Protected frames are never touched in combat; work is deferred to
  `PLAYER_REGEN_ENABLED`.

The emulator in `tests/support/` raises on any write to a Blizzard-owned table and any
call to a guarded Blizzard method, and `tools/check.py` lints for the same patterns. A
rule the build cannot enforce is a wish; when a new hazard is discovered, it becomes a
check, not a comment.

### P3. Library-based design

*Inspiration: LLVM "was designed as a set of reusable libraries with well-defined
interfaces" (Lattner, AOSA). Tools are assembled from the libraries they need.*

`Core.lua` is a small library (events, error isolation, Blizzard-addon load gating, account-wide and per-layout storage,
work deferred until combat ends, visiting every Edit Mode system frame, the Position panel and
its pin labels, output). Each feature is one module file that depends only on `Core`. Modules never
reference each other: the only shared state is the `ns` namespace that `Core` defines.
This keeps every feature independently removable and testable, and is why disabling
a feature can never break another. One exception: `Options.lua` also provides the settings controls
(`ns:CreateControls`, `ns:RefreshControls`) to a feature that needs them in its Edit Mode panel (D20).

- **Forbids:** module → module references; feature logic in `Core`; a helper copied into
  a third module (the third copy moves into `Core`, see the backlog).
- **Red flag:** `ns.<OtherModule>` used inside a module.

### P4. Read, compute, apply: separate the levels

*Inspiration: MLIR's progressive lowering, "in small steps along multiple abstraction
levels", with each transformation at the level that understands it; and Gary Bernhardt's
"functional core, imperative shell".*

Every feature runs the same three steps, and they stay distinct in the code:

1. **Read**: turn Blizzard state into plain Lua values (the frame's pin, the slider's raw
   value, group sizes, the active layout key).
2. **Compute**: pure functions from those values and the stored deltas to a plan (grid
   cells, final offset, clamped value, a pin label). No WoW API calls.
3. **Apply**: widget calls that realize the plan, guarded for combat and initialization.

Pure compute functions are the unit-test surface and the place where most logic should
live. A function that mixes all three is hard to test and hard to reason about under
taint.

- **Red flag:** a compute function that calls `CreateFrame`, `GetPoint`, `InCombatLockdown`
  or reads a Blizzard global.

### P5. Progressive disclosure of complexity

*Inspiration: Lattner on Swift: "the complexity inherent in the language needs to be
progressively disclosed". It should be easy to start and still powerful, with complexity
revealed only when you need it.*

For players: a feature appears only where and when it applies (the Group Layout panel
only for raid frames, the input box only on sliders TinyTweaks can apply safely). Defaults
follow the kind of setting: per-layout Edit Mode tweaks start at zero or off, so frames stay
where Blizzard puts them, while the features in the settings window start on and can each be
turned off (decision D19). Explanations
live in tooltips and in short status notes ("Only applies when Groups is set to
Separate."), not in walls of text. When something can't be used, say why
(`GetBlockedReason` is the model: a short reason plus an explanation in the tooltip).

For developers: each module opens with a doc block that explains the model (what is
stored, when it applies, the taint notes) before any code.

### P6. Pay only for what you use

*Inspiration: LLVM's libraries support advanced uses "without punishing clients of the
libraries that just want to do simple things" (Lattner, AOSA); the zero-overhead
principle of C++ and Mojo.*

A feature the player has not enabled costs a branch per hook, nothing more. Hooks are on
the narrowest, least frequent Blizzard function that guarantees correctness. UI is built
once and reused. Budgets and measurement: [PERFORMANCE.md](PERFORMANCE.md).

### P7. Probe capabilities, never assume versions

*Inspiration: LLVM's target descriptions (code asks what the target can do rather than
which target it is).*

The client's API moves under us. Look up enums, methods and globals and treat absence as
"feature unavailable": `Enum.X and Enum.X.Y`, `type(frame[method]) == "function"`,
`C_AddOns and C_AddOns.IsAddOnLoaded`. A missing capability disables the affected part
quietly; it never raises.

- **Forbids:** branching on build numbers or `## Interface` values; indexing a Blizzard
  enum or method without a nil guard where the client might not have it.

### P8. Contain failure at the boundary

*Inspiration: Erlang's "let it crash" isolation, applied to a guest inside someone else's
process.*

TinyTweaks code runs inside Blizzard's call stacks. Non-trivial work triggered from a
Blizzard hook runs through `ns.Try`, which reports an error through `geterrorhandler()`, so a
TinyTweaks bug shows an error instead of aborting Blizzard's flow halfway (the raid reflow is the
model). Re-entrancy is guarded explicitly (`reflowing`). The same goes between modules: `Core` runs
each module's `Init`, each event handler and each piece of work queued for the end of combat through
`ns.Try`, so one that fails doesn't stop the next. Whether an error in a `hooksecurefunc` hook would stop
the Blizzard code that called the hooked function isn't established for this client: the emulator records
it and carries on. So don't rely on it either way: a hook that does more than a few calls uses `ns.Try`. Script
hooks (`HookScript`) run after Blizzard's handler and need none.

### P9. Explicit, versioned storage

*Inspiration: Lattner: "We cannot build a conceptually beautiful new world without also
building a pathway to get existing apps into it." Once data is written, its format is a
contract with every player who has it.*

SavedVariables outlive the code that wrote them. The schema is documented below. Every
format change ships with a migration that is idempotent (safe to run twice), pure (a
function from old table to new table) and covered by a test that starts a world from the
old saved data. Migrations run once at load, over every layout, in the module's `Init`;
reads never migrate. A version number is added the first time a migration can't be made
idempotent (decision D8).

### P10. Small changes, each with a test

*Inspiration: the LLVM Developer Policy of the project Lattner founded: "each change
should be kept as small as possible", test cases for every fix and feature, and "'revert
to green' as opposed to 'fixing forward'".*

A commit does one thing and carries the test that proves it. A behavior change and a
refactor never share a commit. When a change breaks the native UI in-game, revert first,
diagnose second. See the `commit-discipline` skill in agentkit for commit shape.

### P11. The test infrastructure is part of the product

*Inspiration: LLVM's textual IR enables "highly focused regression tests that can load
LLVM IR from disk" (Lattner, AOSA), run by `lit` and `FileCheck`. A fast in-tree harness
is what makes a compiler safe to change.*

We cannot run the game in CI, so the emulator in `tests/support/` is how changes are
verified between in-game sessions. It is maintained with the same care as the addon:
every Blizzard behavior it models is written down as an assumption, and when in-game
behavior disagrees with it, the emulator is fixed first, then the addon. A passing suite
proves agreement with the model, not with the game; the in-game check (`ingame-verify`
skill) closes that gap.

### P12. Quality of implementation shows in the details

*Inspiration: Lattner on Clang: a compiler should "give you a hint that explains what is
wrong so you can fix the problem". The error message is part of the product.*

User-facing text is short, plain and specific, written in the same voice as Blizzard's
UI. Numbers display without trailing zeros. Disabled controls look disabled and say why.
Values typed by the player are normalized (comma decimals, `%`, whitespace) and clamped,
never rejected silently.

## Code shape

```
TinyTweaks.toc          load order: Core first, then one file per feature
Core.lua                the library: ns, events, WhenLoaded, Try, AccountSettings, layout storage, IsSecret, ParseNumber, RunAfterCombat, ForEachSystemFrame, SystemKey, AddSettings, IsSettingsShown, CreateCheckbox, Print, ShowTooltip
EditModeFineTune.lua    feature: typed values for safe Edit Mode sliders
EditModePosition.lua    feature: X/Y offsets from a frame's Edit Mode pin
RaidGroupGrid.lua       feature: raid groups arranged in a grid
ThreatMeter.lua         feature: who has the most threat on the player's target, next to the Target frame
PetFrame.lua            feature: the pet's buffs, debuffs and a cast bar under Blizzard's pet frame
QuestTracker.lua        feature: a compact objective tracker, with smaller headers and title-only completed quests, quests grouped by zone, and a quest log count
WaypointMarker.lua      feature: Blizzard's in-world marker for a tracked map pin or quest, shown; removes a reached pin
Waypoints.lua           feature: /way and a stand-in for the TomTom global, both setting the player's map pin
FlightTimes.lua         data: how long flights take, from InFlight (MIT)
FlightTimer.lua         feature: a bar during flight paths with the time left, moved in Edit Mode
ItemGlow.lua            feature: a quality-colored glow inside the border of item icons
LootInfo.lua            feature: item details in the loot window, on item icons and in item tooltips
Options.lua             the TinyTweaks settings window and its controls, the minimap button, the page under Options → AddOns
tests/                  runner, emulator (support/), unit, integration, invariants, bench
tools/check.py          TOC parity, taint-contract lint, skill validation
docs/                   this rubric, testing, performance
```

### Module anatomy

Every feature module has the same order, so a reader always knows where to look:

1. **Doc block**: what the feature does, the model (what is stored, when it applies, when
   it invalidates), **Taint notes** (which Blizzard code it touches and why that is safe).
2. **Registration**: `local M = {}; table.insert(ns.modules, M)`.
3. **Constants and storage access** (`Get…(create)` accessors over `ns:GetLayoutDB`).
4. **Compute**: pure helpers (P4).
5. **Apply**: widget calls, combat guards, deferral.
6. **Blizzard hooks**: the post-hook bodies.
7. **Panel**: UI built once, refreshed by an `UpdatePanel` that reads state and never
   stores it.
8. **Init**: `M:Init()` runs at `ADDON_LOADED`; it wires hooks inside
   `ns:WhenLoaded("Blizzard_…")`, and migrates old saved data.

### Lifecycle

```
ADDON_LOADED(TinyTweaks)  → TinyTweaksDB initialized → each module:Init() in TOC order
  WhenLoaded(Blizzard_EditMode / Blizzard_CompactRaidFrames)
    → hook already-registered system frames, and RegisterSystemFrame for later ones
    → create panels (parented to UIParent), hook the settings dialog
Blizzard runs its own code   → our post-hook reads state → compute → apply
In combat, protected frame   → mark pending → PLAYER_REGEN_ENABLED → apply
Layout switch / revert       → UpdateSystems post-hook → re-validate every delta
```

### Storage schema

```lua
TinyTweaksDB = {
	layouts = {
		-- "<layoutType>:<layoutName>", plus ":<character>-<realm>" for character layouts
		[layoutKey] = {
			overrides = { -- EditModeFineTune
				["<system>:<systemIndex>"] = { [setting] = { value = number, raw = number } },
			},
			positions = { -- EditModePosition
				["<system>:<systemIndex>"] = {
					x = number, y = number,
					pin = { point, relativeTo, relativePoint, offsetX, offsetY }, -- Blizzard anchorInfo copy
					label = string, -- what the frame snapped to, for display
				},
			},
			groupGrid = { -- RaidGroupGrid
				enabled = boolean, columns = 1..8, order = "across"|"down",
				corner = "TOPLEFT"|"TOPRIGHT"|"BOTTOMLEFT"|"BOTTOMRIGHT",
				hSpacing = 0..100, vSpacing = 0..100,
			},
			flightTimer = { -- FlightTimer; absent while at the defaults (top center, 100%, 220 wide, destination shown)
				x = number?, y = number?, -- the pin: the bar's center where it was dropped, from the screen's center; whole pixels unless snapped
				pin = string?, -- what it snapped to there, in words
				offsetX = number?, offsetY = number?, -- from the pin
				scale = 50..200?, width = 100..500?, hideDestination = true?,
			},
		},
	},
	minimap = { -- Options; account-wide, absent while at the defaults (shown, at 225 degrees)
		hide = true?, angle = 0..360, -- degrees counterclockwise from the right of the minimap
	},
	window = { -- Options; account-wide, absent while the settings window is in the middle
		x = number, y = number, -- its center from the screen's center, whole pixels
	},
	threatMeter = { -- ThreatMeter; account-wide, absent while at the defaults (on, above, padding 2, 5 rows, width 116, pets, roles)
		enabled = false?, side = "BOTTOM"|"LEFT"|"RIGHT"?, padding = -100..100?, rows = 1..10?,
		width = 100..300?, pets = false?, roles = false?,
	},
	petFrame = { -- PetFrame; account-wide, absent while at the defaults (both on, bar below, 6 a row, size 16, spacing 2, bar 100 wide and 4 from the icons, padding 2)
		buffs = false?, castBar = false?, barAbove = true?, -- buffs: the icons, debuffs included
		perRow = 1..16?, iconSize = 10..40?, spacing = 0..20?,
		barWidth = 50..300?, barGap = 0..50?, padding = -100..100?,
	},
	questTracker = { -- QuestTracker; account-wide, absent while at the defaults (on, but zones off and none collapsed)
		compact = false?, completed = false?, -- completed applies only while compact is on
		count = false?,
		zones = true?, collapsed = { [zone name] = true }?, -- grouping by zone; the quest log's header names, localized
	},
	waypointMarker = { -- WaypointMarker; account-wide, absent while at the defaults (on, hide within 150 yards)
		show = false?, hideWithin = 0..500?, -- yards from a quest's target; 0 never hides
	},
	flightTimer = { -- FlightTimer; account-wide, absent while on
		show = false,
	},
	flightTimes = { -- FlightTimer; account-wide, only where the player's time differs from FlightTimes.lua; resets keep it
		[faction] = { [sourceNodeID] = { [destinationNodeID] = seconds } }, -- without the Frequent Flier perk
	},
	flightInProgress = { ... }, -- FlightTimer; the flight during a /reload, removed when the UI is back
	itemGlow = { -- ItemGlow; account-wide, absent while on
		show = false,
	},
	lootInfo = { -- LootInfo; account-wide, absent while at the defaults (all on)
		show = false?, icons = false?, bind = false?, type = false?, level = false?, price = false?,
		tooltip = false?, onePrice = false?, -- show: in the loot window, icons: on item icons, tooltip: in item tooltips, onePrice: no second price in them; the rest pick the details
	},
}
```

Keys a module owns are listed under it; a module never reads another module's keys.

## Dependency direction

```
Blizzard UI (read-only, post-hooked)
        ↑ reads / hooks
Core.lua  ←  EditModeFineTune.lua
          ←  EditModePosition.lua
          ←  RaidGroupGrid.lua
          ←  ThreatMeter.lua
          ←  PetFrame.lua
          ←  QuestTracker.lua
          ←  WaypointMarker.lua
          ←  Waypoints.lua
          ←  FlightTimer.lua  (and its data, FlightTimes.lua)
          ←  ItemGlow.lua
          ←  LootInfo.lua
          ←  Options.lua
```

Arrows point at what a file depends on. Nothing depends on a feature module. `FlightTimer.lua` also uses
the settings controls that `Options.lua` provides (P3, D20).

## Conformance backlog

Where the proof-of-concept code departs from the principles above, ranked by value. Each
item is its own commit, done when the area is next touched, with the integration suite
green before and after (the suite characterizes current behavior, so these are safe
refactors).

1. **Pure logic lives in module locals** (`GetCells`, `GetGridSize`, `JoinLabels`,
   `DescribeSnapInfo`, value parsing and clamping). The integration suite covers it
   through behavior, which is the stronger test while the logic stays this small. Expose
   a module's compute layer for unit tests (P4) when its cases outgrow what scenarios
   cover cheaply, for example a new layout algorithm with many edge cases.
2. **`UpdatePanel` runs several times per selection** (it is hooked on `UpdateSettings`,
   `AttachToSystemFrame`, `OnShow`, `UpdateDialog`, `UpdateRaidContainerFlow`,
   `UpdateSystems`). Coalesce to once per frame if measurement shows a cost (P6).

## Decision log

Durable decisions that the code alone does not explain. Add an entry when a decision is
made; change an entry only by superseding it.

- **D1. Settings live inside Edit Mode.** *(Superseded in part by D9.)* Each feature's
  controls appear next to the Edit Mode settings dialog of the frame they affect. There is
  no separate options window. *Why:* progressive disclosure (P5) and storage per Edit Mode
  layout.
- **D2. Panels are parented to `UIParent`, anchored to the dialog.** *Why:* the dialog is
  a resize-layout frame; Blizzard's layout code iterating an addon child taints the
  dialog and breaks native settings such as raid frame size.
- **D3. Never run Blizzard's Edit Mode code from the addon.** Not even "harmless" calls
  like `OnSystemPositionChange`. *Why:* running Blizzard setting code from addon code
  taints the settings dialog, after which unit frame code fails on secret values until
  `/reload`. *One exception:* the flight timer calls the manager's `ClearSelectedSystem`, outside combat only, so
  that selecting it closes the options of a selected Blizzard frame, as selecting another Blizzard frame does.
  Blizzard does that function's work through a secure delegate then (`EditModeManager.lua`), which runs it
  untainted whoever calls it. In combat it would run tainted, so the timer's options don't open instead.
- **D4. Fine-tune only sliders whose Blizzard handler is a single `SetScale`/`SetAlpha`.**
  Sliders that feed Blizzard layout math (action bar size, raid frame size, minimap…)
  are excluded. Scale is applied with `SetScaleBase` plus the offset compensation that
  Blizzard's `SetScaleOverride` does, because the override itself is Lua that writes Edit
  Mode state. Managed frames in their default position are excluded, because their scale
  change needs `ManageFramePositions`. *Why:* only these can be re-applied with widget calls
  (D3).
- **D5. Storage is keyed per Edit Mode layout; character layouts include character and
  realm.** *Why:* different characters can have character layouts with the same name.
- **D6. Tests run on a zero-dependency Lua runner and an in-repo client emulator.** Not
  busted with generic WoW stubs. *Why:* no LuaRocks needed locally; the emulator enforces
  the taint contract (P2), which generic stubs cannot; a later move to busted only
  replaces the runner.
- **D7. No formatter is enforced yet.** `.editorconfig` pins tabs; adopting StyLua is a
  one-commit reformat to decide separately. *Why:* a formatter that rewrites every file
  is a gestalt change, not a side effect of tooling setup.
- **D8. No schema version yet.** Every migration so far is idempotent and runs at each
  load, which costs a pass over the saved layouts and needs no bookkeeping. Account-wide values that equal
  their default are dropped at load too (`ns.AccountSettings`), so data saved while a default was another
  one doesn't pin it. *Why:* a
  version number earns its place only when a migration can't safely run twice; add
  `TinyTweaksDB.version` with that migration.
- **D9. Addon-wide settings live on one page in the game's settings.** *(Superseded in part
  by D14: the settings moved to an addon window; the page now only opens it.)* Supersedes D1 for
  settings that belong to no Edit Mode frame (the minimap button, debug recording): they go on
  a canvas page registered under Options → AddOns; per-frame settings stay next to the Edit
  Mode dialog. A minimap button, shown by default and hideable from the page, opens it, so
  players can find the page without knowing the menu path. The page is opened only with
  `Settings.OpenToCategory(category:GetID())`, never with `SettingsPanel` methods, and the
  button is a plain addon button parented to `Minimap`, without libraries. *Why:* the C call
  opens the panel as secure code, while `SettingsPanel:Open` runs `ShowUIPanel` and the panel
  tainted; a hand-made button keeps `TinyTweaksDB` the only global and avoids vendoring
  LibStub, LibDataBroker and LibDBIcon for one button. Dragging the button uses an `OnUpdate`
  (T3): following the cursor needs a per-frame read, so it isn't throttled. It is set on drag
  start and cleared on drop or hide, and moves the button only when the cursor's angle changes;
  `tests/invariants/budget_spec.lua` pins both.
- **D10. Modules add their own sections to the settings page.** *(Superseded by D15.)* A module whose settings belong
  on the page (D9) registers a builder with `ns:AddPageSection`; Options builds the page once in
  its `Init`, which runs last, and stacks the sections between its minimap checkbox and Debug.
  The module owns its controls, storage keys and refresh (its section's `OnShow`). *Why:* P3
  forbids module-to-module references and a module reading another's keys, so Options can't
  own a feature's checkbox; a registry in `Core` keeps each feature removable on its own.
- **D11. The threat meter is an addon frame, not an overlay on Blizzard's threat display.** The
  Target frame already has a numeric threat indicator (`NumericalThreat`, behind the
  console-only `threatShowNumeric` CVar), but showing or hiding it runs Blizzard's aura layout
  from addon code, and turning on the CVar would change a client setting that outlives the
  addon (P1). The meter reads `UnitDetailedThreatSituation` from its own events and sits on a
  side of the Target frame the player picks, at a padding they pick (above, 2, by default),
  measured from the visible part of the frame on that side (the name strip above, the mana bar
  below, the health bars on the left, the art at the portrait on the right) rather than its
  larger 232x100 box, so above and below center on the bars, not on bars and portrait.
  Placement is a choice because no fixed side is always clear: the target's auras are below
  the frame, or above it with the Edit Mode option Buffs On Top. Values the client marks secret
  are shown only through widget setters that take secrets (`SetFormattedText`, `SetValue`),
  never compared or computed with; the bar then takes a color no threat status has. The meter
  lists the group's top threats sorted by raw threat, which needs comparisons, so when any value
  comes back secret it falls back to the player's own row. *Why:* this is the only shape that
  adds a threat display without running or changing Blizzard's code.

- **D12. The compact quest tracker follows Blizzard's widget calls, not its layout functions.**
  Blizzard keeps fixed room for the objective tracker's headers: the first section starts 38
  below the tracker's top (a file-local constant in the container) and each section's height
  counts 25 for its header (a module field). A smaller header alone would leave that room
  empty, and changing the numbers means writing Blizzard's fields. So the headers are scaled,
  and the room is taken back after Blizzard has placed and sized each section: post-hooks on the
  sections' own `SetPoint` and `SetHeight` widget methods (and on the headers' `SetPoint`, to keep
  an offset anchor where Blizzard put it at the new scale) repeat Blizzard's call with the
  adjusted value, using the hooked call's own arguments. While it's off the hooks return at once
  (P6); turning it on reads Blizzard's current anchors and heights with getters, which are still
  Blizzard's own, and turning it off repeats Blizzard's last calls, with section heights that give back what was cut from completed quests' lines. The setting is account-wide on the settings page (D9), like the threat meter:
  it is one switch with nothing per layout to it. *Why:* the tracker's own `Update` can't be
  hooked for every pass (its dirty updates run through a closure over the method taken at load,
  so a hook on the frame's field misses them), and running or re-implementing its layout from
  addon code would taint it. The widget methods are where every pass ends up.
  Completed quests are shortened from a post-hook on each section's `LayoutBlock`, which every
  quest's block goes through after Blizzard has filled and measured it and before the section gets
  its height. The hook hides the lines and sets the title's height; the section's `SetHeight` hook
  then takes off what its blocks gave up. A block counts as completed only when Blizzard shows its
  icon and its only lines are the turn-in ones (`QuestComplete`, `Waypoint`), so fading objectives
  and click-to-complete quests keep theirs. It's a separate setting, because it hides text (who to
  return to), which smaller headers don't. While a section slides (an auto-quest popup, a scenario),
  Blizzard sets its height every frame, so the `SetHeight` hook runs per frame (T3) for that moment.
  That's accepted: it adds one `SetHeight` and a walk over that section's blocks, and allocates
  nothing. Blizzard stops listing quests when the heights it measured no longer fit the tracker, so
  the room has to be freed before it measures: a post-hook on a turn-in line's `SetText` gives the
  text almost no height, and Blizzard reads that height next. Making the tracker taller instead is
  out, because its `OnSizeChanged` would run Blizzard's layout as addon code (P2). The fixed header
  room and the spacing above the hidden line are constants and fields, so Blizzard keeps counting
  them.

- **D13. The waypoint marker repeats Blizzard's per-frame `SetAlpha` on `SuperTrackedFrame`.**
  Measured in the Forever client (1.60.1): the `showInGameNavigation` CVar doesn't exist, and
  `C_Navigation.GetTargetState()` is always `Invalid` while a map pin or quest is super-tracked
  with a valid screen position, so Blizzard's marker draws at alpha 0 from its own per-state
  alpha table. Setting that table's entry (`SetTargetAlphaForState`) showed the marker but
  writes Blizzard state, so it is out (P2). Instead a post-hook on the frame's `UpdateAlpha`
  sets alpha 1 while the state is `Invalid`, the position is valid, Blizzard's brief hide after
  a tracking change is over and the target is a map pin, or a quest farther than the player's hide range
  (`C_Navigation.GetDistance()`; the client reports `Invalid` even a fraction of a yard away, so
  distance is the only signal); every other state keeps Blizzard's alpha. The marker also stays
  hidden while the target's map is on another continent than the player, because the client then
  computes its position and distance from raw coordinates that ignore the continent, and inside
  the tracked quest's area (`C_Minimap.IsInsideQuestBlob`) unless the hide range is 0. Both are
  looked up on events, not per frame. A map pin has no hide range, because it marks an exact spot: the
  marker leads up to 10 yards from it, where the pin is removed, from a timer so that Blizzard's update
  isn't interrupted. Not on a flight path, nor before the player has been farther away since the pin was
  set, nor while the world map is open: the client fires `USER_WAYPOINT_UPDATED` inside the call that changes
  the pin, and an open map redraws the pin there. On `NAVIGATION_DESTINATION_REACHED` Blizzard stops tracking a pin
  but leaves it on the map; whether the Forever client fires that, with every target `Invalid`, hasn't been
  measured. This is a T3 path,
  accepted because any marker that follows a point in the world updates every frame, and
  Blizzard's `OnUpdate` runs anyway: the hook is added only once the setting is on, returns
  after two table reads while off, and allocates nothing while on (pinned in
  `tests/invariants/budget_spec.lua`). It isn't throttled (P1): Blizzard lerps the alpha toward
  0 every frame, so a skipped frame would make the marker flicker. An own marker frame was the
  alternative: free of Blizzard's frame, but a second per-frame update on top of Blizzard's, and
  only a lookalike. *Why:* the native marker for one repeated widget call.

- **D14. Addon-wide settings live in an addon window, closed by Escape through
  `UISpecialFrames`.** Supersedes D9 for where the settings are: a movable window (an addon frame
  on `UIParent`, at DIALOG strata, clamped to the screen) with tabs, opened by the minimap button
  and by an **Open Settings** button on the page under Options → AddOns, which stays so players
  can find it. *Why:* the game's settings panel can't be opened from addon code in combat
  (`OpenSettingsPanel` is restricted), and a single page grew into one long list; an addon window
  opens, moves and changes settings in combat. Its position is stored account-wide as an offset
  from the screen's center (`TinyTweaksDB.window`) rather than left to the client's own frame
  cache, so it is the same for every character and Reset can clear it. Escape: the window's name
  is appended to `UISpecialFrames`, a write to a Blizzard table (D22 has the only other one), and the
  reason the window has a global name (`TinyTweaksSettings`; its template derives a few more,
  such as `TinyTweaksSettingsBg`). Blizzard reads that list only inside
  `securecall("CloseSpecialWindows")` (`UIParentPanelManager.lua`, `CloseWindows`), which keeps an
  addon entry's taint inside that call, and Questie does the same on this client. In game (1.60.1)
  taint.log shows one line per run of `CloseSpecialWindows` (Escape, a loading screen): "Execution
  tainted by TinyTweaks while reading global TinyTweaksSettings" at `UIParentPanelManager.lua:1109`.
  That is this contained read, and no blocked action followed it in testing. Rejected:
  `RegisterGameMenuEscHandler`, Blizzard's handler registry, which addon code would write (its
  `nextOrder` upvalue and sorted handler table) and every later Escape press and every Blizzard
  load-on-demand addon that registers would read tainted; keyboard capture, because
  `EnableKeyboard` is protected and `SetPropagateKeyboardInput` restricted in combat; a post-hook
  on `ToggleGameMenu`, which can't keep the game menu from opening as well. The close button is
  `UIPanelCloseButtonNoScripts` with its own `OnClick`, since `UIPanelCloseButton`'s runs
  `HideUIPanel`.

- **D15. Settings are declared as data, with a fixed set of controls.** Supersedes D10. A module
  adds a section with `ns:AddSettings({ tab, title, controls, onShow?, onHide? })`; each control
  is one of four kinds (toggle, number, choice, button) with a label, a tooltip and get/set or run;
  Options builds, lays out and refreshes every control, so a module writes no settings UI. A
  control can depend on a toggle (`dependsOn`: indented, disabled while it is off) or carry its
  own reason to be disabled (`disabled`), which its tooltip shows (P12). Tabs are a fixed list in
  Options (General, Combat, Map & Quests, Items, Debug); a tab with no section isn't shown. When to use
  which control, and how to split tabs and sections, is the `settings` skill. *Why:* settings had
  grown into a mix of steppers, lone number boxes, sliders with text and button rows, each built
  by hand; one set of controls built in one place keeps them consistent, and keeps each module's
  settings next to its own storage (P3) without a module reading another's keys. The Edit Mode
  panels (Position, Group Layout) keep their own controls, next to Blizzard's dialog (D1).
  Resets (a section, a tab, everything) use the same data: each setting declares its `default`, and
  a reset calls its `set` with it rather than clearing storage, so the change applies at once and
  modules need no reset code. A setting without a control (the minimap button's angle, the window's
  position) goes in the section's `unlisted`. A reset needs a second click within a few seconds
  instead of a dialog, because `StaticPopupDialogs` is a Blizzard table. Resets leave the per-layout
  Edit Mode data alone: the window doesn't show it, and restoring frames would mean moving protected
  ones. Debug recording has no default, so resets leave it as it is.

- **D16. The quality glow and the loot details are regions on Blizzard's own buttons and rows.**
  Elsewhere TinyTweaks parents what it draws to `UIParent` (D2), because Blizzard's layout frames
  iterate their children, regions included (`BaseLayoutMixin:GetLayoutChildren` in `LayoutFrame.lua`).
  Item buttons and loot rows aren't layout frames, so nothing iterates what is added to them; never
  add a region to a frame that is one. As regions, the glow and the text follow the button's
  visibility, scrolling and animations without any code. They are kept in local tables, never in fields. The
  glow hooks `SetItemButtonBorder` and `SetItemButtonBorderVertexColor` rather than
  `SetItemButtonQuality`: the merchant window calls the button's own quality method, which bypasses
  that global, but every path ends in the border functions, and they carry the final color, so no
  quality table is needed. It copies the border's color and leaves out gray and white by color. It is
  anchored to two corners of the border instead of sized, because Blizzard's borders come in many sizes,
  some resized later or not laid out yet when they are first colored. On loot
  rows, the details need room, so the row's own name is moved and its rarity hidden with widget calls, and both are put back
  when the details go; Blizzard sets both only in the row's template. Loot
  rows are hooked on `LootFrameItemElementMixin.Init` at load even while the setting is off, because
  the client copies the mixin to each row when it creates it, and a later hook would miss those
  rows. The texts on item icons need the item, which the border functions aren't told, so they hook
  `SetItemButtonQuality`, and the update functions of the windows that bypass it (merchant) or don't say
  that an item is bound (equipment slots). They are hooked even while off, so that turning them on finds every
  button's item. *Why:* a few hooks cover every window, and nothing follows a scrolling list by hand.

- **D17. Item tooltips are extended through `TooltipDataProcessor.AddTooltipPostCall`.** Calling a
  Blizzard registration function from addon code is normally a write to a Blizzard table by another
  name (see `RegisterGameMenuEscHandler` in D14). This one is built for addons: from insecure code
  it passes the callback to a forbidden frame's attribute handler, keeps it in a table separate from
  Blizzard's own callbacks, and runs it through `securecallfunction` and `forceinsecure`
  (`TooltipDataHandler.lua`). The data it hands over types each line, so a detail is added only when
  no line of that type is there, without parsing text or assuming what the client shows. *Why:* one
  callback covers every item tooltip, and also runs when Blizzard rebuilds one, which hooks on each
  `Set*` method would miss. **One price in tooltips** empties the lines other
  addons add with the same vendor price and keeps the first, which is Blizzard's where there is one, so Blizzard's
  part of a tooltip is never changed (P1). `AddLinePreCall` could leave Blizzard's line out instead, but
  then the price has to be put back wherever no addon shows it.

- **D18. The pet's auras come from Blizzard's custom aura container; its cast bar is TinyTweaks' own.**
  In combat the client refuses aura reads by addon code (`GetUnitAuras` raises), so an addon can't
  draw a pet's buffs from data. `CustomAuraContainerTemplate` (`Blizzard_AuraContainer`) is made for
  this: Blizzard's secure code reads the auras and fills, shows and lays out buttons whose parts the
  addon built. TinyTweaks never learns how many icons there are, but a frame
  created with `DisableUntrustedLayoutScriptsTemplate` may be anchored to the container, so the cast
  bar hangs from the last row. The icons include
  debuffs too and takes the place of Blizzard's own debuff icons, which get alpha 0 while it's on;
  leaving them would keep a usually empty row between the pet frame and everything else. Setting
  `PetFrame.showBuffs` or `PetCastingBarFrame.showCastbar` would be less code, but Blizzard's code
  reads both, so that would taint it. The cast bar uses the art of the player's
  cast bar, scaled as a whole to its height with only the middle stretched (nine-slice margins), since
  squeezing it to a narrower bar blurs it; the client moves
  it from a duration object (`SetTimerDuration`), without an `OnUpdate`. *Why:* it is the only
  shape that works in combat without changing what Blizzard's code reads.

- **D19. The features in the settings window are on by default.** A new install shows the threat
  meter, the pet's buffs and cast bar, the compact quest tracker with its count, the waypoint marker,
  the quality glow and the item details at once, and resets return to that. A feature's key is stored
  only while it is off (`false`), so an absent key means on. Per-layout Edit Mode tweaks still start
  at zero or off (P5): they move Blizzard's frames, and only the player knows where to. *Why:* a
  player installs the addon for these features, and features that start off stay unknown until the
  settings are opened. The cost is that the UI looks different from Blizzard's right after
  installing, and that the hooks of every feature are added at load; each one can be turned off, and
  then leaves Blizzard's UI as it was. One exception: grouping quests by zone (D23) is off by default,
  because it changes the order of the player's quests, not only how they look.

- **D20. The flight timer is TinyTweaks' own frame in Edit Mode, with bundled times that the player's
  flights correct.** The client tells addons no flight time, so the times are measured ones: InFlight's
  Classic Era and WoW Forever tables (MIT, with its notice in `FlightTimes.lua`), then the player's own
  where they differ. They are keyed by faction, since a route between the same two nodes can go
  through other stops for each. Computing times from the map was the alternative; it would need the
  flight paths' curves, which the client doesn't give. The bar can't be registered as an Edit Mode system: that
  writes Blizzard's list of systems, and every pass over it would then run tainted (P2). So the bar
  shows itself while Edit Mode is open, in the art of Blizzard's selection border, and saves its place and
  look at once, per layout (D5). It reads the grid and
  Edit Mode's Snap setting and snaps by the same rules as Blizzard's frames, to the grid and the screen but not to
  other frames. Save and Revert don't cover it. Its only
  switch, account-wide, is a check box in a TinyTweaks section below Edit Mode's window, anchored to it and not its child, since
  Blizzard's layout code iterates those (D2). One border goes around both, and `SetAlpha` hides the window's
  own meanwhile, so the two look like one window. The settings window has no switch for it, unlike other account-wide settings
  (D15): a player looks for it where its place and look are changed, and two switches would be one too many. Its options panel uses the settings
  window's controls through `ns:CreateControls`, which Options defines and modules call only after every file
  has loaded, rather than a third copy of the slider and value box (P3). `UnitOnTaxi` has no
  event of its own and the text counts seconds, so an `OnUpdate` (T3) runs from the click on the flight map
  to the landing, throttled to 0.2 s; `tests/invariants/budget_spec.lua` pins that. A `/reload` ends the
  addon's state but not the flight, so the flight is stored at `PLAYER_LOGOUT` and taken up again if the next
  `PLAYER_ENTERING_WORLD` is a reload's. `GetTime` goes on across a reload; after a logout nobody knows how
  much of the flight is left, so it is dropped. *Why:* it gives a
  countdown from the first flight without touching Blizzard's Edit Mode state.

- **D21. Per-layout data follows its layout.** Storage is keyed by the layout's name (D5), because Blizzard
  gives layouts no lasting ID. So a rename moves the data, a copy (saving changes to a preset included)
  gets its own, a delete removes it, and an imported layout starts without any. `Core` notes the layouts
  when Blizzard's manager opens the dialog for one of these, and compares them with the layouts at the next
  save, in a post-hook on `PrepareSystemsForSave`. *Why:* that is the save's first step, so the data is in
  place before the client applies the layouts; a post-hook on `RenameLayout` or `MakeNewLayout` runs after
  the save, and could be too late.
- **D22. Waypoints are the player's one map pin, set by `/way` and by a stand-in for TomTom.** The client
  holds, draws and tracks one pin, so TinyTweaks stores and draws nothing of its own: a new waypoint replaces
  the last one, and there is no list, title, arrow or minimap pin. Rejected: a queue of waypoints, which
  needs saved data for points the map can't show. Other addons offer waypoints only while a global named
  `TomTom` has `AddWaypoint`, so TinyTweaks provides one with that and `RemoveWaypoint`. It is decided at
  `PLAYER_LOGIN`, when every enabled addon has loaded: if something else provides `TomTom`, TinyTweaks adds
  neither the global nor `/way`. This makes three exceptions: the globals `TomTom` and
  `SLASH_TINYTWEAKS_WAY1`, and a key in Blizzard's `SlashCmdList`. That table is Blizzard's registry for addon
  commands; it is global because addons use it directly (`SlashCommandsRegistry.lua`), secure commands are
  kept in a separate private table that is looked up first, and Blizzard reads addon entries inside
  `secureexecuterange` (`ChatFrameUtil.lua`, `ImportListToHash`), which contains their taint. Neither has a
  switch in the settings (compare D19), because neither does anything until the player types the command or
  clicks another addon's waypoint. Known risk: a pin set while the world map is open is redrawn inside our
  call (D13), possibly tainted. Waiting for the map to close would make waypoints clicked on the map seem
  broken, so the pin is set at once; playing showed no blocked action, but no taint.log confirms it.
  *Why:* `/way` and other addons' waypoints are what players keep TomTom for once the native marker shows
  the way.
- **D23. Quests are grouped by zone by re-hanging Blizzard's blocks after its layout.** Blizzard builds the
  list of quests in file-local order and hangs each block from the one before. Changing that order means
  replacing its functions or changing the player's tracked quests (untracking and tracking them again, which
  is saved, animates and is undone by Blizzard's own sort on every zone change); both are out. So Blizzard
  lays out as always, and once it sizes the section, TinyTweaks repeats `SetPoint` on the same blocks in the
  order of the zones, with its own row for each zone's name, and corrects the section's height as D12 does.
  This can't make a circle of anchors with Blizzard's: a layout clears a block's points before placing it and
  only hangs it from blocks placed in the same layout. The zone is the quest's header in the quest log
  (`GetHeaderIndexForQuest`), which is localized and needs no quest data. The rows are children of the Quests
  section's `ContentsFrame`, not of `UIParent`: it is a plain frame, not a layout frame, and the rows then
  collapse, hide and scale with it. Only gamepad navigation walks its children, to collect the buttons it can
  select (`Utility.FindButtons` in `Blizzard_GamepadSmartNavigation`). It expects addon frames and reads their
  fields and scripts behind `securecallfunction`; that this leaves no taint is read from the source, not checked
  in game with a gamepad.
  For Blizzard to count the zones' rows before it decides what fits, a post-hook on a title's `SetText` makes
  the first title of each zone taller while Blizzard measures it, the counterpart of the cut in D12. Another
  addon may set the same text again before Blizzard measures it (seen in game: ForeverQuestTint marks titles with
  two more `SetText` calls), so the hook first takes back the height it gave, or it would measure its own room as
  text and leave a hole that size. A text set after the layout changes nothing, since Blizzard has counted it.
  A zone's row uses the art, font, button side and scale of a section's header: plain text on the game world was
  hard to read, and a button on the left didn't match the others. It is only less tall and its band fainter, so
  that it reads as a level below the sections. The band is cut off at the top, where its shadow fades
  out, and never scaled: squeezing it showed in game, also with slice margins to keep its line.
  The quests of a collapsed zone are placed far above the screen instead of being hidden. Blizzard's
  finished objectives wait for an animation's `OnFinished`, which can't be relied on for a hidden line, and
  a quest's item button and bars are children of the section that only hang from the block. Their texts are
  cut so that other quests get the room; the gaps (10 a quest, 4 a line) stay counted. Collapsed zones are
  account-wide like every setting in the window, by name. Known limit: a gamepad follows Blizzard's own list of
  quests, so it can select a quest of a collapsed zone, out of sight.

## Sources

- Chris Lattner, "LLVM", *The Architecture of Open Source Applications* (library-based
  design, focused regression tests, not punishing simple clients) —
  <https://aosabook.org/en/v1/llvm.html>
- Chris Lattner, Swift Concurrency Manifesto (safe by default, a structured right way, a
  pathway for existing code) — <https://gist.github.com/lattner/31ed37682ef1576b16bca1432ea9f782>
- Chris Lattner, ATP 205 interview (progressive disclosure of complexity) —
  <https://atp.fm/205-chris-lattner-interview-transcript>
- LLVM Developer Policy (small changes, test cases, revert to green; a community policy,
  not Lattner's own words) — <https://llvm.org/docs/DeveloperPolicy.html>
- Lattner et al., "MLIR: Scaling Compiler Infrastructure for Domain Specific Computation"
  (progressive lowering) — <https://arxiv.org/abs/2002.11054>
- Chris Lattner, "Amazing feats of Clang error recovery" (diagnostics) —
  <https://blog.llvm.org/2010/04/amazing-feats-of-clang-error-recovery.html>
- LLVM Testing Guide (`lit`, `FileCheck`) — <https://llvm.org/docs/TestingGuide.html>
- Gary Bernhardt, "Boundaries" (2012) (functional core, imperative shell)
- Taint model: <https://warcraft.wiki.gg/wiki/Secure_Execution_and_Tainting>,
  <https://warcraft.wiki.gg/wiki/API_hooksecurefunc>

Not sourced as Lattner's own words, so not quoted as such here: "pay only for what you
use" (Stroustrup's zero-overhead principle) and "make the right thing easy".
