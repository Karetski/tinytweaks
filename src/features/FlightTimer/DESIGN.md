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
  other frames. Edit Mode's Save and Revert cover it (D27). Its only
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
- **D25. The lines that show what the dragged bar snaps to are TinyTweaks' own.** Blizzard draws them for its frames
  from `EditModeManagerFrame`'s `OnUpdate`, out of a pool of its own, for the frame in its `snapPreviewFrame` field.
  Setting that field, or acquiring from the pool, would write Blizzard's state, and its magnetism expects methods that only system
  frames have. So the bar has a line for each direction, a red texture across the screen at the grid line, edge or
  middle it would snap to. The same function finds what the bar snaps to when it is dropped, so the lines can't promise something else.
  The lines have to follow the cursor, so an `OnUpdate` (T3) runs from the start of the drag until the drop, or until
  the bar hides or Edit Mode closes. It isn't throttled, since late lines would point at the wrong place; it
  returns at once while the bar is held still, and allocates nothing (its budgets pin both). *Why:* without the lines the
  bar jumps when it is dropped, and nothing said where to.

- **D27. The bar's changes are a draft that follows Edit Mode's Save and Revert.** Players expect the bar to behave like the
  frames beside it: a change shows at once, and is kept only when it is saved. Blizzard's own list of unsaved
  changes can't have the bar: its `hasActiveChanges` flag is read by the code that saves, closes and switches layouts, which would
  then run tainted (P2). So a draft is kept in `Look.lua`, and Blizzard's two buttons are enabled for it with
  `SetEnabled`, a widget call whose scripts only change textures. A click runs Blizzard's own handler, untainted, and post-hooks
  on what it calls save or drop the draft: `PrepareSystemsForSave` for every save, and for a revert both the button's
  `OnClick` and `RevertAllChanges`, since the button calls the function it was given at load, past any hook.
  Blizzard's question about unsaved changes comes up only for its own, and there is no hook before it closes Edit Mode or
  switches layouts. When Blizzard has asked, its answer counts for the bar too. When only the bar has changes, what shows
  is kept, also on a preset. A question from TinyTweaks was tried and removed: it could only come after Edit Mode
  had closed, without a way back, and felt out of place. Keeping loses nothing, and reverting takes one click before closing.
  Changes that lead back to what is saved, such as a reset after a drag, aren't unsaved changes.
  Saving on a preset makes a new layout, as for Blizzard's frames; the draft goes there and the preset keeps what it had.
  The check box that turns the timer on or off is account-wide and applies at once, like those of Edit Mode's window.
  Offsets and typed sizes on Blizzard's frames are still stored at once, and so is the bar's look on a client without
  these functions or buttons. *Why:* the bar looks like one of Edit Mode's frames, so storing at once
  read as a bug, and a drag by mistake couldn't be undone.
