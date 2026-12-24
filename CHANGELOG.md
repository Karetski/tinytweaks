# Changelog

Player-facing changes, newest first. Add an entry under *Unreleased* with every change a
player can notice; development tooling and refactors don't belong here.

## Unreleased

- Waypoint marker: the game's own marker in the world for your tracked map pin or quest, with
  its distance. Ctrl-click the world map to place a pin, then click the pin to track it. Turn it on
  with **Show waypoint marker** on the settings page. It fades out once you're closer than **Hide
  within** (150 yards by default).
- Compact quest tracker: smaller headers in the objective tracker ("All Objectives", "Quests" and
  the other sections), with the quests moved up into the room they leave. Turn it on with
  **Compact quest tracker** on the settings page.
- Threat meter: a short list next to the Target frame of who in your group has the most threat
  on your target while you're in combat, and your own threat, each player with their class icon.
  Pets are listed too, in shorter rows like their owner's with an icon of their kind. Turn it on with **Show threat
  meter** on the settings page, and pick how many rows it shows, how wide they are, the side of the
  Target frame it sits on and how far from it.
- TinyTweaks has a settings page under Options → AddOns, and a minimap button that opens it.
  Drag the button around the minimap's edge, or hide it from the page.
- Typed sizes no longer run Blizzard's Edit Mode code, which could taint Edit Mode. Frames keep
  their position on screen when you type a size.
- Frames that Blizzard lines up automatically get a size box only after you move them out of
  their default position, and the Party frame gets none while the game forces its scale.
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
