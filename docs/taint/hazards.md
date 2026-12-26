# Known hazards

Taint and Blizzard-interaction problems found in this project. Each entry: symptom, root
cause, the rule it violates, the fix in place. Add one entry per newly discovered hazard.

## Calling Blizzard's setting code from the addon taints the settings dialog

- **Symptom:** after using a TinyTweaks control, unit frame code fails with secret-value
  errors ("execution tainted by TinyTweaks") until `/reload`; native settings such as raid
  frame size stop applying.
- **Root cause:** calling `UpdateSystemSetting*`, `OnSystemPositionChange` or similar from
  addon code runs the whole settings dialog path tainted, and the dialog then hands
  tainted values to secure unit frame code.
- **Rule:** never call Blizzard functions that change Edit Mode state.
- **Fix:** repeat only the widget call the handler makes (`SetScale`, `SetAlpha`,
  `SetPointBase`). Fine-tune is limited to sliders whose handler is exactly one such call.

## Reading auras from addon code in combat

- **Symptom:** a Lua error in combat, "GetUnitAuras(): Auras cannot be accessed when secret while
  tainted by 'TinyTweaks'", even for the player's own pet. Out of combat the same call works.
- **Root cause:** aura APIs marked `RequiresUnitAuraAccess` refuse tainted callers while auras are
  restricted. They raise; they don't return secret values.
- **Rule:** never read a unit's auras from addon code. Show them with an `AuraContainer` frame and
  `CustomAuraContainerTemplate`, whose secure code reads them and fills buttons the addon built.
- **Fix:** the pet's aura row uses that container (decision D18). The emulator's `GetUnitAuras`
  raises in combat.

## Saving in Edit Mode moves raid frames that aren't visible

- **Symptom:** after a save, the raid frames are at the top of the screen, though nobody moved them. It happens while no raid
  group is visible, with the raid frames hidden in Edit Mode, and unless they are in their default position. Not taint, and
  Blizzard's own bug; TinyTweaks' changes only make saves more frequent.
- **Root cause:** `CompactRaidFrameContainer:RefreshSize` takes the bounds of the visible groups. With none it sets a
  negative size, and the client then reports the container at the top of the screen. A save pins the frame to its `GetTop`
  (`PrepareForSave`, `BreakFrameSnap`).
- **Rule:** a frame's rect is only as good as its size; check it before relying on where the client says a frame is.
- **Fix:** a post-hook on `RefreshSize` gives an empty container 1x1, as Blizzard's `Layout` does, after combat if need be.
  The emulator's `RefreshSize` sets the bad size too.

## Addon children of the settings dialog taint its layout

- **Symptom:** native Edit Mode settings break after the TinyTweaks panel is shown.
- **Root cause:** the settings dialog is a resize-layout frame. Its layout code iterates
  children and reads their fields, so an addon child taints it.
- **Rule:** never parent into a Blizzard layout frame.
- **Fix:** panels are parented to `UIParent`, anchored to the dialog, and shown or hidden
  from `OnShow`/`OnHide` hooks.

## Blizzard's `SetScale`, `SetPoint` and `ClearAllPoints` overrides on system frames

- **Symptom:** Edit Mode taint after typing a size or moving a frame from the addon, possibly in
  unrelated frames. Blizzard code running as TinyTweaks records snaps and marks Edit Mode's
  anchors dirty. For a managed frame in its default position it also re-runs
  `ManageFramePositions`.
- **Root cause:** every Edit Mode system frame replaces `SetScale`, `SetPoint` and
  `ClearAllPoints` with Blizzard Lua (`SetScaleOverride`, `SetPointOverride`,
  `ClearAllPointsOverride`) and keeps the widget methods as `SetScaleBase`, `SetPointBase` and
  `ClearAllPointsBase`. Calling `frame:SetScale(…)` on a system frame therefore runs Blizzard code
  from addon code. The scale override also moves the frame's points to keep it in place, so a
  plain widget `SetScale` without that compensation makes the frame drift.
- **Rule:** on a system frame, call only the `*Base` methods, and repeat whatever part of the
  override matters. If the override does something addon code can't repeat, such as re-running
  a managed container's layout, don't support that case.
- **Fix in place:** `SetScaleKeepingPosition` in `EditModeFineTune.lua` calls `SetScaleBase`,
  then scales each point's offsets by old/new through `SetPointBase`. It skips managed frames in
  their default position. `ApplyOffset` in `EditModePosition.lua` moves frames with
  `SetPointBase`. The emulator flags an addon call to any of the three overrides.

## A frame whose size Blizzard doesn't take from the size slider

- **Symptom:** after a typed size, the Focus or Boss frames with their larger size turned off, or the
  cast bar locked to a scaled player frame, jump to the size slider's value on the next layout update.
- **Root cause:** for these Blizzard's size handler sets another scale (1, 0.75, or the slider's divided
  by the player frame's), and mostly only when the checkbox changes. Restoring `GetSettingValue / 100`
  overwrites it, and nothing puts it back.
- **Rule:** repeat a handler's widget call only under the conditions in which the handler makes it; in
  every other case leave the frame alone. The same goes for anchors: a frame without an offset is
  already where Blizzard wants it, which isn't always its stored pin.
- **Fix in place:** `RestoreFrame` in `EditModeFineTune.lua` restores the slider's value only while the
  handler uses it, or for a managed frame back in its default position. `ApplyOffset` in
  `EditModePosition.lua` moves only frames with an offset. The emulator models the special cases in
  `SizedByBlizzard` and `attachCastBar`.

## Writing Blizzard settings tables

- **Symptom:** tainted saves, or settings that revert.
- **Root cause:** `settingMap` and `dirtySettings` are read by secure save code.
- **Rule:** never write into Blizzard tables.
- **Fix:** TinyTweaks keeps its own values in `TinyTweaksDB`, per layout.

## Hooking a high-frequency layout function

- **Symptom:** dozens of grid re-applications per slider step; visible lag in Edit Mode.
- **Root cause:** `FlowContainer_DoLayout` runs many times per Blizzard re-flow.
- **Rule:** hook the narrowest, least frequent function that guarantees correctness (see
  `docs/PERFORMANCE.md`).
- **Fix:** hook `CompactRaidFrameContainer:LayoutFrames`, which ends every re-flow once.

## Secret anchors (open risk, not yet observed)

- **Symptom to watch for:** Lua errors from `EditModePosition` arithmetic or comparisons
  ("attempt to compare/perform arithmetic on a secret value"), most likely in combat or
  on frames that show combat information.
- **Root cause (per the 12.0 API notes, unverified on the Forever client):** when a widget
  receives a secret value it becomes secret, and secrecy propagates *down* its anchor
  chain. `GetPoint`, `GetWidth` and similar then return secrets to tainted code, and
  tainted code may not compare or do arithmetic on them. Concatenation, `format` and
  passing them back into widget APIs are allowed.
- **Rule:** before doing math on geometry read from a frame that may be secret, check
  `frame.IsAnchoringSecret and frame:IsAnchoringSecret()` or
  `issecretvalue and issecretvalue(v)`, and skip the work when it's secret.
- **Fix in place:** none yet. `ApplyOffset` compares the `GetPoint` point names and uses
  `anchorInfo` offsets (Blizzard's stored values, not widget geometry), which limits the
  exposure. Confirm in game before adding guards.

## Protected raid frames in combat

- **Symptom:** "action blocked" or groups snapping back during combat roster changes.
- **Root cause:** raid frames are protected; widget calls on them are refused in combat.
- **Rule:** defer protected work to `PLAYER_REGEN_ENABLED`.
- **Fix:** during combat Blizzard's layout stands; the grid re-applies when combat ends.

## Opening the settings panel in combat

- **Symptom:** clicking the minimap button in combat does nothing, and each click raises
  `ADDON_ACTION_BLOCKED` naming TinyTweaks and `OpenSettingsPanel()`.
- **Root cause:** `Settings.OpenToCategory` calls `C_SettingsUtil.OpenSettingsPanel`, which
  is restricted (`HasRestrictions`); the client refuses it from addon code in combat.
- **Rule:** never call a restricted API from addon code while `InCombatLockdown()`.
- **Fix:** settings moved to TinyTweaks' own window (decision D14), an addon frame that opens
  in combat; nothing calls `Settings.OpenToCategory` any more, and the emulator still flags
  the call in combat as a blocked action.

## Blizzard's Escape handler registry (avoided, from source)

- **Symptom (expected, not observed):** taint reported on Escape presses, on the game menu,
  or inside a Blizzard load-on-demand addon (Professions, Calendar…) that loads after
  TinyTweaks.
- **Root cause:** `RegisterGameMenuEscHandler` (`Blizzard_GameMenuEsc.lua`) runs as the
  caller: from addon code it writes its file-local `nextOrder` upvalue and inserts into and
  re-sorts its `handlers` table tainted. `ToggleGameMenu` iterates that table on every Escape
  outside any `securecall`, and every later registration reads `nextOrder`.
- **Rule:** never call a Blizzard registration function that stores into Blizzard state; it
  is a write to a Blizzard table by another name.
- **Fix:** the settings window closes on Escape through `UISpecialFrames`, which Blizzard
  reads only inside `securecall("CloseSpecialWindows")` (decision D14).
