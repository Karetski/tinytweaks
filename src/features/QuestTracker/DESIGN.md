# Design of QuestTracker

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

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

- **D23. Quests are grouped by zone by re-hanging Blizzard's blocks after its layout.** Blizzard builds the
  list of quests in file-local order and hangs each block from the one before. Changing that order means
  replacing its functions or changing the player's tracked quests (untracking and tracking them again, which
  is saved, animates and is undone by Blizzard's own sort on every zone change); both are out. So Blizzard
  lays out as always, and once it sizes the section, TinyTweaks repeats `SetPoint` on the same blocks in the
  order of the zones, with its own row for each zone's name, and corrects the section's height as D12 does.
  This can't make a circle of anchors with Blizzard's: a layout clears a block's points before placing it and
  only hangs it from blocks placed in the same layout. The zone is the quest's header in the quest log
  (`GetHeaderIndexForQuest`), which is localized and needs no quest data. The zones are in
  alphabetical order, because neither of Blizzard's orders stays put: it sorts the tracked quests again on every zone
  change (`C_QuestLog.SortQuestWatches`), and the quest log for the map it shows each time it opens (`SortQuests` in
  `QuestMapFrame.lua`), without laying out the tracker. A player who wants the zones to follow them turns on "Current
  zone first", which moves only that zone and is off by default so that the list stays in place.
  The rows are children of the Quests
  section's `ContentsFrame`, not of `UIParent`: it is a plain frame, not a layout frame, and the rows then
  collapse, hide and scale with it. Only gamepad navigation walks its children, to collect the buttons it can
  select (`Utility.FindButtons` in `Blizzard_GamepadSmartNavigation`). It expects addon frames and reads their
  fields and scripts behind `securecallfunction`; that this leaves no taint is read from the source, not checked
  in game with a gamepad.
  Blizzard stops at the first quest that doesn't fit, in its own order, so a quest of the first zone could be missing
  while others showed below it. TinyTweaks decides instead: it needs all quests laid out to know their heights, and
  then places them from the top, each if there is room left for it. A quest that is too long doesn't end the list:
  shorter ones below it fill the room, which showed in game as empty space otherwise. The price is that a quest can
  be missing above others. To get them all laid out, a post-hook on `SetText` of the titles and
  lines lets Blizzard measure no more than the room left after the fixed gaps of the quests still to come, the
  counterpart of the cut in D12. While everything fits, each text counts in full (the first title of a zone with
  the zone's row on top); once it doesn't, the count ends up at the tracker's height, so the sections below don't
  take the room of quests that show. What Blizzard counts besides texts is noted per quest as it was last laid out, or assumed from its objectives, as
  it can't be cut and a quest without room for it would be dropped by Blizzard, whatever its place in the list. The
  same goes for the blocks of quests just turned in, which Blizzard keeps for their animation. Since all quests fit
  as far as Blizzard knows, it doesn't lay them out again when the tracker or a section above changes size, so the room
  is read from the frames, not from the section's last layout, and compared each time Blizzard places the section.
  Setting off a layout again, or sorting the player's tracked quests with
  `SortQuestWatches`, was rejected: the first is Blizzard's layout run as addon code, the second only helps with quests
  nearby. Another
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

- **D28. The quests scroll by whole quests, without a scroll frame.** Blizzard's tracker has no scrolling: it stops at
  the first quest that doesn't fit. Real scrolling needs a frame that clips, and Blizzard's blocks can't be moved
  into one of TinyTweaks' without breaking Blizzard's layout. Clipping the section's `ContentsFrame` is possible, but it starts
  at the tracker's left edge, and the quests' icons stick out about 7 further, so they would lose their side. So
  the list moves by whole quests with what D23 already does: Blizzard lays out all quests, TinyTweaks hangs the ones that
  show from each other and places the others far above the screen. Nothing is cut off, a step costs one `SetPoint` a
  quest, and no Blizzard code runs. The price is a gap at the end when the next quest is too long for it: unlike in
  D23, shorter quests below don't fill the room, since a list that is scrolled through has to keep its order.
  D23's rule stays for grouping with scrolling off.
  Scrolling works without grouping too, because the quests that Blizzard leaves out are the reason for it; the quests then
  keep Blizzard's order. It covers only the Quests section: sections below it get no room from Blizzard while the quests
  fill the tracker, so there is nothing of theirs to scroll to.
  The lines with the numbers take room from the quests, but only while some are out of sight, and they are the only sign
  that there are more. They are kept small: the text is smaller than the quests', and the row is less tall than its
  text, which reaches into the gaps above and below it. A zone's name scrolls together with its first quest: a step
  that hides only the name would show no more quests and leave the first one without it. The wheel is taken by a frame
  of TinyTweaks' over the quests, shown only while there is something to scroll, so that the camera zooms as usual
  otherwise. It ignores clicks, which reach the
  quests below it. That was checked in game, as the emulator doesn't model which frame is on top.
