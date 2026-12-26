# Design of the settings window

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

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
  the minimap button's budgets pin both.

- **D10. Modules add their own sections to the settings page.** *(Superseded by D15.)* A module whose settings belong
  on the page (D9) registers a builder with `ns:AddPageSection`; Options builds the page once in
  its `Init`, which runs last, and stacks the sections between its minimap checkbox and Debug.
  The module owns its controls, storage keys and refresh (its section's `OnShow`). *Why:* P3
  forbids module-to-module references and a module reading another's keys, so Options can't
  own a feature's checkbox; a registry in `Core` keeps each feature removable on its own.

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
  The window builds, lays out and refreshes every control, so a module writes no settings UI. A
  control can depend on a toggle (`dependsOn`: indented, disabled while it is off) or carry its
  own reason to be disabled (`disabled`), which its tooltip shows (P12). Tabs are a fixed list in
  `Window.lua` (General, Combat, Map & Quests, Items, Debug); a tab with no section isn't shown. When to use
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
