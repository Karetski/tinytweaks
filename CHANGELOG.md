# Changelog

Player-facing changes, newest first. Add an entry under *Unreleased* with every change a
player can notice; development tooling and refactors don't belong here.

## Unreleased

- The new features below are on from the start, right after installing or updating. Turn off the ones
  you don't want in the TinyTweaks settings.
- Typed sizes, offsets, the raid grid and the flight timer are now saved with Edit Mode's **Save** button, undone with its
  Revert buttons, and you're asked before unsaved changes are lost, as with the game's own settings.
- Reverting a drag or a slider in Edit Mode brings back the offset or typed size it had replaced.
- The raid frames no longer jump to the top of the screen when you save in Edit Mode while they're hidden there, a
  bug in the game itself.
- Reset settings to their defaults: one section with **Reset** next to its title, a whole tab with
  the arrow next to the window's X, or everything with **Reset All** on the General tab. Each asks for a
  second click to confirm, and what you changed in Edit Mode stays.
- Flight timer: an orange bar during flight paths with where you're flying to and the time left. It knows
  most routes from the start and learns the rest, and corrects wrong times, as you fly. After **Request Stop** it counts down to the next flight master on the way. Open Edit Mode
  to drag it, with red lines that show what it snaps to, and click it there to set its scale, width and offset or hide the destination. Turn it off by
  unchecking **Flight Timer** under TinyTweaks at the bottom of the Edit Mode window.
- Flight times at flight masters: point at a destination to see how long the flight takes. They turn on and off
  with the flight timer.
- Pet frame: your pet's buffs and debuffs, with their remaining time and stacks, and a cast bar for
  its casts and channels, right below the pet frame. Turn them off with **Show pet buffs/debuffs** and
  **Show pet cast bar** on the Combat tab of the settings, and pick how many fit a row,
  their size and spacing, the cast bar's side, width and distance from them, and the distance from the pet frame.
- Quality glow: a bright glow in the quality color inside the border of uncommon and better items,
  in your bags, on your character and in most other windows that show items. Turn it off with
  **Show quality glow** on the new Items tab of the settings.
- Item details: how an item binds, its type and slot, its item level in its quality color and its vendor price. They show
  in the loot window (**Show in loot window**), on item icons in your bags and most other windows, with how it
  binds and its level (**Show on item icons**), and in item tooltips, where only what the game leaves
  out is added (**Show in tooltips**). Turn off any of them and pick the details
  under Item Details on the Items tab, where a sample loot window shows how they look, tooltips included.
- One sell price: when other addons add a vendor price to an item tooltip that already has the game's,
  only the first addon's is left. Turn it off with **One price in tooltips** on the Items tab.
- Waypoint marker: the game's own marker in the world for your tracked map pin or quest, with
  its distance. Ctrl-click the world map to place a pin, then click the pin to track it. Turn it off
  with **Show waypoint marker** on the Map & Quests tab of the settings. Once you're
  closer than **Hide within** (20 yards by default), a pin is removed and a quest's marker fades out. A quest's
  marker also hides inside the quest's area. The marker stays hidden while the target is on another continent.
- Waypoints: type `/way 49 50`, or `/way The Barrens 49 50` for another zone, to place the game's map pin
  and track it, and `/way clear` to remove it. Addons that send waypoints to TomTom, such as Questie, set the
  same pin. While TomTom is enabled, it handles both instead.
- Turning addons on and off: type `/addon Questie`, with the name of the addon's folder, to turn an addon on or off
  for your character and reload the UI. It works in a macro too.
- Compact quest tracker: smaller headers in the objective tracker ("All Objectives", "Quests" and
  the other sections), with the quests moved up into the room they leave. Turn it off with
  **Compact quest tracker** on the Map & Quests tab of the settings. **Compact completed quests**
  below it also shortens quests that are ready to turn in to just their title, so more quests fit.
- Quest count: how many quests are in your quest log and how many fit, such as 12/40, on the "Quests"
  header of the objective tracker. Turn it off with **Show quest count** on the Map & Quests tab.
- Scrolling quests: while not all tracked quests fit in the objective tracker, the mouse wheel scrolls them, and
  lines above and below say how many more there are. Turn it off with **Scroll quests** on the Map & Quests tab.
- Quests by zone: the quests in the objective tracker under the name of their zone, in alphabetical
  order. Click a zone's name to collapse or expand it. Off by default; turn it on with **Group quests by
  zone** on the Map & Quests tab. **Current zone first** below it, also off by default, keeps the zone you're in
  at the top. When not all quests fit and **Scroll quests** is off, the ones further up
  in the list go first.
- Threat meter: a short list next to the Target frame of who in your group has the most threat
  on your target while you're in combat, and your own threat, each player with their class icon
  and group role.
  Pets are listed too, in shorter rows like their owner's with an icon of their kind. Turn it off with **Show threat
  meter** on the Combat tab of the settings, and pick how many rows it shows, how wide they are,
  the side of the Target frame it sits on and how far from it, and whether it shows roles.
- TinyTweaks settings, in their own window that works in combat too: drag it anywhere (**Reset**
  puts it back), close it with Escape. Settings are on tabs (General, Combat, Map & Quests, Items); each
  number has a slider and a box to type the value, and settings that depend on another one are
  grayed out until it's on. A minimap button opens and closes the window; drag it around the
  minimap's edge, or hide it on the General tab. Options → AddOns → TinyTweaks has an **Open
  Settings** button too.
- Typed sizes no longer run Blizzard's Edit Mode code, which could taint Edit Mode. Frames keep
  their position on screen when you type a size.
- Frames that Blizzard lines up automatically get a size box only after you move them out of
  their default position, and the Party frame gets none while the game forces its scale.
- A typed size no longer leaves the Focus frame, Boss frames or cast bar at the wrong size after you turn off
  their larger size or lock the cast bar to the Player Frame.
- A cast bar locked to the Player Frame no longer ends up over what shows below that frame.
- Number boxes in Edit Mode only take plain numbers, and the raid grid's spacing boxes take a decimal comma.
- Renaming an Edit Mode layout keeps its typed values, offsets, raid group grid and flight timer. A copy of
  a layout gets them too, and deleting a layout removes them.
- Position offset: the party, raid, player, target and focus frames and the action bars can be offset from their
  default position, without dragging them first.
- Position offset: when a frame can't take an offset, the Position panel now says why below the sliders.
- Raid group grid: with *Down*, Columns now steps through every count from 1 to 8 instead of
  jumping from 4 to 8. With 5 to 7 columns, the first columns hold one group more than the rest.
- Raid group grid: the note at the bottom of the Group Layout panel no longer overlaps its border.

## 0.1.0

- Finer Edit Mode values: type exact size, scale or opacity values into supported Edit
  Mode sliders, saved per layout.
- Position offset: move a frame by an exact X/Y offset from where Edit Mode pinned it,
  saved per layout.
- Raid group grid: arrange raid groups 1–8 in a grid with a chosen column count, fill
  order, starting corner and spacing.
