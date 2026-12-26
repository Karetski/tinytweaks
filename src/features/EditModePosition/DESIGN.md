# Design of EditModePosition

Why it works the way it does. What it does, what it stores and its taint notes are in the comment at the top
of the code. The decisions are numbered in one series with those in `docs/ARCHITECTURE.md`.

- **D26. In the default position, only unit frames that aren't managed take an offset.** An offset is put on right after
  Blizzard's `ApplySystemAnchor`, so it holds only where nothing else of Blizzard's places the frame. In its default position
  a managed frame (cast bar, boss frames, pet frame, durability…) is lined up by a container, and an action bar by the
  manager's `UpdateBottomActionBarPositions` or `UpdateRightActionBarPositions`, each time something near it changes: an offset
  would come and go. The party, raid, player, target and focus frames are placed by their stored default anchor alone, checked in
  the source of build 1.60.1. The other systems haven't been checked, so they keep the rule that they are dragged
  once first, which makes any frame's own anchor decide. The offset is stored against the default anchor like against any
  other pin, so it goes when Blizzard changes that. *Why:* the party frame is rarely moved, and having to drag it to
  the place it was already in, only to nudge it, looked like a bug.
