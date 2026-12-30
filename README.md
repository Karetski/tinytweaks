# TinyTweaks

Small tweaks for the native UI of World of Warcraft Forever (Interface 16001).

## Features

### Saving in Edit Mode
Everything TinyTweaks adds to Edit Mode (typed sizes, offsets, the raid grid, the flight timer) is saved like the game's own settings: changes show at once and are kept when you click **Save**. **Revert All Changes** undoes them, and so does **Revert Changes** for a single frame. If you close Edit Mode or pick another layout with unsaved changes, you're asked first.

### Finer Edit Mode values
Edit Mode sliders only move in fixed steps. TinyTweaks adds an input box to some size, scale and opacity sliders, so you can type any value and press Enter:

- Size: Bags, Durability, Timer Bars, Vehicle Seat, Archaeology Bar, Group Finder, Loss of Control, Swing Timer, Cast Bar (when not locked to the Player Frame), and Target, Focus, Boss and other unit frames except the Player and Pet frames
- Opacity: unit frames, aura frames, cooldown viewers, personal resource display, Swing Timer

Only sliders that TinyTweaks can apply on its own get a box, so Blizzard's Edit Mode code never runs from the addon. Sliders whose value feeds into Blizzard's layouts (action bar icon size and padding, raid frame width and height, minimap, chat, objective tracker and others) don't get one.

- Frames that Blizzard lines up automatically while they are in their default position (Durability, Vehicle Seat, Archaeology Bar, Swing Timer, Cast Bar, Boss frames) get a size box once you drag them somewhere else. The Party frame gets none while the game forces its scale.
- TinyTweaks stores the typed value per layout. Blizzard's layout keeps the slider's value, so without TinyTweaks the frame uses the slider value.
- Moving the slider again replaces the typed value.

### Position offset
Move a frame away from where it's pinned. A **Position** panel under the selected frame's settings shows:

- **Pinned to**: where Edit Mode placed the frame, such as "Screen center", "Grid line", "Below Player Frame" or "Nothing (placed freely)".
- **X Offset** / **Y Offset**: distance from the pin, as a slider or a typed value. 0 is exactly the pin. Positive X moves right, positive Y moves up.

For example, drag a frame until it snaps to the screen center, then set Y Offset to `-220` to move it straight down while it stays centered.

- Dragging or nudging the frame pins it again and resets the offset to 0.
- Offsets are saved per Edit Mode layout. Blizzard's layout keeps only the pin, so without TinyTweaks the frame sits at its pin.
- When you save, the game pins the party and raid frames to where they are on screen, unless they're in their default position. Their offset is then 0 again, and they stay where they are.
- The party, raid, player, target and focus frames and the action bars can be offset from their default position too. The bars above Action Bar 1 move with it. Other frames in their default position have no pin until you drag them once; the panel says so.
- Action bars keep their offset in combat too. When the game lines up the bars again during a fight, such as when your pet's bar appears, a bar can jump to its default position for a fraction of a second.

### Raid group grid
Arrange the raid groups (1–8) in a grid instead of a single row or column.

- **Columns**: how many columns the grid has; the rows follow from that. With *Down* and 5 to 7
  columns, the first columns hold one group more than the rest (5 columns: 1 3 5 7 8 / 2 4 6)
- **Order**: *Across* fills each row first, *Down* fills each column first
- **Start**: the corner group 1 goes in
- **Spacing**: horizontal and vertical space between groups

| Columns | Order | Start | Result |
|---|---|---|---|
| 4 | Across | Top left | `1 2 3 4` / `5 6 7 8` |
| 2 | Across | Top left | `1 2` / `3 4` / `5 6` / `7 8` |
| 2 | Down | Top left | `1 5` / `2 6` / `3 7` / `4 8` |
| 2 | Across | Bottom right | `8 7` / `6 5` / `4 3` / `2 1` |

Every cell is the size of the largest group. Cells keep their place when a group is empty, so groups never shift. The panel shows a preview of the grid.

Select the raid frames in Edit Mode to open the **Group Layout** panel. It only applies when Groups is set to Separate. Settings are saved per Edit Mode layout.

### Threat meter
A short list next to the Target frame shows who in your party or raid has the most threat on your target while you're in combat, and your own threat.

- Each row shows a player's class icon, their name in their class color, their group role (tank, healer or damage) and their share of the threat needed to pull aggro: at 100% the target attacks them. The most threat is at the top. Players with no role assigned, and pets, show no role icon.
- Your own row has a gold border. When you're not among the top rows, it's added below them.
- Pets, yours and your group's, are listed too. A pet's row looks like its owner's, in the owner's class color and with your gold border for your own pet, but is shorter, with smaller text and an icon of its kind (a wolf, an imp…). Temporary summons such as guardians and totems can't be listed.
- A bar's color is the game's threat color for that player:
  - gray: the target attacks someone else
  - yellow: they're about to pull it
  - orange: it attacks them, but someone else has more threat
  - red: it attacks them, and they have the most threat
  - blue: the game hides your threat details (see *Limitations*)
- It shows only in combat, with a hostile target that someone in your group is on the threat list of.

It's on by default. Turn it off with **Show threat meter** on the **Combat** tab of TinyTweaks settings. Below it, while it's on:

- **Rows**: how many players the list shows, from 1 to 10 (5 by default).
- **Width**: how wide the bars are, from 100 to 300 (116 by default). Names that don't fit are cut off.
- **Position**: the side of the Target frame the meter sits on: *Above* (the default), *Below*, *Left* or *Right*. If the target's buffs are on the same side, pick another.
- **Padding**: the space between the meter and the Target frame's border, from -100 to 100. Below 0 the meter overlaps the frame.
- **Include pets**: uncheck it to list players only.
- **Show roles**: uncheck it to hide the role icons.

While the Combat tab is open and the meter is on, it shows a sample list where it goes whenever you have a target, so you can see how it looks and where it sits.

### Pet frame
The game shows your pet's buffs only when you point at the pet frame, only some of its debuffs, and no cast bar. TinyTweaks can show them all right below the pet frame, with two checkboxes on the **Combat** tab of TinyTweaks settings. Both are on by default.

- **Show pet buffs/debuffs**: all buffs, then all debuffs with a border in the color of their type, with their remaining time and stacks. Point at one to see what it does. They take the place of the game's own debuff icons. Below it, once it's on:
  - **Icons per row**: how many fit on a row before the next one starts (6 by default).
  - **Icon size** and **Spacing**: how big the icons are and how far apart.
- **Show pet cast bar**: what your pet is casting or channeling. **Cast bar position** puts it above or below the buffs and debuffs. Below them, it moves with the last row. **Cast bar width** (100 by default) moves its left end, and the icons start there too; the right end stays at the end of the pet frame. **Cast bar padding** is its distance from the icons.
- **Pet frame padding**: the space between the pet frame and all of this.

They follow the pet frame's position and size. While the Combat tab is open and your pet is out, sample icons and a sample cast show there outside combat, so you can see what the settings do.

### Compact quest tracker
Makes the headers of the objective tracker smaller: "All Objectives" and each section's, such as "Quests", "Campaign" or "Achievements". The quests move up into the room the headers leave, so the tracker takes less space. The gaps between quests stay as they are.

It's on by default. Turn it off with **Compact quest tracker** on the **Map & Quests** tab of TinyTweaks settings.

With **Compact completed quests** below it, also on by default, a quest that's ready to turn in shows only its title, with the game's turn-in icon beside it. The line under it, such as "Ready for turn-in" or who to return to, is hidden, and the room goes to quests that didn't fit before; click the title to see the quest's details. Quests you complete by clicking them keep their lines, and so does every quest while the game's quest icons are turned off.

**Show quest count**, on the same tab and on by default, shows how many quests are in your quest log and how many fit, such as 12/40, at the right end of the "Quests" header. It counts every quest in the log, tracked or not, and turns red when the log is full. It works with or without the compact quest tracker.

### Scrolling quests
When not all your tracked quests fit in the objective tracker, turn the mouse wheel over the quests to scroll the "Quests" section, one quest at a time. A line such as "5 more" above or below the quests says how many are out of sight; click it to move further at once. While all quests fit, the mouse wheel zooms the camera as usual.

It's on by default. Turn it off with **Scroll quests** on the **Map & Quests** tab of TinyTweaks settings. It works with or without the compact quest tracker and quests by zone.

### Quests by zone
Puts the quests in the "Quests" section of the objective tracker under the name of their zone. The zones are in alphabetical order. The names are the ones in your quest log, so some are categories, such as a class or a dungeon. When the tracker is too short for all your tracked quests, you can scroll them. With **Scroll quests** off, the ones further up go first: a quest that's too long for the room left is skipped, and shorter ones below it still show.

Click a zone's name to collapse its quests, and click it again to bring them back. A collapsed zone stays collapsed, on all your characters.

It's off by default. Turn it on with **Group quests by zone** on the **Map & Quests** tab of TinyTweaks settings. It works with or without the compact quest tracker.

With **Current zone first** below it, off by default, the zone you're in is at the top while it has quests in the tracker, and the others stay in alphabetical order.

### Waypoint marker
Shows the game's own marker in the world for what you track, with its distance, and an arrow at the edge of the screen while it's out of view. To track a spot, Ctrl-click the world map to place a pin, then click the pin, or use [`/way`](#waypoints). A quest you track also gets the marker.

It's on by default. Turn it off with **Show waypoint marker** on the **Map & Quests** tab of TinyTweaks settings. **Hide within** (20 yards by default, in steps of 10) sets how close counts as being there. Closer than that, a pin is removed, except on a flight path or while the world map is open, and a quest's marker fades out until you move away. A quest's marker also hides inside the quest's area. With **Hide within** at 0, pins stay and a quest's marker never hides nearby. The marker stays hidden while its target is on another continent.

### Waypoints
Type `/way` to put the game's map pin at a spot and track it:

- `/way 49 50`: in the zone you're in.
- `/way The Barrens 49 50`: in another zone, by its full name.
- `/way #1413 49 50`: on a map, by its ID.
- `/way clear`: removes the pin.

There's one pin at a time, so a new waypoint replaces the last one. Anything after the coordinates is ignored.

Addons that send their waypoints to TomTom, such as Questie, set the same pin. If TomTom itself is installed and enabled, it keeps `/way` and those waypoints, and TinyTweaks leaves both alone.

### Flight timer
Shows a bar while you're on a flight path, with where you're flying to and the time left.

- It knows most routes from the start, from times other players measured. Your own flights correct a time that's off.
- A new route with stops gets an estimate, marked with `~`, when the times between its stops are known.
- On any other new route the bar stays full and counts up. After that flight, it knows the time.
- If you click **Request Stop**, the bar changes to the next flight master on the way and the time left to it. It counts up if that time isn't known.
- The Frequent Flier perk is taken into account.

At a flight master, point at a destination to see how long the flight takes, below its price. Estimates are marked with `~` here too, and a route whose time isn't known shows none.

To change it, open Edit Mode: the bar shows there with a sample, at the top of the screen until you move it. Drag it to move it, or click it for its options: **Show destination**, **Scale** and **Width**, and the same **Position** panel other frames have, with **X Offset** and **Y Offset** from where you dropped it. It snaps to the grid and the screen when snapping is on in Edit Mode, and red lines show where while you drag it. **Reset To Default Position** puts it back at the top. They're saved per Edit Mode layout.

It's on by default. Turn it off by unchecking **Flight Timer** under **TinyTweaks** at the bottom of the Edit Mode window; that also hides the times at flight masters. The times it learned are kept.

The times it starts with come from [InFlight](https://github.com/LudiusMaximus/InFlight) (MIT License; the notice is in `src/features/FlightTimer/FlightTimes.lua`).

### Quality glow
Adds a bright glow in the item's quality color to its icon, just inside the thin border the game draws. It shows on uncommon and better items in your bags, bank and character window, and in most other windows that show items, such as loot, merchant, mail and quest rewards.

It's on by default. Turn it off with **Show quality glow** on the **Items** tab of TinyTweaks settings.

### Item details
Shows more about items in three places, each with its own checkbox under **Item Details** on the **Items** tab of TinyTweaks settings. All are on by default.

- **Show in loot window**: details in each item's row. What it is and its price are under its name; how it binds and its item level are on its icon. The word for its rarity makes room for them, since the name already has its color. While the settings are open, a sample loot window next to them shows how it looks; hover its items to see their tooltips.
- **Show on item icons**: how an item binds and its item level on its icon in your bags, bank and character window, and in most other windows that show items, such as inspect, merchant, mail and quest rewards. An item that's already bound to you doesn't say how it binds.
- **Show in tooltips**: extra lines in item tooltips everywhere. What the game already shows there is never added twice, nor is a vendor price another addon shows.

Below them, pick which details they show, all on by default:

- **Bind type**: BoP binds when you pick it up, BoE when you equip it, BoU when you use it. In tooltips it's added, in the game's words, only when the game doesn't say it.
- **Item type and slot**: what the item is and where you wear it. Tooltips already say this for gear, so there it's added only for other items, such as `Trade Goods, Cloth`.
- **Item level**: for weapons and armor, in the item's quality color. Tooltips show it next to a small helmet icon.
- **Vendor price**: what a vendor pays for the whole stack. Tooltips add the price of one beside it, and show only that when the item isn't yours, such as in a chat link.

**One price in tooltips**, also on by default, is for when other addons, such as Auctionator, add a vendor price to tooltips that already have the game's: only the first addon's stays. Where no addon shows one, the game's does. Auction prices aren't affected.

### Turning addons on and off
Type `/addon` and the name of an addon's folder, such as `/addon Questie`, to turn that addon off, or on again if it's off. The UI reloads at once, because addons only load and unload then. Put the command in a macro to do it with one click.

- The name is the folder's in `Interface/AddOns`, which can differ from the title in the game's AddOns list. Upper and lower case don't matter.
- Only the character you're playing is affected.
- TinyTweaks can't turn itself off this way; use the game's AddOns list.

### Settings and minimap button
TinyTweaks settings open in their own window, which works in combat too. Open it with the minimap button, or with **Open Settings** under **Options → AddOns → TinyTweaks**.

- The settings are on tabs: **General**, **Combat**, **Map & Quests** and **Items**.
- Drag the window anywhere. **Reset** next to **Window position** on the General tab puts it back in the middle of the screen. Press Escape or click the X to close it. Like the game's own windows, it also closes on a loading screen and when you lose control of your character.
- To go back to the defaults, click **Reset** next to a section's title, the arrow next to the X for the whole tab, or **Reset All** on the General tab for every setting. Each asks for a second click to confirm. What you changed in Edit Mode (typed values, offsets and the raid group grid) stays.
- Settings that only matter while another one is on are grayed out until it is.
- A number setting has a slider and a box: drag the slider, or type a value and press Enter.
- Click the minimap button to open or close the window, and drag it to move it around the minimap's edge. To hide it, uncheck **Show minimap button** on the General tab.

## Limitations
- Raid frames are protected in combat. If the roster changes during combat, the affected groups use Blizzard's layout until combat ends.
- Typed values on protected frames (such as unit frames) can't change during combat; they apply when combat ends.
- The game still counts its own size for the tracker's headers when it decides which quests fit, so the compact quest tracker can leave out a quest a few pixels before the tracker is full. After you change **Compact completed quests**, quests that newly fit appear the next time the game updates the quest list, for example when you make progress on a quest. If you turn it off while the tracker is full, the list can run past its end until then. The same goes for turning **Scroll quests** or **Group quests by zone** on or off.
- With so many tracked quests that the gaps between them alone fill the tracker, the game leaves some out, and you can't scroll to those. In a tracker of average height that takes about 30 quests. With a gamepad, you move through the quests in the game's order, including the ones you can't see because their zone is collapsed or they're scrolled out of sight.
- For about a second after a new tank takes over, for example your pet, the game can report your threat at around 200%. The meter shows it as the game reports it.
- The flight timer comes back after you reload the UI during a flight, but not after you log out and in. A flight with a reload, a loading screen or an early landing isn't used to learn its time.
- The flight timer doesn't snap to other frames in Edit Mode.
- When only TinyTweaks has unsaved changes and you pick another layout, the game switches first and the question comes right after; **Cancel** switches back. If you close Edit Mode in combat, they're kept without a question.
- The group loot roll windows draw their icons in their own way, so they get no quality glow.
- **One price in tooltips** and TinyTweaks' own vendor price only take notice of addons that load before TinyTweaks, in alphabetical order, and that label their price in English or in the game's words.
- Items in the profession windows, the item picked in the auction house, items shown inside another tooltip and the rewards for queueing in the group finder get no item details on their icons.
- In the loot window, an item type too long to fit beside the price is cut off.
- The waypoint marker doesn't dim when its target is behind a wall, and doesn't fade under the mouse cursor, because the game doesn't tell addons when the target is out of sight.
- With **Show waypoint marker** off, a pin stays on the map until you remove or replace it, even after you reach it.
- The game can hide threat details from addons, for example on bosses. The threat meter can't sort the group then, so it shows only your own row, with a blue bar instead of the threat color.

## Installation
Copy or symlink this folder into `World of Warcraft/_forever_/Interface/AddOns/TinyTweaks`.

## License
[AGPL-3.0](LICENSE)
