# Design of FlightTimer

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D20. The flight timer is TinyTweaks' own frame in Edit Mode, with bundled times that the player's
  flights correct.** The client tells addons no flight time, so the times are measured ones: InFlight's
  Classic Era and WoW Forever tables (MIT, with its notice in `FlightTimes.lua`), then the player's own
  where they differ. They are keyed by faction, since a route between the same two nodes can go
  through other stops for each. Computing times from the map was the alternative; it would need the
  flight paths' curves, which the client doesn't give. The bar can't be registered as an Edit Mode system: that
  writes Blizzard's list of systems, and every pass over it would then run tainted (P2). So the bar
  shows itself while Edit Mode is open, in the art of Blizzard's selection border, and its place and look
  are stored per layout (D5). It reads the grid and
  Edit Mode's Snap setting and snaps by the same rules as Blizzard's frames, to the grid and the screen but not to
  other frames. Its look is saved and reverted like the rest of a layout's data (D27). Its only
  switch, account-wide, is a check box in a TinyTweaks section below Edit Mode's window, anchored to it and not its child, since
  Blizzard's layout code iterates those (D2). One border goes around both, and `SetAlpha` hides the window's
  own meanwhile, so the two look like one window. The settings window has no switch for it, unlike other account-wide settings
  (D15): a player looks for it where its place and look are changed, and two switches would be one too many. Its options panel uses the settings
  window's controls through `ns:CreateControls`, rather than a third copy of the slider and value box (P3). `UnitOnTaxi` has no
  event of its own and the text counts seconds, so an `OnUpdate` (T3) runs from the click on the flight map
  to the landing, throttled to 0.2 s; its budgets pin that. A `/reload` ends the
  addon's state but not the flight, so the flight is stored at `PLAYER_LOGOUT` and taken up again if the next
  `PLAYER_ENTERING_WORLD` is a reload's. `GetTime` goes on across a reload; after a logout nobody knows how
  much of the flight is left, so it is dropped. *Why:* it gives a
  countdown from the first flight without touching Blizzard's Edit Mode state.
- **D32. After Request Stop, the bar counts down to the next flight master on the way.** The client's tooltip says that the
  button lands "at the next available Flight Master", but nothing says which one that is or when. So the stops on the
  way are stored with the flight, each with its time from the start, and the next one is the first after those whose
  time has passed. The times come from flights that ended there, so right around a stop the choice can be off by one.
  Without a time for the next stop the bar counts up, as on an unknown route. *Why:* the time left is what the bar is
  for, and counting up from the middle of a flight looks like a fault.
- **D25. The lines that show what the dragged bar snaps to are TinyTweaks' own.** Blizzard draws them for its frames
  from `EditModeManagerFrame`'s `OnUpdate`, out of a pool of its own, for the frame in its `snapPreviewFrame` field.
  Setting that field, or acquiring from the pool, would write Blizzard's state, and its magnetism expects methods that only system
  frames have. So the bar has a line for each direction, a red texture across the screen at the grid line, edge or
  middle it would snap to. The same function finds what the bar snaps to when it is dropped, so the lines can't promise something else.
  The lines have to follow the cursor, so an `OnUpdate` (T3) runs from the start of the drag until the drop, or until
  the bar hides or Edit Mode closes. It isn't throttled, since late lines would point at the wrong place; it
  returns at once while the bar is held still, and allocates nothing (its budgets pin both). *Why:* without the lines the
  bar jumps when it is dropped, and nothing said where to.
- **D30. The times at flight masters are a line in Blizzard's tooltip, under the flight timer's switch.** The client has
  two windows for flight masters, the taxi frame and the flight map, and which one opens isn't known, so both are
  hooked where they build a place's tooltip. A place without a known time gets no line, since "unknown" says nothing a
  player can use. Labels on the map were the alternative: they'd overlap where flight points are close, and would have to
  follow the flight map's zoom. *Why:* the time is needed when picking a destination, next to its price, and
  it's the same knowledge the bar counts down with, so a second switch would be one too many.
