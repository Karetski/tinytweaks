# Design of WaypointMarker

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D13. The waypoint marker repeats Blizzard's per-frame `SetAlpha` on `SuperTrackedFrame`.**
  Measured in the Forever client (1.60.1): the `showInGameNavigation` CVar doesn't exist, and
  `C_Navigation.GetTargetState()` is always `Invalid` while a map pin or quest is super-tracked
  with a valid screen position, so Blizzard's marker draws at alpha 0 from its own per-state
  alpha table. Setting that table's entry (`SetTargetAlphaForState`) showed the marker but
  writes Blizzard state, so it is out (P2). Instead a post-hook on the frame's `UpdateAlpha`
  sets alpha 1 while the state is `Invalid`, the position is valid, Blizzard's brief hide after
  a tracking change is over and the target is a map pin, or a quest beyond the player's hide range
  (`C_Navigation.GetDistance()`; the client reports `Invalid` even a fraction of a yard away, so
  distance is the only signal); every other state keeps Blizzard's alpha. The marker also stays
  hidden while the target's map is on another continent than the player, because the client then
  computes its position and distance from raw coordinates that ignore the continent, and inside
  the tracked quest's area (`C_Minimap.IsInsideQuestBlob`) unless the hide range is 0. Both are
  looked up on events, not per frame. The same hide range decides when a map pin is reached, so that one
  setting covers every target: the marker leads up to it, and there the pin is removed, from a timer so that
  Blizzard's update isn't interrupted. Not on a flight path, nor before the player has been farther away since
  the pin or the range was set (raising the range past a pin would otherwise remove it), nor while the world map
  is open: the client fires `USER_WAYPOINT_UPDATED` inside the call that changes the pin, and an open map redraws the pin there. On `NAVIGATION_DESTINATION_REACHED` Blizzard stops tracking a pin
  but leaves it on the map; whether the Forever client fires that, with every target `Invalid`, hasn't been
  measured. This is a T3 path,
  accepted because any marker that follows a point in the world updates every frame, and
  Blizzard's `OnUpdate` runs anyway: the hook is added only once the setting is on, returns
  after two table reads while off, and allocates nothing while on (pinned in
  its budgets). It isn't throttled (P1): Blizzard lerps the alpha toward
  0 every frame, so a skipped frame would make the marker flicker. An own marker frame was the
  alternative: free of Blizzard's frame, but a second per-frame update on top of Blizzard's, and
  only a lookalike. *Why:* the native marker for one repeated widget call.
