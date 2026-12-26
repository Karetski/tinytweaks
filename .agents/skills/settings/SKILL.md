---
name: settings
description: How to add, change, move or remove a setting in the TinyTweaks settings window — which tab and section it belongs in, which of the four controls to use (toggle, number, choice, button) and how to declare it with ns:AddSettings, how it is stored, labels and tooltips, disabled states, previews, and the tests every setting needs. Use when a feature gets an addon-wide option, when a setting's label, range, default, tab or control changes, when a section or tab is added, or when reviewing a settings change. Not for the per-frame panels next to the Edit Mode dialog.
---

# settings

TinyTweaks has one place for addon-wide settings: the settings window (`src/settings/`,
decisions D14 and D15 in `docs/ARCHITECTURE.md`). Modules declare their settings as data;
`src/ui/Controls.lua` builds every control. A module never creates settings widgets itself.

## 1. Does it belong in the window?

| The setting… | Goes |
|---|---|
| applies to one Edit Mode frame, stored per layout (offsets, raid grid) | next to that frame's Edit Mode dialog (D1), not here |
| applies to the whole addon or a feature, stored account-wide | in the window: this skill |
| is a one-off action (reset, reload) | in the window, as a `button` |

A feature in the window starts on and can be turned off; per-layout Edit Mode tweaks start
at zero or off (decision D19). If a new setting needs neither a
toggle, a number, a choice nor a button, stop and ask the user (section 4).

## 2. Tabs and sections

**Tabs** are a fixed list in `src/settings/Window.lua` (`TABS`), shown in that order; a tab with no
section is hidden.

| Tab | Holds |
|---|---|
| General | the addon itself: minimap button, window position |
| Combat | what shows or matters in combat, such as units and threat |
| Map & Quests | the map, navigation, the objective tracker |
| Items | how items look wherever the game shows them, and the loot window |
| Debug | developer settings; only while the dev recorder is installed |

- Put a section on the tab whose theme fits the player's question ("where do I change the
  threat meter?"), not on the tab of the code it touches.
- A new tab is a gestalt change: propose it to the user first. Add one only when a theme
  would hold two or more sections, or a section fits no tab. Then add it to `TABS`, the
  README's settings list, and `tabNames` expectations in `tests/settings/settings_spec.lua`.
- A tab's content must fit the window without scrolling. When it no longer does, split the
  tab (ask first) rather than shrinking rows.

**Sections**: one per feature, titled with the feature's name in Title Case ("Threat
Meter"). Only the window's own sections (General, Debug) go untitled. Sections appear in TOC
order of the modules that add them.

Inside a section, order controls as:

1. the feature's on/off `toggle` ("Show threat meter"); every other control `dependsOn` it;
2. what it shows (counts, which things are included);
3. how it looks (sizes);
4. where it sits (side, padding);
5. extra inclusions/exclusions ("Include pets"), unless they belong with 2.

## 3. Declare it

```lua
local Get, Set = ns.AccountSettings("threatMeter", { enabled = true, rows = 5 }) -- every key's default

local enable = {
	kind = "toggle",
	label = "Show threat meter",
	tooltip = "Lists who has the most threat on your target, next to the Target frame while you're in combat.",
	default = true,
	get = function()
		return Get("enabled")
	end,
	set = function(on)
		Set("enabled", on)
		SetWatching(on)
	end,
}

local settings = {
	tab = "Combat",
	title = "Threat Meter",
	onShow = Update, -- optional: the section came on screen (window opened, tab picked)
	onHide = Update, -- optional: it left the screen
	controls = { enable, --[[ more controls, each with dependsOn = enable ]] },
}

function M:Init()
	if not HasThreatAPI() then
		return -- no capability, no section (P7); an empty tab disappears with it
	end
	ns:AddSettings(settings)
end
```

Add the section from `M:Init()` (the window is built on first open, after every Init).
`ns:IsSettingsShown(settings)` tells whether the section is on screen; read it each time
rather than keeping a flag (the threat meter's preview does this).

## 4. The controls

A number setting whose range is declared as a spec, `{ key, min, max, default, step?, unit? }`, gets its control from
`ns.NumberControl(spec, label, tooltip, get, set)`.

Every control has `kind`, `label`, `tooltip`, and optionally `dependsOn` and `disabled`.
Every toggle, number and choice also has `default`: the value `get` returns on a new
install. The section, tab and Reset All resets call `set(default)`; a setting without a
`default` is never reset (only Debug's recording toggle). A `button` with `confirm = true`
needs a second click. A stored setting without a control goes in the section's
`unlisted = { { get, set, default }, … }` so that resets cover it.
These four kinds are the whole set:

| Kind | Use for | Fields | Looks like |
|---|---|---|---|
| `toggle` | on/off: a feature, an inclusion | `get() → bool`, `set(bool)` | check button |
| `number` | any whole number in a range: counts, sizes, distances, offsets | `get() → n`, `set(n)`, `min`, `max`, `step?` (1), `unit?` ("yd") | slider with steppers, plus a box to type the value |
| `choice` | one of 2–4 named options | `get() → value`, `set(value)`, `options = { { value, label }, … }` | buttons side by side, the selected one lit |
| `button` | an action, not a state: reset, reload | `text`, `run()`, `confirm?` | push button |

Choosing:

- Two states → `toggle`, even if the stored value isn't a boolean (map it in get/set).
- A count, size or distance → `number`, never a stepper or a lone text box. Leave `step` at
  1 unless finer values make no difference to the player (yards in tens); typed values snap
  to it too.
- Named options → `choice`. Keep option labels to one short word ("Above", "Left").
  Five or more options don't fit: ask the user. A dropdown is not in the set; Blizzard's
  menu system would first need research for taint (`blizzard-source`, `taint-safety`).
- A setting that takes effect only after something else happens (a reload) → a `button`
  that does it, disabled with a reason until it's needed (Debug's Reload UI).

Disabled states (P12, "disabled controls say why"):

- `dependsOn = <toggle>`: indented under that toggle, disabled while it's off, with the
  reason `Turn on "<toggle label>" first.` generated for you. Use it for every control that
  does nothing while its feature is off.
- `disabled = function() return reason or nil end`: any other condition; return a short
  sentence that says why ("The window is in the middle of the screen."). Never disable a
  control without a reason.

Adding a fifth control kind, or changing how one looks, is a gestalt change: ask the user,
then change `src/ui/Controls.lua`, the emulator, `settings_spec.lua`, this table, and D15.

## 5. Behavior contract for get, set and run

- `get` is cheap and has no side effects: it reads storage and returns the default when
  nothing is stored. It runs on every refresh of the window.
- `set` and `run` apply at once: no Apply/OK step. The window calls `set` only with a
  changed value, then refreshes every control, so dependent controls follow.
- Both may run in combat (the window works in combat). Anything that touches a protected
  frame must defer through `ns:RunAfterCombat`.
- A `number`'s `set` receives a whole number already snapped to `step` and clamped to
  `min..max`; don't validate again.

## 6. Storage

- Account-wide, one table per module: `TinyTweaksDB.<feature> = { … }`. Never read another
  module's keys (P3).
- Read and write it with the `Get` and `Set` that `ns.AccountSettings(name, defaults)` returns, called
  once as the file loads. A key is absent while at its default, and the table is absent while every key
  is; the helper takes care of both, also for data saved by an earlier version.
- Document the keys in the module's opening comment, under *Stored*. Changing an existing key's meaning or format needs a migration
  (P9).

## 7. Words

- **Labels**: sentence case, a few words, no colon, no trailing period. They sit in a ~170
  px column: keep under ~22 characters. A feature's toggle starts with a verb ("Show
  waypoint marker", "Compact quest tracker" is the exception that names the mode).
- **Tooltips**: one or two plain sentences in Blizzard's voice saying what changes for the
  player; say what 0 or an extreme means when it isn't obvious ("0 never hides it"). The
  tooltip title is the label, added for you.
- **Units** go in `unit`, not in the label.
- **README**: name the tab and the label in bold ("**Show threat meter** on the **Combat**
  tab"). **CHANGELOG**: an *Unreleased* entry for anything a player can notice.

## 8. Tests

Settings tests live in the feature's spec (`tests/features/<Name>/<Name>_spec.lua`) and
drive the window like a player, through the emulator's helpers:

```lua
local row = world:settingRow("Combat", "Padding")   -- opens the window on the tab
world:typeInto(world:findKind(row, "EditBox"), "24")
world:dragSlider(world:findSlider(row), 12)
world:click(world:settingCheckbox("Combat", "Show threat meter"))
world:click(world:findButton(row, "Below"))          -- a choice's option, or a button's text
world:hover(control)                                 -- { label, tooltip, reason? }
world:closeTinyTweaks()
```

Features are on by default, so a test about turning one on starts from
`wow.new({ saved = wow.featuresOff() })`; add a new feature to that fixture in
`tests/emulator/tinytweaks.lua`.

Cover, for each new or changed setting:

- the default: what the control shows on a new install, and that nothing is stored;
- the change: it applies at once, is stored, and survives `reload` (a new world from the
  saved table); setting it back to the default stores nothing;
- range: a typed value out of range is clamped, a non-number is ignored (number controls);
- dependency: disabled while its toggle is off, with the reason in its tooltip;
- the tooltip's text, at least its title and a key phrase;
- a client without the capability: no section, and no error.

Window-level behavior (tabs, Escape, dragging, the minimap button) is covered in
`tests/settings/settings_spec.lua`; don't repeat it per feature.

## 9. Changing or removing a setting

- **Relabel**: update tests, README and CHANGELOG in the same change; storage is
  untouched.
- **Move to another tab or section**: tests (`settingRow` names the tab), README.
- **Change range or default**: stored values outside the new range are clamped by
  the control only when the player next changes them; clamp on read in `get` if an
  out-of-range value would misbehave, and test a world started from the old saved data.
- **Remove**: drop the control and its storage key; leave a migration that deletes the
  key (idempotent, tested) so old saved data doesn't linger (P9).

## Checklist

- [ ] It belongs in the window (section 1) and on the right tab (section 2).
- [ ] One of the four kinds; on/off toggle first; the rest `dependsOn` it.
- [ ] Every disabled state has a reason.
- [ ] Storage: defaults absent, keys documented, migration if a format changed.
- [ ] `set` is safe in combat.
- [ ] Tests from section 8; `make check` green.
- [ ] README and CHANGELOG updated.
- [ ] Verified in game (`/ingame-verify`), or the hand-off says it was checked against the
      emulator only.
