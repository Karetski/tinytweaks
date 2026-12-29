# Architecture

TinyTweaks makes small changes to World of Warcraft's native UI (Interface 16001, the
"Forever" client). This document is the project's design rubric: the principles every
change is reviewed against, the shape of the code, the storage model, and the record of
decisions that are not obvious from the code. Review skills (`addon-review`,
`principle-review`) read it as the source of truth.

Companion documents: [TESTING.md](TESTING.md) (how changes are verified) and
[PERFORMANCE.md](PERFORMANCE.md) (budgets and measurement), and [TAINT.md](TAINT.md) (the taint
contract).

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
  are the settings window's name in `UISpecialFrames`, Blizzard's list for Escape (D14), and `/way` and
  `/addon` in `SlashCmdList`, Blizzard's registry for addon commands (D22, D31).
- Never call a Blizzard function that changes Edit Mode state, except `ClearSelectedSystem` outside
  combat (D3). Re-do only the *widget* call Blizzard's handler makes, through the original
  widget methods: `SetAlpha`, and on
  system frames `SetScaleBase`, `SetPointBase` and `ClearAllPointsBase`. Blizzard replaces
  `SetScale`, `SetPoint` and `ClearAllPoints` on system frames with Lua overrides.
- TinyTweaks frames are parented to `UIParent` and anchored to Blizzard frames, never
  parented into Blizzard layout frames.
- Addon code never touches protected frames in combat; work is deferred to
  `PLAYER_REGEN_ENABLED`. One exception runs as Blizzard's code: the snippet that keeps action bar offsets (D29).

The emulator in `tests/emulator/` raises on any write to a Blizzard-owned table and any
call to a guarded Blizzard method, and `tools/check.py` lints for the same patterns. A
rule the build cannot enforce is a wish; when a new hazard is discovered, it becomes a
check, not a comment.

### P3. Library-based design

*Inspiration: LLVM "was designed as a set of reusable libraries with well-defined
interfaces" (Lattner, AOSA). Tools are assembled from the libraries they need.*

The addon is layers of small files. `src/core/` handles events, errors, storage and Edit Mode; `src/ui/`, on top of
it, has the controls, panels and art several places use; `src/settings/` the settings window. Each feature is one
folder in `src/features/` that uses those three. Features never reference each other. Files share code only through
the `ns` namespace, so what a folder adds to it is its interface. This keeps every feature independently
removable and testable, and is why disabling a feature can never break another. `tools/check.py` checks each
use of `ns` against the layers.

- **Forbids:** feature → feature references; a layer using one above it; feature logic outside
  `src/features/`; a helper copied into a third place (the third copy moves into `src/core/` or `src/ui/`).
- **Red flag:** a feature's name anywhere in `src/core/`, `src/ui/` or `src/settings/`.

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
model). Re-entrancy is guarded explicitly (`reflowing`). The same goes between modules: `src/core/` runs
each module's `Init`, each event handler and each piece of work queued for the end of combat through
`ns.Try`, so one that fails doesn't stop the next. Whether an error in a `hooksecurefunc` hook would stop
the Blizzard code that called the hooked function isn't established for this client: the emulator records
it and carries on. So don't rely on it either way: a hook that does more than a few calls uses `ns.Try`. Script
hooks (`HookScript`) run after Blizzard's handler and need none.

### P9. Explicit, versioned storage

*Inspiration: Lattner: "We cannot build a conceptually beautiful new world without also
building a pathway to get existing apps into it." Once data is written, its format is a
contract with every player who has it.*

SavedVariables outlive the code that wrote them. Each feature documents its format (see *Storage*). Every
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

We cannot run the game in CI, so the emulator in `tests/emulator/` is how changes are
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
TinyTweaks.toc          load order: core, ui, settings, features
src/core/               events, errors, values, storage, layouts, Edit Mode
src/ui/                 the controls, panels and art that several places use
src/features/<Name>/    one feature each: <Name>.lua, its data, and DESIGN.md for its decisions
src/settings/           the settings window, its tabs of its own, the minimap button, the page under Options → AddOns
tests/                  runner, emulator/ (one file per area of Blizzard's UI), and specs laid out like src/
tools/check.py          layout, TOC parity, taint-contract lint, agent setup
docs/                   this rubric, taint, testing, performance
```

The TOC is the only list of files, and each file's opening comment the only description of it: a list
anywhere else has to be edited with every feature and drifts. The same goes for every fact: a feature's
behavior, storage and taint notes are in its opening comment, its reasons in its `DESIGN.md`, and what
the player sees in `README.md`.

### Module anatomy

A feature starts as one file, `<Name>.lua`. When it takes on a second job, it becomes several, split by which state
each part owns: a file keeps its state in locals, with the functions and Blizzard hooks that change it.
`<Name>.lua` comes first in the TOC. It has the doc block, the storage, the settings and `Init`, and creates the
table the other files add to and call each other through:

```lua
local M = {}
ns.<Name> = M -- shared by this folder's files only
table.insert(ns.modules, M)
```

What a file adds to `M` exists only once that file has loaded, so `<Name>.lua` uses it inside functions, never
while loading.

A module has the same order everywhere, so a reader always knows where to look:

1. **Doc block**: what the feature does, the model (what is stored, when it applies, when
   it invalidates), **Taint notes** (which Blizzard code it touches and why that is safe).
2. **Registration**: `local M = {}; table.insert(ns.modules, M)`.
3. **Constants and storage access** (`Get…` accessors over `ns:GetLayoutDB`, `Store…` functions for `ns:ChangeLayout`).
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
Change in Edit Mode          → ns:ChangeLayout → draft → shown at once, stored when Edit Mode saves
Layout switch / revert       → draft dropped → UpdateSystems post-hook → re-validate every delta
```

### Storage

```lua
TinyTweaksDB = {
	layouts = {
		-- "<layoutType>:<layoutName>", plus ":<character>-<realm>" for character layouts
		[layoutKey] = { [key] = ... }, -- per Edit Mode layout: ns:GetLayoutDB to read, ns:ChangeLayout to change
	},
	[key] = { ... }, -- account-wide: ns.AccountSettings
}
```

Each key belongs to one feature, and its format is in the comment at the top of that feature's code, under
*Stored*. A feature never reads another's keys. Whatever is at its default isn't stored, and neither is a table
with nothing in it.

## Dependency direction

```
Blizzard UI (read-only, post-hooked)
        ↑ reads / hooks
src/core/  ←  src/ui/  ←  src/settings/  ←  src/features/<Name>/
```

Arrows point at what a folder depends on; it may skip layers. Nothing depends on a feature. The TOC loads files
in the same order.

## Conformance backlog

Where the proof-of-concept code departs from the principles above, ranked by value. Each
item is its own commit, done when the area is next touched, with the specs
green before and after (the suite characterizes current behavior, so these are safe
refactors).

1. **What is above the limits.** `tools/check.py` warns about files with more than 500 lines of code, and
   `.luacheckrc` lists the files with a function above the cap on branches. Split them when the area is next
   touched, and take them off the list.
2. **`UpdatePanel` runs several times per selection** (it is hooked on `UpdateSettings`,
   `AttachToSystemFrame`, `OnShow`, `UpdateDialog`, `UpdateRaidContainerFlow`,
   `UpdateSystems`). Coalesce to once per frame if measurement shows a cost (P6).

## Decision log

Durable decisions that the code alone does not explain. Add an entry when a decision is
made; change an entry only by superseding it.

Here are those about the whole addon. One about a single feature is in that feature's `DESIGN.md`, next to
its code, and those about the settings window are in `src/settings/DESIGN.md`. The numbers are one series, so
`grep -rn "D14\." docs src` finds any of them; `tools/check.py` checks that each one referred to exists once.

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
  The question about unsaved changes (D27) calls it too, as Blizzard does before its own.
  Blizzard does that function's work through a secure delegate then (`EditModeManager.lua`), which runs it
  untainted whoever calls it. In combat it would run tainted, so the timer's options don't open instead.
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
- **D19. The features in the settings window are on by default.** A new install shows the threat
  meter, the pet's buffs and cast bar, the compact quest tracker with its count, the waypoint marker,
  the quality glow and the item details at once, and resets return to that. A feature's key is stored
  only while it is off (`false`), so an absent key means on. Per-layout Edit Mode tweaks still start
  at zero or off (P5): they move Blizzard's frames, and only the player knows where to. *Why:* a
  player installs the addon for these features, and features that start off stay unknown until the
  settings are opened. The cost is that the UI looks different from Blizzard's right after
  installing, and that the hooks of every feature are added at load; each one can be turned off, and
  then leaves Blizzard's UI as it was. One exception: grouping quests by zone and putting the current zone
  first (D23) are off by default, because they change the order of the player's quests, not only how they look.
- **D21. Per-layout data follows its layout.** Storage is keyed by the layout's name (D5), because Blizzard
  gives layouts no lasting ID. So a rename moves the data, a copy (saving changes to a preset included)
  gets its own, a delete removes it, and an imported layout starts without any. `LayoutSaves.lua` notes the layouts
  when Blizzard's manager opens the dialog for one of these, and compares them with the layouts at the next
  save, in a post-hook on `PrepareSystemsForSave`. *Why:* that is the save's first step, so the data is in
  place before the client applies the layouts; a post-hook on `RenameLayout` or `MakeNewLayout` runs after
  the save, and could be too late.
- **D24. Code is laid out by feature, and layers under it.** Each feature has a folder of its own in
  `src/features/`; what several need is in `src/core/` or `src/ui/`. `tools/check.py` keeps addon code in `src/`,
  every file there in the TOC, and each folder's use of `ns` within the layers (P3). It warns about long files,
  since a hard limit leads to bad splits, and `.luacheckrc` caps a function's branches, with a listed ceiling for each file that is
  still above the cap. *Why:* with every file at the root, nothing showed what was shared and what belonged to one
  feature, and lists of files in the docs had to be edited with every feature.
- **D27. Changes in Edit Mode are a draft, saved, reverted and asked about like Blizzard's.** TinyTweaks' offsets, typed sizes, raid
  grid and flight timer sit among Blizzard's own settings, so players expect one Save and one Revert for all of them. Storing
  at once also lost data: a drag drops a frame's offset, and reverting the drag didn't bring it back. So while Edit Mode is
  open, `ns:ChangeLayout` changes a draft of the layout's data, and `ns:GetLayoutDB` reads it.
  Blizzard's list of unsaved changes can't have ours: its `hasActiveChanges` flag is read by the code that saves, closes and
  switches layouts, which would then run tainted (P2). Its buttons are enabled for a draft with `SetEnabled`, a widget call
  whose scripts only change textures, and a click runs Blizzard's code. The draft is stored in `PrepareSystemsForSave`, the first step
  of every save, and dropped in `InitSystemAnchors`, with which every layout Blizzard applies begins: after a revert, as Edit
  Mode closes, on a switch. Its own unsaved changes are gone at that point too, and the features find the stored data as it goes
  through its frames, so a revert needs no code of theirs. Only a single frame's revert does (`ns:AddFramePart`).
  Blizzard asks about unsaved changes only when it has some; its answer then counts for ours. When only TinyTweaks has changes,
  a button without looks lies over the X, with Escape bound to it, and asks in Blizzard's looks and words before anything closes.
  The answers press Blizzard's own buttons through `InsecureActionButtonTemplate`, so its code closes and saves untainted.
  Two differences remain. A layout picked in the list is switched before anything of ours can run, so the question comes
  right after, and Cancel switches back. In combat bindings can't change and buttons can't be pressed for the player, so closing
  keeps the changes. Rejected: setting Blizzard's flag; asking only after Edit Mode has closed, which has no way back; keeping
  changes on closing without a question. All three were considered or tried for the flight timer. The button over the X has a global name
  (`TinyTweaksEditModeClose`), because a binding needs one. *Why:* anything between storing at once and behaving like
  Blizzard's settings was confusing in use.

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
